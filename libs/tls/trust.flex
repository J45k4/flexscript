// Native Linux and Windows trust sources. Paths are caller-owned C strings.
// No process environment, network, global cache or shared mutable state.
import "trust-memory.flex";
import "../../lib/platform/host.flex";

// Linux struct stat. Admit a regular file only if all its bytes fit in
// the remaining input budget. Check size, mtime and ctime again after I/O.
fn tt_regular(st,left) {
    let n=load64(st+48);
    if (load64(st+24)&0xf000)!=0x8000 || n<1 || n>left {return 0;}
    return n;
}
fn tt_stable(st) {
    return load64(st+48)==load64(st+192) && crypto_equal(st+88,st+232,32);
}
fn tt_unchanged(fd,st) {
    return !syscall(5,fd,st+144,0,0,0,0) && tt_stable(st);
}
fn tt_read_left(left,got,interrupts) {
    if got== -4 && interrupts<8 {return left;}
    if got<1 || got>left {return -1;}
    return left-got;
}
fn tt_read(fd,p,n) {
    let left=n;let interrupts=0;
    while left>=0 {
        let got=syscall(0,fd,p+n-left,left+1,0,0,0);
        if !got {return left==0;}
        left=tt_read_left(left,got,interrupts);
        if got== -4 {interrupts=interrupts+1;}
    }
    return 0;
}
fn tt_append_file(t,used,fd,st) {
    let n=tt_regular(st,load64(t+8)-used);
    let p=t+tt_prefix()+used;
    if !n || !tt_read(fd,p,n) || !tt_unchanged(fd,st) {return 0;}
    if load8(p)==48 {
        if !tt_add(t,p,n) {return 0;}
    }else if !tt_pem(t,p,n) {return 0;}
    return used+n;
}

// Linux getdents64. Require a name and a NUL inside this record. Names
// passed to openat must be single components relative to the open directory.
fn tt_record(p,n) {
    if n<20 {return 0;}
    let size=load8(p+16)|(load8(p+17)<<8);
    if size<20 || size>n {return 0;}
    return size;
}
requires n>=1 && n<=8173 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result>=0 && result<=255 && result<n;
ensures !result || load8(p+result)==0;
fn tt_name(p,n) {
    let i=0;
    invariant i>=0 && i<=n;
    decreases n-i;
    while i<n && load8(p+i) {
        if load8(p+i)==47 {return 0;}
        i=i+1;
    }
    if i>=n || i>255 {return 0;}
    return i;
}
requires n>=0 && n<=255 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==0 || result==1;
ensures !result || (n>=10 && load8(p+8)==46);
ensures !result || (forall j in 0..8: (load8(p+j)>=48 && load8(p+j)<=57) ||
    ((load8(p+j)|32)>=97 && (load8(p+j)|32)<=102));
fn tt_hashed(p,n) {
    if n<10 || load8(p+8)!=46 {return 0;}
    let i=0;
    invariant i>=0 && i<=8;
    invariant forall j in 0..8: j>=i || (load8(p+j)>=48 && load8(p+j)<=57) ||
        ((load8(p+j)|32)>=97 && (load8(p+j)|32)<=102);
    decreases 8-i;
    while i<8 {
        if cr_hex_value(load8(p+i))<0 {return 0;}
        i=i+1;
    }
    i=9;
    invariant i>=9 && i<=n;
    decreases n-i;
    while i<n {
        let c=load8(p+i);
        if c<48 || c>57 {return 0;}
        i=i+1;
    }
    return 1;
}
fn tt_named(p,n) {
    if n<=4 || load8(p)==46 {return 0;}
    let ext=cr_load32le(p+n-4)|0x20202000;
    return ext==0x6d65702e || ext==0x7472632e || ext==0x7265632e || ext==0x7265642e; // .pem .crt .cer .der
}
fn tt_select(p,n,hashed_only) {return tt_hashed(p,n) || (!hashed_only && tt_named(p,n));}
fn tt_open(dir,path) {
    // O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOCTTY. Distribution CA
    // bundles and directory entries are commonly symlinks.
    return syscall(257,dir,path,0x80900,0,0,0);
}
fn tt_child(t,used,dir,name,st) {
    let fd=tt_open(dir,name);
    if fd<0 {return 0;}
    let next=0;
    if !syscall(5,fd,st,0,0,0,0) {next=tt_append_file(t,used,fd,st);}
    if syscall(3,fd,0,0,0,0,0) {return 0;}
    return next;
}
fn tt_entries(t,fd,buf,hashed_only) {
    let used=0;let entries=0;let interrupts=0;
    while 1 {
        let left=syscall(217,fd,buf,8192,0,0,0);
        if !left {return used>0;}
        if left== -4 && interrupts<8 {interrupts=interrupts+1;}
        else if left<0 || left>8192 {return 0;}
        let p=buf;
        while left>0 {
            let size=tt_record(p,left);
            if !size || entries>=8192 {return 0;}
            entries=entries+1;
            let name=p+19;let n=tt_name(name,size-19);
            if !n {return 0;}
            if tt_select(name,n,hashed_only) {
                used=tt_child(t,used,fd,name,buf+8192);
                if !used {return 0;}
            }
            p=p+size;left=left-size;
        }
    }
    return 0;
}

