// Linux x86-64 known_hosts updates. The directory lock survives atomic
// replacement of the file. No lock is held while a person checks the key.
import "transport.flex";

// 0 clock, 16 deadline, 24 euid, 32 original file present, 40 name length,
// 48 basename pointer, 56 path, 64 original parent device/inode, 80 directory stat,
// 224 initial file stat, 368 comparison stat, 512 staging name and entropy,
// 576 fingerprint and reply, 640..3711 lookup name and complete record,
// 3712 record length, 3720 display algorithm, 3744 trust target,
// 6144 copied path, 10240 decoder scratch or staged inode metadata,
// 22528 file with one-byte EOF probe.
pure;
fn sen_size() {return 22528+1048577;}
fn sen_target(w) {return w+3744;}
fn sen_scratch(w) {return w+10240;}
fn sen_data(w) {return w+22528;}
fn sen_left(w) {return sn_left(sn_clock(w),load64(w+16));}

// Every ancestor is opened without following links. Allow a root-owned
// sticky ancestor (e.g. /tmp) on the way to a private fixture directory,
// never as the directory in which the trust file is kept.
fn sen_directory(st,uid,parent) {
    let mode=cr_load32le(st+24);let owner=cr_load32le(st+28);
    if (mode&0xf000)!=0x4000 || (owner!=uid && owner!=0) {return 0;}
    return !(mode&18) || (!parent && !owner && (mode&512)!=0);
}
fn sen_regular(st,uid) {
    let mode=cr_load32le(st+24);let owner=cr_load32le(st+28);
    let n=load64(st+48);
    // Regular, non-executable, no special bits, no group/other writes.
    return (mode&0xfe5b)==0x8000 && (owner==uid || !owner)
        && load64(st+16)==1 && n>=0 && n<=1048576;
}
fn sen_writable(st,uid) {
    return cr_load32le(st+28)==uid && (load8(st+24)&128)!=0;
}
fn sen_private(st,uid,n) {
    return load64(st+16)==1 && cr_load32le(st+24)==0x8180
        && cr_load32le(st+28)==uid && load64(st+48)==n;
}
fn sen_path(path,out) {
    if !cr_span(path,4096) {return 0;}
    let n=0;
    while n<4096 && load8(path+n) {n=n+1;}
    if !n || n==4096 || load8(path+n-1)==47 {return 0;}
    cr_copy(out,path,n+1);
    return n;
}
fn sen_parent(w,path) {
    let p=w+6144;let n=sen_path(path,p);if !n {return -1;}
    let start=".";if load8(p)==47 {start="/";}
    // O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_DIRECTORY | O_NONBLOCK
    let dir=syscall(257,-100,start,0xb0800,0,0,0);
    let end=p+n;let st=w+80;
    while dir>=0 {
        while p<end && load8(p)==47 {p=p+1;}
        let q=p;while q<end && load8(q)!=47 {q=q+1;}
        if q-p>255 || (q-p==2 && load8(p)==46 && load8(p+1)==46)
            || syscall(5,dir,st,0,0,0,0) || !sen_directory(st,load64(w+24),q==end) {
            sn_close(dir);return -1;
        }
        if q==end {
            if q==p || (q-p==1 && load8(p)==46) {sn_close(dir);return -1;}
            store64(w+48,p);return dir;
        }
        store8(q,0);
        let child=syscall(257,dir,p,0xb0800,0,0,0);
        if sn_close(dir) {if child>=0 {sn_close(child);}return -1;}
        dir=child;p=q+1;
    }
    return -1;
}

// Avoid an unbounded blocking flock on a busy trust store. Retry short
// waits against the same monotonic deadline as the terminal transaction.
fn sen_lock(w,fd,commit) {
    let op=5;if commit {op=6;} // LOCK_SH or LOCK_EX, plus LOCK_NB
    while sen_left(w) {
        let r=syscall(73,fd,op,0,0,0,0);
        if !r {return 1;}
        if r== -11 {
            let ms=sen_left(w);if ms>10 {ms=10;}
            r=syscall(7,0,0,ms,0,0,0);
            if r && r!= -4 {return 0;}
        }else if r!= -4 {return 0;}
    }
    return 0;
}
fn sen_unchanged(st) {
    // st_dev, st_ino, st_nlink, st_mode, st_uid, size, mtime and ctime.
    return crypto_equal(st,st+144,32) && shost_file_stable(st,load64(st+48));
}
fn sen_current(w,dir,missing) {
    // The pinned directory could have been moved while waiting for a
    // lock. Re-resolve the path and compare directory device and inode.
    let check=sen_parent(w,load64(w+56));
    if check<0 || sn_close(check) || !crypto_equal(w+64,w+80,16) {return 0;}
    let r=syscall(262,dir,load64(w+48),w+368,256,0,0); // AT_SYMLINK_NOFOLLOW
    if missing {return r== -2;}
    return !r && sen_unchanged(w+224);
}
fn sen_read(w,fd,commit) {
    let st=w+224;
    if !sen_lock(w,fd,commit) || syscall(5,fd,st,0,0,0,0)
        || !sen_regular(st,load64(w+24)) {return -1;}
    let n=load64(st+48);
    if !shost_read(fd,sen_data(w),n) || syscall(5,fd,st+144,0,0,0,0)
        || !sen_unchanged(st) {return -1;}
    return n;
}

