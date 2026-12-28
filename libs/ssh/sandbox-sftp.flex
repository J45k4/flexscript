// The checked worker owns the SFTP parser, handle and remote staging name.
// Its only local I/O is bounded records on the existing broker socket.
import "sandbox.flex";
import "sftp-tree.flex";

fn sb_confirm(p,size) {
    if !sb_size_ok(size) {return 0;}
    store64(p+1,size);return sb_post(4,p,sb_extent(),9);
}
// A short DATA response is legal. Fill the exact broker block, bounding
// retries even when a peer makes one byte of progress per reply.
fn sb_remote_read(f,p,at,n) {
    let count=0;
    while n>0 && count<=64 {
        let c=sf_by_handle(f,5);
        sw_quad(c,at);sw_word(c,n);
        if !sf_exchange(f,103) {return 0;}
        let data=sf_read_data(c,n);if !data {return sf_fail(f);}
        let got=sw_length(c);
        cr_copy(p,data,got);at=at+got;p=p+got;n=n-got;
        count=count+1;
    }
    return !n;
}
fn sb_remote_get(t,p) {
    let f=load64(t);let path=sf_remote(t);
    if sf_remote_kind(t)!=0x8000 {return 0;}
    let size=load64(t+64+8);
    if !sb_size_ok(size) || !sf_acquire(f,3,path,1) {return 0;}
    let ok=sf_check_remote(f,0,size) && sb_confirm(p,size);
    let at=0;
    while ok && at<size {
        let n=sb_block(size-at);
        ok=n>0 && sb_remote_read(f,p+1,at,n) && sb_send(4,p,sb_data(),n+1);
        at=at+n;
    }
    ok=ok && sf_remote_eof(f,size) && sf_check_remote(f,path,size);
    return sf_release(f,ok) && sb_send(4,p,sb_commit(),1);
}
fn sb_remote_write(f,p,size) {
    let left=size;
    while left>0 {
        let next=sb_next_record(4,p,left);
        if next<0 {return 0;}
        let c=sf_by_handle(f,6);
        sw_quad(c,size-left);sw_string(c,p+1,left-next);
        if !sf_exchange(f,101) {return 0;}
        left=next;
    }
    return sb_next_record(4,p,left)== -2;
}
fn sb_remote_put(t,p,size) {
    let f=load64(t);
    if !sb_size_ok(size) || sf_remote_kind(t)!=0 || !sf_make_remote_tmp(t)
        || !sf_acquire(f,3,sf_remote_tmp(t),42) {return 0;}
    let ok=sb_confirm(p,size) && sb_remote_write(f,p,size);
    let staged=sf_capture_stage(t,size);
    ok=sf_release(f,ok && staged && load64(t+64+8)==size);
    return staged && sf_finish_upload(t,ok);
}
fn sb_remote_transfer(s,p,n) {
    let put=load8(p)==sb_put();let at=1;let size=0;
    if put {at=9;size=load64(p+1);}
    let path=sb_string(p,n,at);if !path || !sb_size_ok(size) {return 0;}
    let t=cr_alloc(sf_transfer_size());if !t {return 0;}
    let leaf=sf_root(path,sf_remote(t),0);let f=0;let ok=0;
    if leaf {f=ssh_sftp_open(s);}
    if f {
        store64(t,f);
        if sf_remote_parents(t,leaf) {
            if put {ok=sb_remote_put(t,p,size);}
            else {ok=sb_remote_get(t,p);}
        }
        if !ssh_sftp_close(f) {ok=0;}
    }
    cr_free(t,sf_transfer_size());return ok;
}
