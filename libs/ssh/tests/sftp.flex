// Native, offline SFTP v3 tests. Script independent reply bytes, capture
// every outbound request and fragment reads across packet boundaries.
// The only local file used here is an anonymous Linux memfd.
import "../sftp-tree.flex";

fn sft_rx(s) {return s+4096;}
fn sft_tx(s) {return s+131072;}
fn ssh_channel_subsystem(s,name) {store64(s+48,1);return sw_eq(name,4,"sftp");}
fn ssh_channel_current(s) {return load64(s+48);}
fn ssh_channel_select(s,id) {
    if id<0 || id>2 {return 0;}
    store64(s+48,id);return 1;
}
fn ssh_channel_close(s) {
    store64(s+40,load64(s+40)+1);store64(s+56,load64(s+48));store64(s+48,0);return 1;
}
fn ssh_channel_write(s,p,n) {
    let at=load64(s);
    if n<9 || n>131072-at || cr_load32be(p)!=n-4 {return 0;}
    cr_copy(sft_tx(s)+at,p,n);store64(s,at+n);
    return 1;
}
fn ssh_channel_read(s,out,n,stream) {
    if n>load64(s+24) {n=load64(s+24);}
    let noise=load64(s+32);
    if noise {
        if n>noise {n=noise;}
        cr_fill(out,255,n);store64(stream,1);store64(s+32,noise-n);return n;
    }
    let at=load64(s+16);
    if n>load64(s+8)-at {n=load64(s+8)-at;}
    cr_copy(out,sft_rx(s)+at,n);store64(s+16,at+n);store64(stream,0);
    return n;
}
fn sft_reply(s,kind,id,n) {
    let at=load64(s+8);
    let p=sft_rx(s)+at;
    cr_store32be(p,n+5);store8(p+4,kind);cr_store32be(p+5,id);
    store64(s+8,at+n+9);cr_fill(p+9,0,n);
    return p+9;
}
fn sft_bytes(p,b,n) {cr_store32be(p,n);cr_copy(p+4,b,n);return p+4+n;}
fn sft_status(s,id,code) {return cr_store32be(sft_reply(s,101,id,12),code);}
fn sft_handle(s,id) {
    let p=sft_reply(s,102,id,7);
    cr_store32be(p,3);store8(p+4,0xff);store8(p+6,17);
    return p;
}
fn sft_begin(s) {
    cr_fill(s,0,64);store64(s+24,3);store64(s+32,7);
    let p=sft_reply(s,2,3,10);
    sft_bytes(sft_bytes(p,"x",1),"1",1);
    return s;
}
fn sft_start(s) {
    let f=ssh_sftp_open(s);
    let p=sft_tx(s);
    if !f || load64(s)!=9 || cr_load32be(p)!=5 || load8(p+4)!=1 || cr_load32be(p+5)!=3 {return 0;}
    return f;
}
fn sft_done(s,f) {
    return load64(s+8)==load64(s+16) && ssh_sftp_close(f) && load64(s+40)==1;
}

