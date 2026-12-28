// Expand only after every option has been read. Substituted bytes are
// copied literally, never treated as another template or shell input.
import "config-options.flex";
import "keys.flex";

fn scfg_decimal(p,x) {
    let scale=1;
    while x/scale>=10 {scale=scale*10;}
    let i=0;
    while scale {
        store8(p+i,48+(x/scale)%10);i=i+1;
        scale=scale/10;
    }
    store8(p+i,0);
    return p;
}
fn scfg_fold(dst,p,n) {
    let i=0;
    while i<n {store8(dst+i,shost_fold(load8(p+i)));i=i+1;}
    store8(dst+n,0);
    return 1;
}
fn scfg_append(dst,cap,at,s) {
    if at<0 || at>=cap {return -1;}
    let n=scfg_len(s,cap-at);
    if n<0 {return -1;}
    scfg_save(dst+at,s,n);
    return at+n;
}
// Linux uname returns six 65-byte arrays. Query the kernel only for
// configurations that actually need a local hostname.
fn scfg_local_names(c) {
    if load8(c+2208) {return 1;}
    let uts=c+2432;
    if syscall(63,uts,0,0,0,0,0) {return 0;}
    let full=uts+65;let n=scfg_len(full,65);
    if !scfg_name(full,n,c+112) {return 0;}
    let short=0;
    while short<n && load8(full+short)!=46 {short=short+1;}
    scfg_save(c+2208,full,n);
    scfg_save(c+2273,full,short);
    return 1;
}
// OpenSSH %C names a local socket. SHA-1 here is a filename convention,
// never a trust decision. The five strings occupy at most 832 bytes,
// followed by padding to at most 896, a 128-byte schedule and 20-byte hash.
fn scfg_hash(c) {
    if !load8(c+2338) {
        let msg=c+2880;
        let n=scfg_append(msg,896,0,c+2208);
        n=scfg_append(msg,896,n,c+640);
        n=scfg_append(msg,896,n,c+80);
        n=scfg_append(msg,896,n,c+896);
        n=scfg_append(msg,896,n,c+1952);
        if n<0 || shost_padded(n)>896 {return 0;}
        shost_sha1(msg,n,msg+896,msg+1024);
        if crypto_hex(msg+1024,20,c+2338,40)!=40 {return 0;}
        store8(c+2378,0);
    }
    return c+2338;
}
fn scfg_token(c,b) {
    if b==37 {return "%";}
    if b==100 {return scfg_home(c);} // d
    if b==104 {return c+640;}        // h
    if b==106 {return c+1952;}       // j
    if b==110 {return c+384;}        // n
    if b==112 {return c+80;}         // p
    if b==114 {return c+896;}        // r
    if b==117 {return c+128;}        // u
    if b==105 {                      // i
        if load8(c+96) {return c+96;}
        let uid=syscall(107,0,0,0,0,0,0);
        if uid<0 || uid>0xffffffff {return 0;}
        return scfg_decimal(c+96,uid);
    }
    if (b==108 || b==76 || b==67) && scfg_local_names(c) {
        if b==108 {return c+2208;}    // l
        if b==76 {return c+2273;}     // L
        return scfg_hash(c);         // C
    }
    return 0;
}
// Expand the home prefix separately so an explicit -F path can contain
// literal percent signs. Avoid a double slash for the root directory.
fn scfg_prefix(c,p,n,out) {
    if load8(p)!=126 {return 0;}
    if n>1 && load8(p+1)!=47 {return -1;}
    if n>1 && !load8(scfg_home(c)+1) {return 0;}
    return scfg_append(out,4096,0,scfg_home(c));
}
fn scfg_expand(c,p) {
    let n=scfg_len(p,4096);
    if n<=0 {return -1;}
    let out=scfg_buf(c);
    let at=scfg_prefix(c,p,n,out);
    let i=load8(p)==126;
    while i<n {
        let b=load8(p+i);i=i+1;
        if b==37 {
            if i>=n {return -1;}
            at=scfg_append(out,4096,at,scfg_token(c,load8(p+i)));
            if at<0 {return -1;}
            i=i+1;
        }else {
            if at<0 || at>=4095 {return -1;}
            store8(out+at,b);at=at+1;
        }
    }
    if at<=0 {return -1;}
    store8(out+at,0);
    return at;
}
fn scfg_path(c,slot,fallback) {
    let p=slot;
    if !load8(p) {p=fallback;}
    let n=scfg_expand(c,p);
    return n>0 && scfg_save(slot,scfg_buf(c),n);
}

