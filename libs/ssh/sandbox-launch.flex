// Trusted Linux launch path. Open a file once and check that descriptor.
// Neither the working directory nor argv[0] chooses the worker executable.
import "sandbox.flex";

// 1 known_hosts, 2 private key, 3 sibling executable. All three are
// ordinary, nonempty, singly linked files. The key must be user-private.
fn sb_file_ok(role,mode,uid,owner,links,n) {
    if uid<0 || links!=1 || n<1 || (mode&0xf000)!=0x8000 {return 0;}
    if role==2 {return uid==owner && (mode==0x8100 || mode==0x8180) && n<=65536;}
    if (owner && owner!=uid) || (mode&0xe12) {return 0;}
    if role==1 {return n<=1048576;}
    return role==3 && (mode&0x49)!=0 && n>=64;
}
// statx has the same layout on both Linux targets. Require real type,
// mode, link count, uid, inode, size, mtime and ctime fields.
fn sb_stat(fd,st,role,uid) {
    if syscall(332,fd,"",0x1000,0x7ff,st,0) || (load64(st)&0x3cf)!=0x3cf {return 0;}
    return sb_file_ok(role,cr_load32le(st+28)&65535,uid,cr_load32le(st+20),
        cr_load32le(st+16),load64(st+40));
}
fn sb_open(path,role,uid,st) {
    // O_RDONLY | O_NONBLOCK | O_NOCTTY | O_CLOEXEC. RESOLVE_NO_SYMLINKS
    // applies to every component and also rejects procfs magic links.
    store64(st,0x80900);store64(st+8,0);store64(st+16,4);
    let fd=syscall(437,-100,path,st,24,0,0);
    if fd<0 {return -1;}
    if !sb_stat(fd,st,role,uid) {sn_close(fd);return -1;}
    return fd;
}
fn sb_stable(a,b) {
    return load64(a+32)==load64(b+32) && load64(a+40)==load64(b+40)
        && crypto_equal(a+96,b+96,32);
}
// A snapshot is one length word followed by the bytes and one EOF probe.
fn sb_snapshot(path,role) {
    if role!=1 && role!=2 {return 0;}
    let st=cr_alloc(512);if !st {return 0;}
    let uid=syscall(107,0,0,0,0,0,0);
    let fd=sb_open(path,role,uid,st);
    if fd<0 {return cr_free(st,512);}
    let n=load64(st+40);let data=cr_alloc(n+9);
    let ok=data && shost_read(fd,data+8,n) && sb_stat(fd,st+256,role,uid)
        && sb_stable(st,st+256);
    cr_free(st,512);
    if sn_close(fd) || !ok {return cr_free(data,n+9);}
    store64(data,n);return data;
}
fn sb_release(data) {
    if data {cr_free(data,load64(data)+9);}
    return 0;
}

fn sb_sibling(path,st) {
    let n=syscall(267,-100,"/proc/self/exe",path,4096,0,0);
    if n<2 || n>=4096 || load8(path)!=47 {return -1;}
    while n>0 && load8(path+n-1)!=47 {n=n-1;}
    if !n || n>4096-15 {return -1;}
    cr_copy(path+n,"flexssh-worker",15);
    let fd=sb_open(path,3,syscall(107,0,0,0,0,0,0),st);
    if fd<0 {return -1;}
    // Do not hand a script to an interpreter. The installation (including
    // the checked build flags) is trusted. This is not a binary attestation.
    if syscall(0,fd,st,64,0,0,0)!=64 || cr_load32le(st)!=0x464c457f
        || load8(st+4)!=2 || load8(st+5)!=1 || (load64(st+16)&65535)!=3 {
        sn_close(fd);return -1;
    }
    return fd;
}
fn sb_image() {
    let w=cr_alloc(4352);if !w {return -1;}
    let fd=sb_sibling(w,w+4096);cr_free(w,4352);return fd;
}