fn sft_versions(s) {
    let i=0;
    while i<7 {
        sft_begin(s);
        let p=sft_rx(s);
        if !i {cr_store32be(p+5,4);}
        if i==1 {store8(p+4,101);}
        if i==2 {cr_store32be(p,262145);}
        if i==3 {cr_store32be(p,4);}
        if i==4 {store64(s+8,18);} // short body
        if i==5 {cr_store32be(p+14,0xffffffff);} // truncated extension value
        if i==6 {store64(s+32,65537);}
        if ssh_sftp_open(s) || load64(s+40)!=1 {return 0;}
        i=i+1;
    }
    return 1;
}
fn sft_metadata(s,a) {
    sft_begin(s);
    sft_status(s,1,2);
    let p=sft_reply(s,105,2,46);
    cr_store32be(p,0x8000000f);cr_store64be(p+4,0x100000005);
    cr_store32be(p+12,23);cr_store32be(p+16,42);cr_store32be(p+20,0xa1ff);
    cr_store32be(p+24,99);cr_store32be(p+28,0xffffffff);cr_store32be(p+32,1);
    sft_bytes(sft_bytes(p+36,"u",1),"v",1);
    p=sft_reply(s,104,3,21);cr_store32be(p,1);sft_bytes(p+4,"../xy",5);
    sft_status(s,4,0);
    let f=sft_start(s);if !f {return 1;}
    cr_fill(a,0x55,64);
    if ssh_sftp_stat(f,"missing",a) || ssh_sftp_status(f)!=2 || ssh_sftp_failed(f)
        || load64(a)!=0x5555555555555555 {return 2;}
    if !ssh_sftp_lstat(f,"link",a) || load64(a)!=0x8000000f || load64(a+8)!=0x100000005
        || load64(a+16)!=23 || load64(a+24)!=42 || load64(a+32)!=0xa1ff
        || load64(a+40)!=99 || load64(a+48)!=0xffffffff || load8(a+56)!=0x55 {return 3;}
    if ssh_sftp_readlink(f,"link",a,6)!=5 || !sw_eq(a,5,"../xy") || load8(a+5) {return 4;}
    if ssh_sftp_mkdir(f,"a",512) || ssh_sftp_chmod(f,"a",-1) || ssh_sftp_remove(f,"")
        || ssh_sftp_status(f)!= -1 || !ssh_sftp_remove(f,"link") {return 5;}
    if !sft_done(s,f) {return 6;}
    return 0;
}
fn sft_directory(s,a) {
    sft_begin(s);
    sft_handle(s,1);
    let p=sft_reply(s,104,2,40);
    cr_store32be(p,2);
    let q=sft_bytes(sft_bytes(p+4,"one",3),"text",4);
    cr_store32be(q,4);cr_store32be(q+4,0x81a4);
    sft_bytes(q+8,".",1);
    p=sft_reply(s,104,3,19);cr_store32be(p,1);sft_bytes(p+4,"two",3);
    sft_status(s,4,1);sft_status(s,5,0);
    let f=sft_start(s);if !f {return 1;}
    let out=a+64;
    if !ssh_sftp_opendir(f,".") || ssh_sftp_stat(f,"one",a) {return 2;}
    cr_fill(a,0x55,80);
    if ssh_sftp_readdir(f,out,3,a)!= -1 || ssh_sftp_status(f)!= -1
        || load8(out)!=0x55 || load8(a)!=0x55 {return 3;}
    let sent=load64(s);
    if ssh_sftp_readdir(f,out,4,a)!=3 || !sw_eq(out,3,"one") || load8(out+3) || load8(out+4)!=0x55
        || load64(a)!=4 || load64(a+32)!=0x81a4 || load64(a+8) || ssh_sftp_status(f) {return 4;}
    if ssh_sftp_readdir(f,out,4,0)!=1 || !sw_eq(out,1,".") || load64(s)!=sent {return 5;}
    if ssh_sftp_readdir(f,out,4,a)!=3 || !sw_eq(out,3,"two") || load64(a) || load64(a+32) {return 6;}
    if ssh_sftp_readdir(f,out,4,0) || ssh_sftp_readdir(f,out,4,0)
        || !ssh_sftp_closedir(f) || !sft_done(s,f) {return 7;}
    // Verify binary handle preservation, request sequence and operation.
    p=sft_tx(s)+9+14;
    let i=2;
    while i<=5 {
        if cr_load32be(p)!=12 || cr_load32be(p+5)!=i || cr_load32be(p+9)!=3
            || load8(p+13)!=255 || load8(p+14) || load8(p+15)!=17 {return 8;}
        if (i<5 && load8(p+4)!=12) || (i==5 && load8(p+4)!=4) {return 9;}
        p=p+16;i=i+1;
    }
    if p!=sft_tx(s)+load64(s) {return 10;}
    return 0;
}
fn sft_reject(s,a) {
    let i=0;
    while i<10 {
        sft_begin(s);
        if !i {sft_reply(s,105,2,4);} // wrong ID
        if i==1 {sft_reply(s,104,1,4);} // wrong type
        if i==2 {sft_status(s,1,0);} // OK cannot stand in for ATTRS
        if i==3 {sft_reply(s,101,1,11);} // missing language length
        if i==4 {sft_reply(s,101,1,13);} // trailing byte
        if i==5 {sft_reply(s,105,1,5);}
        if i==6 {cr_store32be(sft_reply(s,105,1,4),16);}
        if i==7 {cr_store32be(sft_reply(s,105,1,11),1);}
        if i==8 {
            let p=sft_reply(s,105,1,8);
            cr_store32be(p,0x80000000);cr_store32be(p+4,0xffffffff);
        }
        // Case 9 is a transport EOF with no STATUS.
        let f=sft_start(s);if !f {return 0;}
        cr_fill(a,0x55,56);
        if ssh_sftp_stat(f,"x",a) || !ssh_sftp_failed(f) || ssh_sftp_status(f)!= -2
            || load64(a)!=0x5555555555555555 {return 0;}
        let n=load64(s);
        if ssh_sftp_remove(f,"x") || load64(s)!=n || ssh_sftp_close(f) || load64(s+40)!=1 {return 0;}
        i=i+1;
    }
    return 1;
}
fn sft_bad_directory(s,a) {
    let i=0;
    while i<5 {
        sft_begin(s);sft_handle(s,1);
        let p=sft_reply(s,104,2,31);
        cr_store32be(p,2);sft_bytes(p+4,"x",1);sft_bytes(p+17,"yz",2);
        if !i {store8(p+21,0);}
        if i==1 {store8(p+22,47);}
        if i==2 {cr_store32be(p,0xffffffff);}
        if i==3 {cr_store32be(p,1);} // trailing entry
        if i==4 {cr_store32be(p+27,1);} // truncated second ATTRS
        let f=sft_start(s);if !f || !ssh_sftp_opendir(f,".") {return 0;}
        store8(a,0x55);
        if ssh_sftp_readdir(f,a,64,0)!= -1 || load8(a)!=0x55 || !ssh_sftp_failed(f)
            || ssh_sftp_close(f) || load64(s+40)!=1 {return 0;}
        i=i+1;
    }
    return 1;
}