// Paths below are private, mutable copies. Open each component with
// O_PATH | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC. Check the directory
// containing the file and keep its descriptor pinned during lookup.
fn scfg_leaf(path,n) {
    while n>0 && load8(path+n-1)!=47 {n=n-1;}
    return path+n;
}
fn scfg_dir_meta(st,uid) {
    let mode=cr_load32le(st+24);let owner=cr_load32le(st+28);
    return uid>=0 && uid<=0xffffffff && (owner==uid || !owner) && (mode&0xf012)==0x4000;
}
fn scfg_parent(path,leaf,uid,st) {
    let root=".";let start=path;
    if load8(path)==47 {root="/";start=path+1;}
    let fd=syscall(257,-100,root,0x2b0000,0,0,0);
    while fd>=0 && start<leaf {
        let end=start;
        while end<leaf && load8(end)!=47 {end=end+1;}
        if end>start {
            store8(end,0);
            let next=syscall(257,fd,start,0x2b0000,0,0,0);
            store8(end,47);
            if syscall(3,fd,0,0,0,0,0) {
                if next>=0 {syscall(3,next,0,0,0,0,0);}
                return -1;
            }
            fd=next;
        }
        start=end+1;
    }
    if fd>=0 && (syscall(5,fd,st,0,0,0,0) || !scfg_dir_meta(st,uid)) {
        syscall(3,fd,0,0,0,0,0);return -1;
    }
    return fd;
}
// Discovery consults metadata only. The key loader must open the selected
// path and check its own descriptor again after the peer is trusted.
fn scfg_discover(path,st) {
    let leaf=scfg_leaf(path,scfg_len(path,4096));
    let uid=syscall(107,0,0,0,0,0,0);
    let dir=scfg_parent(path,leaf,uid,st);
    if dir<0 {return 0;}
    let ok=!syscall(262,dir,leaf,st,256,0,0) && skey_file_meta(st,uid);
    return !syscall(3,dir,0,0,0,0,0) && ok;
}
fn scfg_identities(c) {
    let count=load64(c+56);
    let buf=scfg_buf(c);
    if !count {
        let path=scfg_id(c,0);
        if !scfg_path(c,path,"~/.ssh/id_ed25519") {return 0;}
        if scfg_discover(path,buf) {store64(c+56,1);}
        return 1;
    }
    // Compact the array in place. IdentityFile none suppresses discovery,
    // and coincident expanded paths need only one authentication attempt.
    // Keep the distinction from auto-discovery even for an empty list.
    store64(c+72,1);
    store64(c+56,0);
    let i=0;
    while i<count {
        let raw=scfg_id(c,i);
        if !scfg_is(raw,scfg_len(raw,4096),"none") {
            let n=scfg_expand(c,raw);
            if n<=0 || !scfg_add_id(c,buf,n) {return 0;}
        }
        i=i+1;
    }
    return 1;
}
fn scfg_finish(c) {
    scfg_scalar(c+8,22,1);scfg_scalar(c+16,1,1);scfg_scalar(c+24,0,1);
    scfg_scalar(c+32,15000,1);scfg_scalar(c+40,0,1);scfg_scalar(c+48,3,1);
    scfg_decimal(c+80,load64(c+8));
    if !load8(c+896) {scfg_save(c+896,c+128,scfg_len(c+128,256));}
    if load8(c+1152) {
        let n=scfg_expand(c,c+1152);
        if !scfg_name(scfg_buf(c),n,c+112) {return 0;}
        scfg_fold(c+640,scfg_buf(c),n);
    }
    let ctl=scfg_control(c);
    if scfg_is(c+1408,scfg_len(c+1408,518),"none") {store8(c+1408,0);}
    if scfg_is(ctl,scfg_len(ctl,4096),"none") {store8(ctl,0);}
    if load8(ctl) && !scfg_path(c,ctl,0) {return 0;}
    return scfg_path(c,scfg_known(c),"~/.ssh/known_hosts") && scfg_identities(c);
}
