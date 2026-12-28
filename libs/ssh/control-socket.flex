// Linux filesystem AF_UNIX endpoints. Keep both the parent and the socket
// inode open. Path lookup, connect and cleanup never use a reconstructed
// absolute pathname in a potentially renamed ancestor.
import "terminal.flex";

// 0 dirfd, 8 basename, 16 effective uid, 24 inode fd, 32/40 dev/ino,
// 48 mode, 64 pathname[108], 176 sockaddr_un, 288 stat, 432 ucred and
// length, 464 temporary socket name.
fn sctl_directory(st,uid) {
    let mode=cr_load32le(st+24);
    return (mode&0xf07f)==0x4040 && cr_load32le(st+28)==uid;
}
fn sctl_owned(st,uid) {
    // A restrictive umask can remove owner bits. Allow cleanup of our own
    // unpublished socket in that case, but never accept it for use.
    return (cr_load32le(st+24)&(~0x180))==0xc000
        && cr_load32le(st+28)==uid && load64(st+16)==1;
}
fn sctl_private(st,uid) {return sctl_owned(st,uid) && cr_load32le(st+24)==0xc180;}
fn sctl_same(st,uid,dev,ino,mode) {
    return sctl_owned(st,uid) && load64(st)==dev && load64(st+8)==ino && cr_load32le(st+24)==mode;
}
fn sctl_credential(p,n,uid) {
    return n==12 && cr_load32le(p)>0 && cr_load32le(p)<=0x7fffffff
        && cr_load32le(p+4)==uid;
}
fn sctl_peer(w,fd) {
    let p=w+432;
    store64(p+16,12);
    return syscall(55,fd,1,17,p,p+16,0)==0 && sctl_credential(p,load64(p+16),load64(w+16));
}
fn sctl_parent(w) {
    return syscall(5,load64(w),w+288,0,0,0,0)==0 && sctl_directory(w+288,load64(w+16));
}
// Walk each directory with O_PATH | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC.
// In particular a trailing slash or "/./" cannot disguise a symlink.
fn sctl_path(w,path) {
    store64(w,-1);store64(w+24,-1);
    let n=sa_path_size(path);
    if !n || load8(path+n-1)==47 {return 0;}
    let base=w+64;cr_copy(base,path,n+1);
    let first=".";if load8(base)==47 {first="/";}
    let fd=syscall(257,-100,first,0x2b0000,0,0,0);
    if fd<0 {return 0;}
    let at=0;let start=0;
    while at<n {
        if load8(base+at)==47 {
            if at>start {
                store8(base+at,0);
                let next=syscall(257,fd,base+start,0x2b0000,0,0,0);
                sn_close(fd);
                if next<0 {return 0;}
                fd=next;
            }
            start=at+1;
        }
        at=at+1;
    }
    let leaf=base+start;
    store64(w,fd);store64(w+8,leaf);
    let uid=syscall(107,0,0,0,0,0,0);
    store64(w+16,uid);
    return uid>=0 && uid<0xffffffff && !sw_eq(leaf,n-start,".") && !sw_eq(leaf,n-start,"..")
        && sctl_parent(w);
}
// Keep space for the NUL and refuse truncation of the kernel address.
fn sctl_address(addr,fd,leaf) {
    if !sn_fd(fd) {return 0;}
    let p=addr+2;
    store8(addr,1);store8(addr+1,0);
    cr_copy(p,"/proc/self/fd/",14);
    let size=15;let x=fd;
    while x>=10 {size=size+1;x=x/10;}
    let i=size;
    while i>14 {i=i-1;store8(p+i,48+fd%10);fd=fd/10;}
    if leaf {
        let n=sa_path_size(leaf);
        if !n || n>106-size {return 0;}
        store8(p+size,47);cr_copy(p+size+1,leaf,n);size=size+1+n;
    }
    store8(p+size,0);
    return size+3;
}
fn sctl_pin(w) {
    let fd=syscall(257,load64(w),load64(w+8),0x2a0000,0,0,0);
    if fd<0 {return 0;}
    let st=w+288;
    if syscall(5,fd,st,0,0,0,0)!=0 || !sctl_owned(st,load64(w+16)) {
        sn_close(fd);return 0;
    }
    store64(w+24,fd);store64(w+32,load64(st));store64(w+40,load64(st+8));
    store64(w+48,cr_load32le(st+24));
    return sctl_private(st,load64(w+16));
}
fn sctl_current(w) {
    return load64(w+24)>=0 && sctl_parent(w)
        && syscall(262,load64(w),load64(w+8),w+288,256,0,0)==0
        && sctl_same(w+288,load64(w+16),load64(w+32),load64(w+40),load64(w+48));
}
fn sctl_release(w,owner) {
    if owner && sctl_current(w) {syscall(263,load64(w),load64(w+8),0,0,0,0);}
    if load64(w+24)>=0 {sn_close(load64(w+24));store64(w+24,-1);}
    if load64(w)>=0 {sn_close(load64(w));store64(w,-1);}
    return 0;
}
fn sctl_socket() {return syscall(41,1,0x80805,0,0,0,0);} // SEQPACKET, NONBLOCK, CLOEXEC
// Publish only an already listening, verified socket. An existing name,
// including a stale socket or symlink, always wins RENAME_NOREPLACE.
fn sctl_publish(w,fd) {
    let dir=load64(w);let leaf=load64(w+8);let tmp=w+464;
    cr_copy(tmp,".flex-ctl-",10);
    if !crypto_random(w+288,16) || crypto_hex(w+288,16,tmp+10,32)!=32 {return 0;}
    store8(tmp+42,0);
    if sw_eq(tmp,42,leaf) {return 0;}
    let size=sctl_address(w+176,dir,tmp);
    store64(w+8,tmp);
    // Linux derives the filesystem mode from the socket inode at bind.
    // No process-wide umask change, no chmod via an untrusted name.
    if !size || syscall(91,fd,384,0,0,0,0) || syscall(49,fd,w+176,size,0,0,0)
        || !sctl_pin(w) || syscall(50,fd,32,0,0,0,0) || !sctl_current(w)
        || syscall(316,dir,tmp,dir,leaf,1,0) {return 0;}
    store64(w+8,leaf);
    return 1;
}
fn sctl_listen(w,path) {
    if !sctl_path(w,path) {sctl_release(w,0);return -1;}
    let fd=sctl_socket();
    if fd>=0 && sctl_publish(w,fd) {return fd;}
    if fd>=0 {sn_close(fd);}
    sctl_release(w,1);return -1;
}
fn sctl_connect(w,path) {
    let result= -1;
    if sctl_path(w,path) && sctl_pin(w) {
        // Connect directly to the checked inode, even if the name changes.
        let size=sctl_address(w+176,load64(w+24),0);
        let fd=sctl_socket();
        if fd>=0 {
            if size && !syscall(42,fd,w+176,size,0,0,0) && sctl_peer(w,fd) {result=fd;}
            else {sn_close(fd);}
        }
    }
    sctl_release(w,0);
    return result;
}

// Auto mode may attempt publication only on a definite missing leaf.
// Inaccessible, existing, stale and symlink entries are never "absent".
fn ssh_control_absent(path) {
    let w=cr_alloc(512);if !w {return 0;}
    let absent=sctl_path(w,path) && syscall(262,load64(w),load64(w+8),w+288,256,0,0)== -2;
    sctl_release(w,0);cr_free(w,512);
    return absent;
}
