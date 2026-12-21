import "../../lib/bytes.flex";

fn file_atomic_len(s,limit) {
    if s<=0 {return -1;}
    let n=0;
    while n<=limit && load8(s+n) {n=n+1;}
    if n>limit {return -1;}
    return n;
}

fn file_atomic_decimal(out,v) {
    let n=1;let q=v;
    while q>=10 {q=q/10;n=n+1;}
    let i=n;
    while i {i=i-1;store8(out+i,48+v%10);v=v/10;}
    return n;
}

fn file_atomic_write(fd,p,bytes) {
    while bytes {
        let n=syscall(1,fd,p,bytes,0,0,0);
        if n>0 {p=p+n;bytes=bytes-n;}
        else if n!=-4 {return 0;}
    }
    return 1;
}

// Linux x86-64. Publish beside the destination with one rename, only after
// every row and close succeeded. Leave existing special files untouched.
fn file_atomic_begin(path,tmp) {
    let n=file_atomic_len(path,4064);
    if n<=0 {return -1;}
    let mode=438;
    let stat=syscall(262,-100,path,tmp,256,0,0);
    if !stat {
        let existing=bytes_load32(tmp+24);
        if (existing&61440)!=32768 {return -1;}
        mode=existing&511;
    }else if stat!=-2 {return -1;}
    bytes_copy(tmp,path,n);bytes_copy(tmp+n,".part-",6);n=n+6;
    n=n+file_atomic_decimal(tmp+n,syscall(186,0,0,0,0,0,0));
    store8(tmp+n,45);n=n+1;
    let attempt=0;
    while attempt<16 {
        store8(tmp+n+file_atomic_decimal(tmp+n,attempt),0);
        let fd=syscall(2,tmp,0x800c1,mode,0,0,0);
        if fd!=-17 {return fd;}
        attempt=attempt+1;
    }
    return -1;
}

fn file_atomic_finish(path,tmp,fd,ok) {
    let closed=syscall(3,fd,0,0,0,0,0);
    if ok && !closed && !syscall(82,tmp,path,0,0,0,0) {return 1;}
    syscall(87,tmp,0,0,0,0,0);
    return 0;
}

fn file_atomic_save(path,p,n) {
    if n<0 || (n && p<=0) {return 0;}
    let tmp=alloc(4096);if tmp<=0 {return 0;}
    let fd=file_atomic_begin(path,tmp);let ok=0;
    if fd>=0 {ok=file_atomic_finish(path,tmp,fd,file_atomic_write(fd,p,n));}
    syscall(11,tmp,4096,0,0,0,0);return ok;
}
