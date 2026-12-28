// The channel supplies an ordered stdout byte stream. SFTP framing is
// independent of both SSH message boundaries and short reads.
import "sftp-packet.flex";
import "control-stream.flex";

// 0 session, 8 request ID, 16 status, 24 active OPEN/OPENDIR type,
// 32 opaque handle length, 40 remaining names (-1 EOF), 48 stream,
// 56 stderr budget, 64 cursor, 96 staged ATTRS, 152 channel handle,
// 160 SFTP file or directory handle (256 bytes). For connection sharing
// the session is zero and 152 owns the local control stream instead.
// Local transfers use 416..511 for random staging names, 512..4607 for
// the parent path. One reusable packet follows a four-byte length prefix.
// A pipelined transfer also uses 16 slots (ID, offset, length, retries).
fn sf_cursor(f) {return f+64;}
fn sf_attributes(f) {return f+96;}
fn sf_handle(f) {return f+160;}
fn sf_frame(f) {return f+4608;}
fn sf_slots(f) {return f+4608+8+262144;}
fn sf_context_size() {return 4608+8+262144+512;}
fn ssh_sftp_status(f) {
    if f<=0 {return -1;}
    return load64(f+16);
}
fn ssh_sftp_failed(f) {return f<=0 || load64(f+16)== -2;}
fn sf_fail(f) {store64(f+16,-2);return 0;}
fn sf_local(f) {
    if !ssh_sftp_failed(f) {store64(f+16,-1);}
    return 0;
}
fn sf_selected(f) {
    if !load64(f) {return load64(f+152)>0;}
    return ssh_channel_current(load64(f))==load64(f+152);
}
fn sf_read_bytes(f,p,n) {
    if !load64(f) {return sctl_stream_read(load64(f+152),p,n,f+48);}
    return ssh_channel_read(load64(f),p,n,f+48);
}
fn sf_write_bytes(f,p,n) {
    if !load64(f) {return sctl_stream_write(load64(f+152),p,n);}
    return ssh_channel_write(load64(f),p,n);
}
// Public operations start with a local error until a response succeeds.
// A directory batch owns the packet until explicitly closed.
fn sf_start(f,active) {
    if ssh_sftp_failed(f) {return 0;}
    store64(f+16,-1);
    return sf_selected(f) && load64(f+24)==active;
}
fn sf_exact(f,p,n) {
    while n>0 {
        if !sf_selected(f) {return 0;}
        let got=sf_read_bytes(f,p,n);
        if got<=0 || got>n {return 0;}
        let stream=load64(f+48);
        if !stream {p=p+got;n=n-got;}
        else {
            if stream!=1 || got>load64(f+56) {return 0;}
            store64(f+56,load64(f+56)-got);
        }
    }
    return 1;
}
fn sf_begin(f,kind) {
    let c=sw_begin(sf_cursor(f),sf_frame(f)+4,262144);
    let id=3;
    if kind!=1 {
        id=sf_next_id(load64(f+8));
        store64(f+8,id);
    }
    sw_byte(c,kind);sw_word(c,id);
    return c;
}
fn sf_path(f,kind,path) {
    let n=sf_path_size(path);
    if !n {return 0;}
    let c=sf_begin(f,kind);
    if !sw_string(c,path,n) {return 0;}
    return c;
}
fn sf_by_handle(f,kind) {
    let c=sf_begin(f,kind);
    sw_string(c,sf_handle(f),load64(f+32));
    return c;
}
fn sf_send(f) {
    let n=sw_size(sf_cursor(f));
    if !sf_packet_size(n) {return sf_local(f);}
    let p=sf_frame(f);
    cr_store32be(p,n);
    if !sf_selected(f) || !sf_write_bytes(f,p,n+4) {return sf_fail(f);}
    return 1;
}
fn sf_receive(f) {
    let p=sf_frame(f);
    store64(f+56,65536);
    if !sf_exact(f,p,4) {return sf_fail(f);}
    let n=cr_load32be(p);
    if !sf_packet_size(n) || !sf_exact(f,p+4,n) {return sf_fail(f);}
    return sw_begin(sf_cursor(f),p+4,n);
}
fn sf_exchange(f,expected) {
    if !sf_send(f) {return 0;}
    let c=sf_receive(f);if !c {return 0;}
    let id=load64(f+8);
    if expected==2 {id=3;}
    let kind=sf_reply_header(c,expected,id);
    if !kind {return sf_fail(f);}
    let status=0;
    if kind==101 {
        status=sf_status_code(c);
        if status<0 || (!status && expected!=101) {return sf_fail(f);}
    }
    store64(f+16,status);
    return status==0;
}
fn sf_negotiate(f) {
    let c=sf_begin(f,1);
    return sf_exchange(f,2) && sf_extensions(c);
}
fn ssh_sftp_open(s) {
    if s<=0 {return 0;}
    let f=cr_alloc(sf_context_size());
    if !f {return 0;}
    if !ssh_channel_subsystem(s,"sftp") {return cr_free(f,sf_context_size());}
    store64(f,s);store64(f+152,ssh_channel_current(s));
    if !load64(f+152) {return cr_free(f,sf_context_size());}
    if !sf_negotiate(f) {
        if sf_selected(f) {ssh_channel_close(s);}
        return cr_free(f,sf_context_size());
    }
    return f;
}
fn sf_acquire(f,kind,path,flags) {
    let c=sf_path(f,kind,path);
    if !c {return 0;}
    if kind==3 {
        sw_word(c,flags);
        if flags&8 {sw_word(c,4);sw_word(c,384);} // create with mode 0600
        else {sw_word(c,0);}
    }
    if !sf_exchange(f,102) {return 0;}
    let p=sf_handle_data(c);
    if !p {return sf_fail(f);}
    let n=sw_length(c);
    cr_copy(sf_handle(f),p,n);
    store64(f+24,kind);store64(f+32,n);store64(f+40,0);
    return 1;
}
// Report an earlier transfer error even when CLOSE succeeds. A malformed
// reply or a broken channel always takes precedence and forbids reuse.
fn sf_release(f,ok) {
    if ssh_sftp_failed(f) {return 0;}
    let prior=ssh_sftp_status(f);
    sf_by_handle(f,4);
    let closed=sf_exchange(f,101);
    crypto_wipe(sf_handle(f),load64(f+32));
    store64(f+24,0);store64(f+32,0);store64(f+40,0);
    if !ok && !ssh_sftp_failed(f) {
        if !prior {prior= -1;}
        store64(f+16,prior);
    }
    return ok && closed;
}
fn ssh_sftp_close(f) {
    if f<=0 {return 0;}
    if !load64(f) {
        let clean=!ssh_sftp_failed(f) && (!load64(f+24) || sf_release(f,1));
        let closed=sctl_stream_close(load64(f+152),clean);
        cr_free(f,sf_context_size());
        return closed;
    }
    let s=load64(f);let saved=ssh_channel_current(s);
    let switched=saved!=load64(f+152);
    if switched && !ssh_channel_select(s,load64(f+152)) {return cr_free(f,sf_context_size());}
    let ok=!ssh_sftp_failed(f);
    if ok && load64(f+24) {ok=sf_release(f,1);}
    let closed=sf_selected(f) && ssh_channel_close(s);
    if switched && !ssh_channel_select(s,saved) {ok=0;}
    cr_free(f,sf_context_size());
    return ok && closed;
}