// Preserve stricter inherited limits. Linux RLIM_INFINITY is all ones.
fn sb_cap(previous,limit) {
    if previous>=0 && previous<limit {return previous;}
    return limit;
}
fn sb_limit(resource,limit,w) {
    if syscall(302,0,resource,0,w,0,0) {return 0;}
    store64(w,sb_cap(load64(w),limit));store64(w+8,sb_cap(load64(w+8),limit));
    return !syscall(302,0,resource,w,0,0,0);
}
fn sb_prepare(protected,w) {
    // This is a regular user program, never a setuid or setgid helper.
    let uid=syscall(102,0,0,0,0,0,0);let gid=syscall(104,0,0,0,0,0,0);
    let personality=syscall(135,0xffffffff,0,0,0,0,0);
    if uid<0 || gid<0 || uid!=syscall(107,0,0,0,0,0,0) || gid!=syscall(108,0,0,0,0,0,0)
        || personality<0 || (personality&0x400000) {return 0;}
    // An ignored SIGCHLD could let the kernel recycle the PID before
    // wait4, so make this process the sole reaper of its direct child.
    cr_clear32(w);
    if syscall(13,17,w,0,8,0,0) || syscall(157,38,1,0,0,0,0)
        || syscall(157,4,0,0,0,0,0) || !sb_limit(4,0,w) {return 0;}
    let fd=0;
    while fd<3+protected {
        if syscall(72,fd,1,0,0,0,0)<0 {return 0;}
        fd=fd+1;
    }
    return !syscall(436,fd,0xffffffff,0,0,0,0);
}
fn sb_child(image,tcp,ipc,parent,w) {
    if syscall(157,1,9,0,0,0,0) || syscall(110,0,0,0,0,0,0)!=parent
        || !sb_limit(9,536870912,w) || !sb_limit(0,600,w) {return 0;}
    // Stage above the destination range first. This also handles fd 3
    // initially holding a passphrase pipe, or the image and TCP swapped.
    let a=syscall(72,tcp,1030,6,0,0,0);
    let b=syscall(72,ipc,1030,6,0,0,0);
    let c=syscall(72,image,1030,6,0,0,0);
    if a<6 || b<6 || c<6 || syscall(292,a,3,0,0,0,0)!=3
        || syscall(292,b,4,0,0,0,0)!=4 || syscall(292,c,5,0x80000,0,0,0)!=5
        || syscall(436,0,2,0,0,0,0) || syscall(436,6,0xffffffff,0,0,0,0) {return 0;}
    // execveat(AT_EMPTY_PATH) on that exact checked image. FD_CLOEXEC
    // drops the executable. No inherited argv, environment or stdio.
    store64(w,"flexssh-worker");store64(w+8,0);
    syscall(322,5,"",w,w+8,4096,0);
    return 0;
}
// Return the child PID and put the broker endpoint in w. Caller retains
// both image and tcp and must close them before interacting with the child.
fn sb_spawn(image,tcp,w) {
    let parent=syscall(39,0,0,0,0,0,0);
    if parent<=0 || syscall(53,1,0x80805,0,w,0,0) {return -1;}
    let broker=cr_load32le(w);let ipc=cr_load32le(w+4);
    let pid=syscall(56,17,0,0,0,0,0);
    if !pid {
        sb_child(image,tcp,ipc,parent,w);
        syscall(60,127,0,0,0,0,0);return -1;
    }
    sn_close(ipc);
    if pid<0 {sn_close(broker);return -1;}
    store64(w,broker);return pid;
}
fn sb_reap(pid,success,w) {
    if pid<=0 {return 0;}
    let deadline=sn_deadline(sn_clock(w),2000);
    while success && sn_left(sn_clock(w),deadline) {
        store64(w,0);
        let got=syscall(61,pid,w,1,0,0,0);
        if got==pid {return load64(w)==0;}
        if got<0 && got!= -4 {return 0;}
        syscall(7,0,0,5,0,0,0);
    }
    // We own the unreaped child. No process group or peer-selected PID.
    syscall(62,pid,9,0,0,0,0);
    let got=syscall(61,pid,w,0,0,0,0);
    while got== -4 {got=syscall(61,pid,w,0,0,0,0);}
    return 0;
}
