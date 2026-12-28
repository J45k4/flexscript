// Linux x86-64 local file I/O. Downloads use the caller's destination and
// a generated staging name. The peer cannot select a local path or mode.
import "sftp-client.flex";

fn sf_write_all(fd,p,n) {
    while n>0 {
        let k=syscall(1,fd,p,n,0,0,0);
        if k>0 && k<=n {p=p+k;n=n-k;}
        else if k!= -4 {return 0;}
    }
    return 1;
}
fn sf_download(f,fd,limit) {
    sf_by_handle(f,8); // FSTAT checks the open remote file.
    if !sf_receive_attrs(f) {return 0;}
    let a=sf_attributes(f);
    let kind=load64(a+32)&0xf000;
    if kind && kind!=0x8000 {return sf_local(f);}
    let sized=load64(a)&1;
    if sized {
        let size=load64(a+8);
        if size<0 || size>limit {return sf_local(f);}
        limit=size;
    }
    let at=0;
    while 1 {
        let want=sf_request_size(at,limit);
        let c=sf_by_handle(f,5);
        sw_quad(c,at);sw_word(c,want);
        if !sf_exchange(f,103) {
            if ssh_sftp_status(f)!=1 {return 0;}
            if sized && at!=limit {return sf_local(f);}
            return 1;
        }
        let data=sf_read_data(c,want);
        if !data {return sf_fail(f);}
        let n=sw_length(c);
        let next=sf_advance(at,n,limit);
        if next<0 || !sf_write_all(fd,data,n) {return sf_local(f);}
        at=next;
    }
    return 0;
}
fn sf_stage_name(f,base) {
    let tmp=f+432;
    cr_copy(tmp,".flex-sftp-",11);
    if !crypto_random(f+416,16) || crypto_hex(f+416,16,tmp+11,32)!=32 {return 0;}
    store8(tmp+43,0);
    return !sw_eq(tmp,43,base);
}
fn sf_named_stage(f,dir,base,access) {
    if !sf_stage_name(f,base) {return -1;}
    // O_CLOEXEC | O_NOFOLLOW | O_EXCL | O_CREAT, plus the access mode.
    return syscall(257,dir,f+432,0xa00c0|access,384,0,0);
}
fn sf_stage(f,dir,base) {return sf_named_stage(f,dir,base,1);} // O_WRONLY
fn sf_get_in(f,remote,dir,base,limit) {
    // Reject existing files, including dangling links, before the transfer.
    // RENAME_NOREPLACE below also protects a destination created during it.
    if syscall(262,dir,base,sf_frame(f),256,0,0)!= -2 {return 0;}
    let fd=sf_stage(f,dir,base);
    if fd<0 {return 0;}
    let ok=sf_acquire(f,3,remote,1);
    if ok {ok=sf_release(f,sf_download(f,fd,limit));}
    if syscall(3,fd,0,0,0,0,0)!=0 && ok {ok=sf_local(f);}
    if ok && syscall(316,dir,f+432,dir,base,1,0)==0 {return 1;}
    syscall(263,dir,f+432,0,0,0,0);
    if ok {return sf_local(f);}
    return 0;
}
fn ssh_sftp_get_limit(f,remote,local,limit) {
    if !sf_start(f,0) || limit<0 || !sf_path_size(remote) {return 0;}
    let n=sf_path_size(local);
    if !n || load8(local+n-1)==47 {return 0;}
    let split=n;
    while split && load8(local+split-1)!=47 {split=split-1;}
    let parent=".";
    if split {
        parent=f+512;
        cr_copy(parent,local,split);store8(parent+split,0);
    }
    // Pin the caller's parent directory throughout staging and publication.
    let dir=syscall(2,parent,0x290000,0,0,0,0); // O_PATH | O_DIRECTORY | O_CLOEXEC
    if dir<0 {return 0;}
    let ok=sf_get_in(f,remote,dir,local+split,limit);
    syscall(3,dir,0,0,0,0,0);
    return ok;
}
fn ssh_sftp_get(f,remote,local) {
    return ssh_sftp_get_limit(f,remote,local,1073741824);
}

fn sf_upload(f,fd,size) {
    // Read into the unused tail of the frame. A WRITE, even with a
    // 256-byte opaque handle, ends well before the staging region.
    let data=sf_frame(f)+4+262144-32768;
    let at=0;
    while 1 {
        let want=sf_request_size(at,size);
        let n=syscall(0,fd,data,want,0,0,0);
        if !n {
            if at!=size {return sf_local(f);}
            return 1;
        }
        if n!= -4 {
            let next=sf_advance(at,n,size);
            if next<0 || n>want {return sf_local(f);}
            let c=sf_by_handle(f,6);
            sw_quad(c,at);sw_string(c,data,n);
            if !sf_exchange(f,101) {return 0;}
            at=next;
        }
    }
    return 0;
}
fn sf_put(f,local,remote,flags) {
    if !sf_start(f,0) || !sf_path_size(local) || !sf_path_size(remote) {return 0;}
    // Reject final symlinks. Nonblocking open avoids waiting on a FIFO.
    let fd=syscall(2,local,0xa0900,0,0,0,0);
    if fd<0 {return 0;}
    let st=sf_frame(f);
    let ok=0;
    if syscall(5,fd,st,0,0,0,0)==0 && (load64(st+24)&0xf000)==0x8000 {
        let size=load64(st+48);
        if size>=0 && sf_acquire(f,3,remote,flags) {
            ok=sf_release(f,sf_upload(f,fd,size));
        }
    }
    if syscall(3,fd,0,0,0,0,0)!=0 && ok {return sf_local(f);}
    return ok;
}
fn ssh_sftp_put(f,local,remote) {return sf_put(f,local,remote,42);} // WRITE | CREAT | EXCL
fn ssh_sftp_put_replace(f,local,remote) {return sf_put(f,local,remote,26);} // WRITE | CREAT | TRUNC