fn sf_receive_attrs(f) {
    if !sf_exchange(f,105) {return 0;}
    let c=sf_cursor(f);
    if !sf_attrs(c,sf_attributes(f)) || sw_left(c)!=0 {return sf_fail(f);}
    return 1;
}
fn sf_stat(f,kind,path,a) {
    if !sf_start(f,0) || !cr_span(a,ssh_sftp_attrs_size()) || !sf_path(f,kind,path)
        || !sf_receive_attrs(f) {return 0;}
    cr_copy(a,sf_attributes(f),ssh_sftp_attrs_size());
    return 1;
}
fn ssh_sftp_stat(f,path,a) {return sf_stat(f,17,path,a);}
fn ssh_sftp_lstat(f,path,a) {return sf_stat(f,7,path,a);}
fn ssh_sftp_remove(f,path) {return sf_start(f,0) && sf_path(f,13,path) && sf_exchange(f,101);}
fn ssh_sftp_rmdir(f,path) {return sf_start(f,0) && sf_path(f,15,path) && sf_exchange(f,101);}
fn ssh_sftp_rename(f,oldpath,newpath) {
    if !sf_start(f,0) {return 0;}
    let n=sf_path_size(newpath);
    let c=sf_path(f,18,oldpath);
    return c && n && sw_string(c,newpath,n) && sf_exchange(f,101);
}
fn sf_mode(f,kind,path,mode) {
    if !sf_start(f,0) || mode<0 || mode>511 {return 0;}
    let c=sf_path(f,kind,path);
    return c && sw_word(c,4) && sw_word(c,mode) && sf_exchange(f,101);
}
fn ssh_sftp_mkdir(f,path,mode) {return sf_mode(f,14,path,mode);}
fn ssh_sftp_chmod(f,path,mode) {return sf_mode(f,9,path,mode);}