// Preserve a final unterminated record with one extra separator.
fn sen_growth(n,line,gap) {
    if n<0 || n>1048576 || line<1 || line>3072 || gap<0 || gap>1 {return 0;}
    let total=n+gap+line;
    if total>1048576 {return 0;}
    return total;
}
// The original Ed25519 record has a fixed 82-byte suffix.
fn sen_total(n,m,gap) {
    if m<1 || m>263 {return 0;}
    return sen_growth(n,m+82,gap);
}
fn sen_sync(fd) {
    let r=syscall(74,fd,0,0,0,0,0);
    while r== -4 {r=syscall(74,fd,0,0,0,0,0);}
    return !r;
}
fn sen_write(w,fd,n) {
    let at=0;
    while at<n {
        if !sen_left(w) {return 0;}
        let got=syscall(1,fd,sen_data(w)+at,n-at,0,0,0);
        if got!= -4 {
            at=sn_progress(n,at,got);
            if at<0 {return 0;}
        }
    }
    return sen_sync(fd);
}
fn sen_publish(w,dir,missing,n) {
    let base=load64(w+48);let tmp=w+512;
    cr_copy(tmp,".flex-hosts-",12);
    if !crypto_random(tmp+48,16) || crypto_hex(tmp+48,16,tmp+12,32)!=32 {return 0;}
    store8(tmp+44,0);
    if sw_eq(tmp,44,base) || !sen_left(w) {return 0;}
    // O_CLOEXEC | O_NOFOLLOW | O_EXCL | O_CREAT | O_WRONLY, mode 0600.
    let fd=syscall(257,dir,tmp,0xa00c1,384,0,0);
    if fd<0 {return 0;}
    let st=sen_scratch(w);
    let ok=!syscall(91,fd,384,0,0,0,0) && sen_write(w,fd,n)
        && !syscall(5,fd,st,0,0,0,0) && sen_private(st,load64(w+24),n);
    if sn_close(fd) {ok=0;}
    // A brand new name always uses RENAME_NOREPLACE. Recheck an existing
    // inode immediately before the atomic replace while holding both locks.
    if ok && sen_current(w,dir,missing) && sen_writable(w+80,load64(w+24))
        && !syscall(262,dir,tmp,st+144,256,0,0) && sen_unchanged(st) && sen_left(w)
        && !syscall(316,dir,tmp,dir,base,missing,0) {
        // Rename changes ctime. Check the published inode, permissions,
        // length and mtime before allowing login.
        return sen_sync(dir) && !syscall(262,dir,base,st+144,256,0,0)
            && crypto_equal(st,st+144,32) && load64(st+144+48)==n
            && crypto_equal(st+88,st+144+88,16);
    }
    syscall(263,dir,tmp,0,0,0,0);
    return 0;
}

// A host certificate is never eligible for enrollment. Preserve explicit
// revocations and malformed-file errors even when no authority matches.
fn sen_policy(status,cert) {
    if cert && (status==0 || status== -1) {return -5;}
    return status;
}
fn sen_inspect(w,s,dir,fd,commit) {
    let missing=fd== -2;let n=0;
    if missing {
        if commit && load64(w+32) {return -3;}
    }else {
        n=sen_read(w,fd,commit);
        if n<0 {return -3;}
    }
    let data=sen_data(w);let name=w+640;let m=load64(w+40);
    let t=sen_target(w);let cert=st_host_id(s)>=5;
    // Take the certificate time sample after waiting for both locks.
    if cert && !shost_certificate(t,s+640,st_host_blob(s),st_host_len(s)) {return -5;}
    let status=sen_policy(shost_scan_records(data,n,name,m,t,sen_scratch(w)),cert);
    if !sen_current(w,dir,missing) {return -3;}
    if status!=0 {return status;}
    let gap=n>0 && load8(data+n-1)!=10;
    let line=load64(w+3712);
    let total=sen_growth(n,line,gap);
    let uid=load64(w+24);
    if !total || !sen_writable(w+80,uid) || (!missing && !sen_writable(w+224,uid)) {return -3;}
    if !commit {store64(w+32,!missing);return 0;}
    if gap {store8(data+n,10);}
    cr_copy(data+n+gap,name,line);
    // Verify the exact candidate bytes with the same parser before rename.
    if shost_scan_records(data,total,name,m,t,sen_scratch(w))!=1
        || !sen_publish(w,dir,missing,total) {return -3;}
    return 1;
}
fn sen_locked(w,s,dir,commit) {
    let st=w+80;let uid=load64(w+24);
    if !sen_lock(w,dir,commit) || syscall(5,dir,st,0,0,0,0)
        || !sen_directory(st,uid,1) {return -3;}
    if commit {
        if !crypto_equal(st,w+64,16) {return -3;}
    }else {cr_copy(w+64,st,16);}
    let base=load64(w+48);
    // Inspect the name first to avoid even opening a device or FIFO.
    let r=syscall(262,dir,base,w+224,256,0,0);
    if r== -2 {return sen_inspect(w,s,dir,-2,commit);}
    if r || !sen_regular(w+224,uid) {return -3;}
    let fd=syscall(257,dir,base,0xa0900,0,0,0);
    if fd<0 {return -3;}
    let status=sen_inspect(w,s,dir,fd,commit);
    if sn_close(fd) {return -3;}
    return status;
}
fn sen_lookup(w,s,path,commit) {
    store64(w+56,path);
    let dir=sen_parent(w,path);if dir<0 {return -3;}
    let status=sen_locked(w,s,dir,commit);
    if sn_close(dir) || !sen_left(w) {return -3;}
    return status;
}