fn sft_stream(s,data,fd) {
    let i=0;
    while i<32773 {store8(data+i,i*37+(i>>8));i=i+1;}
    sft_begin(s);store64(s+24,113);sft_handle(s,1);
    let p=sft_reply(s,105,2,12);cr_store32be(p,1);cr_store64be(p+4,32773);
    // Advance by the actual short DATA count and require a distinct EOF.
    sft_bytes(sft_reply(s,103,3,9),data,5);
    sft_bytes(sft_reply(s,103,4,32772),data+5,32768);
    sft_status(s,5,1);sft_status(s,6,0);
    let f=sft_start(s);if !f || !sf_acquire(f,3,"x",1) {return 1;}
    if !sf_release(f,sf_download(f,fd,32773)) || !sft_done(s,f) {return 2;}
    if syscall(8,fd,0,0,0,0,0)!=0 || syscall(17,fd,data+40000,32774,0,0,0)!=32773
        || !crypto_equal(data,data+40000,32773) {return 3;}
    p=sft_tx(s)+9+22+16;
    if load8(p+4)!=5 || cr_load64be(p+16)!=0 || cr_load32be(p+24)!=32768
        || cr_load64be(p+44)!=5 || cr_load32be(p+52)!=32768
        || cr_load64be(p+72)!=32773 || cr_load32be(p+80)!=1 {return 4;}
    sft_begin(s);sft_handle(s,1);sft_status(s,2,0);sft_status(s,3,0);sft_status(s,4,0);
    f=sft_start(s);if !f || !sf_acquire(f,3,"x",42) {return 5;}
    if !sf_release(f,sf_upload(f,fd,32773)) || !sft_done(s,f) {return 6;}
    p=sft_tx(s)+9;
    if load8(p+4)!=3 || cr_load32be(p+14)!=42 || cr_load32be(p+18)!=4
        || cr_load32be(p+22)!=384 {return 7;}
    p=p+26;
    if load8(p+4)!=6 || cr_load64be(p+16)!=0 || cr_load32be(p+24)!=32768
        || !crypto_equal(p+28,data,32768) {return 8;}
    p=p+28+32768;
    if load8(p+4)!=6 || cr_load64be(p+16)!=32768 || cr_load32be(p+24)!=5
        || !crypto_equal(p+28,data+32768,5) {return 9;}
    return 0;
}
fn sft_limits(s,fd) {
    let i=0;
    while i<8 {
        sft_begin(s);sft_handle(s,1);
        let p=sft_reply(s,105,2,12);cr_store32be(p,1);cr_store64be(p+4,3);
        if !i {cr_store64be(p+4,4);sft_status(s,3,0);} // over the caller's limit
        if i==1 {sft_status(s,3,1);sft_status(s,4,0);} // early EOF
        if i==2 {sft_status(s,3,3);sft_status(s,4,0);} // retain permission denied
        if i==3 {sft_bytes(sft_reply(s,103,3,4),0,0);} // no progress
        if i==4 {sft_bytes(sft_reply(s,103,3,8),"long",4);}
        if i==5 {sft_bytes(sft_reply(s,103,3,8),"abc",3);} // trailing byte
        if i==6 || i==7 {
            sft_bytes(sft_reply(s,103,3,7),"abc",3);
            if i==6 {sft_bytes(sft_reply(s,103,4,5),"x",1);sft_status(s,5,0);}
            else {sft_status(s,4,1);sft_status(s,5,4);} // closing failed
        }
        let f=sft_start(s);if !f || !sf_acquire(f,3,"x",1) {return 0;}
        if sf_release(f,sf_download(f,fd,3)) || load64(s+8)!=load64(s+16) {return 0;}
        let expected= -1;
        if i==2 {expected=3;}
        if i>=3 && i<=5 {expected= -2;}
        if i==7 {expected=4;}
        if ssh_sftp_status(f)!=expected || ssh_sftp_close(f)!=(expected!= -2) {return 0;}
        i=i+1;
    }
    return 1;
}
fn sft_abandon(s,a) {
    // Closing an unfinished directory still sends CLOSE for its handle.
    sft_begin(s);sft_handle(s,1);
    let p=sft_reply(s,104,2,30);
    cr_store32be(p,2);sft_bytes(p+4,"x",1);sft_bytes(p+17,"y",1);
    sft_status(s,3,0);
    let f=sft_start(s);
    if !f || !ssh_sftp_opendir(f,".") || ssh_sftp_readdir(f,a,2,0)!=1 || load8(a)!=120 {return 0;}
    let at=load64(s);
    return ssh_sftp_close(f) && load64(s+40)==1 && load64(s)==at+16
        && load8(sft_tx(s)+at+4)==4 && load64(s+8)==load64(s+16);
}
fn sft_bounds(p) {
    let end=p+4096;
    if syscall(10,end,4096,0,0,0,0) {return 0;}
    let c=p+8192;let a=c+64;
    // Place every prefix of every standard attribute shape against the
    // inaccessible page, including empty attrs and unaligned fields.
    let mask=0;
    while mask<16 {
        let size=4+(mask&1)*8+(mask&2)*4+(mask&4)+(mask&8);
        let n=0;
        while n<=size {
            let q=end-n;
            cr_fill(q,0x33,n);
            if n>=4 {cr_store32be(q,mask);}
            if sf_attrs(sw_begin(c,q,n),a)!=(n==size) {return 0;}
            if n>=4 {cr_store32be(q,0xffffffff);}
            if sf_read_data(sw_begin(c,q,n),32768) || sf_handle_data(sw_begin(c,q,n)) {return 0;}
            n=n+1;
        }
        if load64(a)!=mask || (load64(a+8)!=0)!=((mask&1)!=0) || (load64(a+16)!=0)!=((mask&2)!=0)
            || (load64(a+32)!=0)!=((mask&4)!=0) || (load64(a+48)!=0)!=((mask&8)!=0) {return 0;}
        mask=mask+1;
    }
    cr_fill(p,65,4096);
    if sf_path_size(p) {return 0;}
    store8(end-1,0);
    if sf_path_size(p)!=4095 || syscall(10,end,4096,3,0,0,0) {return 0;}
    cr_store32be(p,256);
    if !sf_handle_data(sw_begin(c,p,260)) || sf_handle_data(sw_begin(c,p,261)) {return 0;}
    cr_store32be(p,257);
    if sf_handle_data(sw_begin(c,p,261)) {return 0;}
    let data=p+16384;
    let length=1;
    while length<=32768 {
        cr_store32be(data,length);
        if sf_read_data(sw_begin(c,data,length+4),length)!=data+4
            || sf_read_data(sw_begin(c,data,length+4),length-1)
            || sf_read_data(sw_begin(c,data,length+3),32768)
            || sf_read_data(sw_begin(c,data,length+5),32768) {return 0;}
        length=length+1;
    }
    return sf_next_id(0xffffffff)==1 && sf_advance(0x7fffffffffffffff,1,0x7fffffffffffffff)== -1
        && sf_advance(0x7ffffffffffffffe,1,0x7fffffffffffffff)==0x7fffffffffffffff;
}
fn sft_channels(s,p) {
    sft_begin(s);sft_handle(s,1);sft_status(s,2,0);
    let f=sft_start(s);if !f {return 0;}
    if !ssh_channel_select(s,2) || ssh_sftp_remove(f,"x") || load64(s)!=9
        || ssh_sftp_status(f)!= -1 || !ssh_channel_select(s,1)
        || !ssh_sftp_opendir(f,".") || !ssh_channel_select(s,2)
        || ssh_sftp_readdir(f,p,32,0)!= -1 || !ssh_sftp_close(f)
        || load64(s+56)!=1 || ssh_channel_current(s)!=2 || load64(s+8)!=load64(s+16) {return 0;}
    sft_begin(s);f=sft_start(s);if !f {return 0;}
    // The original handle has disappeared. Leave the selected one alone.
    store64(f+152,3);
    return ssh_channel_select(s,2) && !ssh_sftp_close(f) && ssh_channel_current(s)==2
        && !load64(s+40) && load64(s)==9;
}
fn sft_pipeline(s,data,fd) {
    let i=0;
    while i<65547 {store8(data+i,i*17+(i>>10));i=i+1;}
    sft_begin(s);store64(s+24,997);sft_handle(s,1);
    // Force request ID wrap within the window. Reply to the last READ
    // first, then split the middle one and delay the initial READ.
    sft_bytes(sft_reply(s,103,1,15),data+65536,11);
    sft_bytes(sft_reply(s,103,0xffffffff,7),data+32768,3);
    sft_bytes(sft_reply(s,103,0xfffffffe,32772),data,32768);
    sft_bytes(sft_reply(s,103,2,32769),data+32771,32765);
    sft_status(s,3,1);sft_status(s,4,0);
    let f=sft_start(s);if !f || !sf_acquire(f,3,"x",1) {return 1;}
    store64(f+8,0xfffffffd);
    if !sf_pipeline(f,fd,0,65547,3,0) || !sf_remote_eof(f,65547)
        || !sf_release(f,1) || !sft_done(s,f) {return 2;}
    if !sf_pread(fd,data+98304,65547,0) || !crypto_equal(data,data+98304,65547) {return 3;}
    let p=sft_tx(s)+9+22;
    if load8(p+4)!=5 || cr_load32be(p+5)!=0xfffffffe || cr_load64be(p+16)
        || cr_load32be(p+24)!=32768 || cr_load32be(p+33)!=0xffffffff
        || cr_load64be(p+44)!=32768 || cr_load32be(p+61)!=1
        || cr_load64be(p+72)!=65536 || cr_load32be(p+80)!=11
        || cr_load32be(p+89)!=2 || cr_load64be(p+100)!=32771 || cr_load32be(p+108)!=32765 {return 4;}
    // WRITE responses arrive in a different order. Check that the first
    // request begins after the verified prefix, even at a non-chunk offset.
    sft_begin(s);sft_handle(s,1);sft_status(s,4,0);sft_status(s,2,0);
    sft_status(s,3,0);sft_status(s,5,0);
    f=sft_start(s);if !f || !sf_acquire(f,3,"x",7) {return 5;}
    if !sf_pipeline(f,fd,7,65547,16,1) || !sf_release(f,1) || !sft_done(s,f) {return 6;}
    p=sft_tx(s)+9+22;i=7;
    while i<65547 {
        let n=sf_request_size(i,65547);
        if load8(p+4)!=6 || cr_load64be(p+16)!=i || cr_load32be(p+24)!=n
            || !crypto_equal(p+28,data+i,n) {return 7;}
        i=i+n;p=p+n+28;
    }
    return 0;
}
fn sft_pipeline_errors(s,fd) {
    let i=0;
    while i<10 {
        sft_begin(s);sft_handle(s,1);
        if !i {sft_status(s,0,1);} // zero cannot address a free slot
        if i==1 {sft_status(s,4,1);} // outside the window
        if i==2 {sft_status(s,1,1);} // stale OPEN
        if i==3 { // duplicate DATA
            sft_bytes(sft_reply(s,103,3,5),"a",1);
            sft_bytes(sft_reply(s,103,3,5),"b",1);
        }
        if i==4 {sft_status(s,3,0);} // READ needs DATA
        if i==5 {sft_bytes(sft_reply(s,103,3,6),"xx",2);} // oversized
        if i==6 {sft_bytes(sft_reply(s,103,3,6),"x",1);} // trailing byte
        if i==7 {sft_reply(s,101,2,10);} // truncated STATUS
        if i==8 {sft_bytes(sft_reply(s,103,3,4),0,0);} // no progress
        if i==9 {sft_bytes(sft_reply(s,103,3,5),"x",1);} // WRITE needs STATUS
        let f=sft_start(s);if !f || !sf_acquire(f,3,"x",3) {return 0;}
        if sf_pipeline(f,fd,0,32769,2,i==9) || !ssh_sftp_failed(f)
            || ssh_sftp_status(f)!= -2 || ssh_sftp_close(f) || load64(s+40)!=1 {return 0;}
        i=i+1;
    }
    return 1;
}
fn sft_pipeline_drain(s,fd) {
    let i=0;
    while i<4 {
        sft_begin(s);sft_handle(s,1);
        if i==0 {sft_status(s,3,3);sft_status(s,2,4);}
        if i==1 {sft_status(s,3,1);sft_status(s,2,3);}
        if i==2 {sft_bytes(sft_reply(s,103,3,5),"x",1);sft_status(s,2,1);}
        if i==3 {sft_status(s,3,4);sft_status(s,2,0);}
        sft_status(s,4,0);sft_status(s,5,0);
        let f=sft_start(s);if !f || !sf_acquire(f,3,"x",3) {return 0;}
        let dest=fd;let expected= -1;
        if !i {expected=3;}
        if i==2 {dest= -1;}
        if i==3 {expected=4;}
        // The outstanding two replies are drained. There must be no
        // third request in the window or retry after the first error.
        if sf_pipeline(f,dest,0,65547,2,i==3) || sf_release(f,0)
            || ssh_sftp_status(f)!=expected || !ssh_sftp_remove(f,"x") || !sft_done(s,f) {return 0;}
        i=i+1;
    }
    return 1;
}
fn sft_pipeline_limits(s,p,fd) {
    let depth=1;
    while depth<=16 {
        let i=0;
        while i<16 {store64(p+32*i,1+i);i=i+1;}
        if sf_slot(p,depth,0) || sf_slot(p,depth,depth+1) || sf_slot(p,depth,-1) {return 0;}
        let q=p+32*(depth-1);
        if sf_slot(p,depth,depth)!=q {return 0;}
        store64(q,0);
        if sf_slot(p,depth,depth) || sf_slot(p,depth,0) || sf_slot(p,depth,-1)!=q {return 0;}
        depth=depth+1;
    }
    // Repeated single-byte DATA cannot cause unbounded retries.
    sft_begin(s);sft_handle(s,1);
    let id=2;
    while id<=66 {sft_bytes(sft_reply(s,103,id,5),"a",1);id=id+1;}
    sft_status(s,67,0);
    let f=sft_start(s);if !f || !sf_acquire(f,3,"x",1) {return 0;}
    if sf_pipeline(f,fd,0,66,1,0) || sf_release(f,0) || ssh_sftp_status(f)!= -1
        || !sft_done(s,f) {return 0;}
    // The local source is shorter than advertised. Two WRITEs have
    // already gone out. Drain both replies and never send a partial third.
    sft_begin(s);sft_handle(s,1);sft_status(s,3,0);sft_status(s,2,0);sft_status(s,5,0);
    f=sft_start(s);if !f || !sf_acquire(f,3,"x",7) {return 0;}
    return !sf_pipeline(f,fd,0,70000,3,1) && !sf_release(f,0) && ssh_sftp_status(f)== -1
        && load64(s)==9+22+2*(28+32768)+16 && sft_done(s,f);
}
fn sft_transfer_bounds(s,p,names) {
    sft_begin(s);let f=sft_start(s);if !f {return 0;}
    if ssh_sftp_download(f,"x","x",0,0,0) || ssh_sftp_upload(f,"x","x",0,0,17)
        || ssh_sftp_download(f,"x","x",-1,0,1) || ssh_sftp_upload(f,"x","x",0,2,16)
        || ssh_sftp_download(f,"a/../x","x",0,0,1)
        || ssh_sftp_upload(f,"x","bad/",0,0,3) || ssh_sftp_status(f)!= -1
        || load64(s)!=9 || !sft_done(s,f) {return 0;}
    if !sf_root("./a/b",p,0) || !sf_root("/a/b",p,1) || !sf_root(".",p,1)
        || sf_root(".",p,0) || sf_root("a//b",p,0) || sf_root("..",p,1)
        || sf_root("a/..",p,1) || sf_root("a/\nb",p,1) || sf_root("a/\\b",p,0)
        || sf_child_size(4093,2) || sf_child_size(3839,255)!=4095 {return 0;}
    // Repeated dot entries cannot keep a directory scan alive indefinitely.
    cr_fill(p,0,128);store64(p+48,names);
    if !sf_store_name(p,0,".",1) || !sf_store_name(p,0,"..",2) || sf_store_name(p,0,".",1)
        || !sf_store_name(p,0,".ok",3) || sf_store_name(p,0,".ok",3) || sf_store_name(p,0,"a/b",3)
        || sf_store_name(p,0,"a\\b",3) || sf_store_name(p,0,"a\nb",3) {return 0;}
    // Prefixes are distinct. Ordering the lookup index must leave the
    // directory in its original order, and subdirectories start afresh.
    if !sf_store_name(p,0,".ok2",4) || !sf_store_name(p,0,".o",2)
        || sf_store_name(p,0,".ok",3) || sf_store_name(p,0,".ok2",4)
        || !sw_eq(names,3,".ok") || !sw_eq(names+256,4,".ok2") || !sw_eq(names+512,2,".o")
        || !sf_store_name(p,3,".ok",3) || sf_store_name(p,3,".ok",3) {return 0;}
    store64(p+56,4096);
    if sf_store_name(p,4096,"x",1) || sf_prefix(1,7,8)!=7 || sf_prefix(1,8,7)!= -1
        || sf_prefix(0,0,0)!= -1 || sf_prefix(1,-2,7)!= -1 || sf_charge(0,1)!= -1 {return 0;}
    cr_fill(p,65,4096);store8(p+4095,0);
    let i=0;
    while i<255 {
        store8(p+i,47);if sf_component(p,255) {return 0;}
        store8(p+i,0);if sf_component(p,255) {return 0;}
        store8(p+i,92);if sf_component(p,255) {return 0;}
        store8(p+i,127);if sf_component(p,255) {return 0;}
        store8(p+i,65);i=i+1;
    }
    while i<4095 {store8(p+i,47);i=i+256;}
    if sf_root(p,p+4096,0)!=p+4096+3840 {return 0;}
    i=1;while i<257 {store8(p+i,47);i=i+2;}
    store8(p+257,0);if sf_root(p,p+4096,1) {return 0;}
    store8(p+255,0);return sf_root(p,p+4096,1)==p+4096+254;
}
fn main() {
    let s=cr_alloc(262144);let p=cr_alloc(196608);
    if !s || !p || ssh_sftp_open(0) || ssh_sftp_close(0) {return 1;}
    if !sft_versions(s) {return 2;}
    let err=sft_metadata(s,p);if err {return 10+err;}
    err=sft_directory(s,p);if err {return 20+err;}
    if !sft_reject(s,p) {return 31;}
    if !sft_bad_directory(s,p) {return 32;}
    if !sft_abandon(s,p) {return 34;}
    let fd=syscall(319,"sftp-test",1,0,0,0,0);
    if fd<0 {return 33;}
    err=sft_stream(s,p,fd);if err {return 40+err;}
    if !sft_limits(s,fd) {return 50;}
    if !sft_bounds(p) {return 51;}
    if !sft_channels(s,p) {return 52;}
    err=sft_pipeline(s,p,fd);if err {return 60+err;}
    if !sft_pipeline_errors(s,fd) {return 70;}
    if !sft_pipeline_drain(s,fd) {return 71;}
    if !sft_pipeline_limits(s,p,fd) {return 74;}
    let names=cr_alloc(sf_tree_bytes());
    if !names || !sft_transfer_bounds(s,p,names) {return 72;}
    cr_free(names,sf_tree_bytes());
    if syscall(3,fd,0,0,0,0,0) {return 73;}
    cr_free(s,262144);
    return cr_free(p,196608);
}