fn sf_outputs(name,cap,a) {
    return cap>0 && cr_span(name,cap) && (!a || (cr_span(a,ssh_sftp_attrs_size())
        && !cr_overlap(name,cap,a,ssh_sftp_attrs_size())));
}
fn sf_emit_name(f,name,cap,a,component) {
    let c=sf_cursor(f);
    let p=sw_take(c,0);
    let left=sw_left(c);
    let n=sf_entry(c,sf_attributes(f),component);
    if !n {sf_fail(f);return -1;}
    if n>=cap {
        sw_begin(c,p,left);
        sf_local(f);
        return -1;
    }
    cr_copy(name,p+4,n);store8(name+n,0);
    if a {cr_copy(a,sf_attributes(f),ssh_sftp_attrs_size());}
    store64(f+16,0);
    return n;
}
fn sf_resolve(f,kind,path,out,cap) {
    if !sf_start(f,0) || !sf_outputs(out,cap,0) || !sf_path(f,kind,path)
        || !sf_exchange(f,104) {return -1;}
    if !sf_names(sf_cursor(f),sf_attributes(f),0) {sf_fail(f);return -1;}
    return sf_emit_name(f,out,cap,0,0);
}
fn ssh_sftp_realpath(f,path,out,cap) {return sf_resolve(f,16,path,out,cap);}
fn ssh_sftp_readlink(f,path,out,cap) {return sf_resolve(f,19,path,out,cap);}
fn ssh_sftp_opendir(f,path) {return sf_start(f,0) && sf_acquire(f,11,path,0);}
fn ssh_sftp_closedir(f) {return sf_start(f,11) && sf_release(f,1);}
fn ssh_sftp_readdir(f,name,cap,a) {
    if !sf_start(f,11) || !sf_outputs(name,cap,a) {return -1;}
    let count=load64(f+40);
    if count<0 {store64(f+16,0);return 0;}
    if !count {
        sf_by_handle(f,12);
        if !sf_exchange(f,104) {
            if ssh_sftp_status(f)!=1 {return -1;}
            store64(f+40,-1);store64(f+16,0);return 0;
        }
        count=sf_names(sf_cursor(f),sf_attributes(f),1);
        if !count {sf_fail(f);return -1;}
        store64(f+40,count);
    }
    let n=sf_emit_name(f,name,cap,a,1);
    if n>0 {store64(f+40,count-1);}
    return n;
}