// Consume the descriptor on every exit. Mode 0 accepts an explicit file
// or directory, 1 a system bundle, 2 a system hashed CA directory.
fn tt_load(fd,mode) {
    let st=cr_alloc(288);let t=0;let ok=0;
    if st && !syscall(5,fd,st,0,0,0,0) {
        if mode!=1 && (load64(st+24)&0xf000)==0x4000 {
            let scratch=cr_alloc(8192+288);
            t=tt_new(tt_limit());
            ok=scratch && t && tt_entries(t,fd,scratch,mode==2) && tt_unchanged(fd,st);
            cr_free(scratch,8192+288);
        }else if mode!=2 {
            t=tt_new(tt_regular(st,tt_limit()));
            ok=t && tt_append_file(t,0,fd,st);
        }
    }
    cr_free(st,288);
    if syscall(3,fd,0,0,0,0,0) || !ok {return tls_trust_free(t);}
    return t;
}
fn tls_trust_file(path) {
    if !cr_span(path,1) {return 0;}
    let fd=tt_open(-100,path); // AT_FDCWD
    if fd<0 {return 0;}
    return tt_load(fd,0);
}

// Prefer one administrator-maintained TLS bundle. Do not silently mix in
// other roots or bypass a malformed, empty or inaccessible installed store.
fn tt_system_path(i) {
    if !i {return "/etc/ssl/certs/ca-certificates.crt";}
    if i==1 {return "/etc/pki/tls/certs/ca-bundle.crt";}
    if i==2 {return "/etc/ssl/ca-bundle.pem";}
    if i==3 {return "/etc/pki/tls/cacert.pem";}
    if i==4 {return "/etc/pki/ca-trust/extracted/pem/tls-ca-bundle.pem";}
    if i==5 {return "/etc/ca-certificates/extracted/tls-ca-bundle.pem";}
    if i==6 {return "/etc/ssl/certs/ca-bundle.crt";}
    if i==7 {return "/etc/ssl/cert.pem";}
    return 0;
}
fn tt_windows_roots() {
    let t=tt_new(tt_limit());if !t {return 0;}
    let p=t+tt_prefix();
    let left=syscall(0x46534341,p,tt_limit(),0,0,0,0);
    if left<=0 || left>tt_limit() {return tls_trust_free(t);}
    while left>0 {
        if left<=8 {return tls_trust_free(t);}
        let n=load64(p);p=p+8;left=left-8;
        if n<1 || n>left || !tt_add(t,p,n) {return tls_trust_free(t);}
        p=p+n;left=left-n;
    }
    return t;
}
fn tls_trust_system() {
    if platform_windows() {return tt_windows_roots();}
    let i=0;let path=tt_system_path(0);
    while path {
        let fd=tt_open(-100,path);
        if fd>=0 {return tt_load(fd,1);}
        if fd!= -2 && fd!= -20 {return 0;} // ENOENT, ENOTDIR
        i=i+1;path=tt_system_path(i);
    }
    let dir=tt_open(-100,"/etc/ssl/certs");
    if dir<0 {return 0;}
    return tt_load(dir,2);
}
