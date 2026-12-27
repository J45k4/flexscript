// Standalone native tests use synthetic messages, guard pages and a private
// socketpair. With an explicit socket argument this is also the binary peer
// for tests/ssh/agent.py. No environment is consulted in either mode.
import "../agent.flex";

fn sa_test_blob(p,b) {
    cr_store32be(p,51);cr_store32be(p+4,11);
    cr_copy(p+8,"ssh-ed25519",11);cr_store32be(p+19,32);
    cr_fill(p+23,b,32);
    return p+55;
}

fn sa_test_list(end) {
    // Opaque alternate algorithm, then two Ed25519 keys. Comments are
    // SSH strings and can be empty or contain NULs.
    let p=end-148;
    store8(p,12);cr_store32be(p+1,3);
    cr_store32be(p+5,11);cr_store32be(p+9,7);cr_copy(p+13,"ssh-rsa",7);
    cr_store32be(p+20,0);
    let first=p+24;
    let c=sa_test_blob(first,1);
    cr_store32be(c,5);cr_fill(c+4,0,5);
    let second=c+9;
    let d=sa_test_blob(second,2);
    cr_store32be(d,0);
    if d+4!=p+147 {return 1;}
    if sa_identity_key(p,147,0)!=first+23 || sa_identity_key(p,147,1)!=second+23 {return 2;}
    if sa_identity_key(p,147,2) || sa_identity_key(p,147,-1) || sa_identity_key(p,148,0) {return 3;}
    // Put every truncated prefix directly against the guard page.
    let copy=end-512;cr_copy(copy,p,147);
    let i=0;
    while i<147 {
        cr_copy(end-i,copy,i);
        if sa_identity_key(end-i,i,0) {return 4;}
        i=i+1;
    }
    cr_copy(p,copy,147);
    // Bad data after the selected key must invalidate the entire reply.
    cr_store32be(d,0xffffffff);
    if sa_identity_key(p,147,0) {return 5;}
    cr_store32be(d,0);cr_store32be(second+19,31);
    if sa_identity_key(p,147,0) {return 6;}
    cr_store32be(second+19,32);cr_store32be(second+4,0xffffffff);
    if sa_identity_key(p,147,0) {return 7;}
    cr_store32be(second+4,11);cr_store32be(second,0xffffffff);
    if sa_identity_key(p,147,0) {return 8;}
    cr_store32be(second,51);cr_store32be(p+1,2);
    if sa_identity_key(p,147,0) {return 9;}
    cr_store32be(p+1,0xffffffff);
    if sa_identity_key(p,147,0) {return 10;}
    cr_store32be(p+1,3);store8(p,5);
    if sa_identity_key(p,147,0) {return 11;}
    return 0;
}

fn sa_test_sign(end) {
    let p=end-88;
    store8(p,14);cr_store32be(p+1,83);cr_store32be(p+5,11);
    cr_copy(p+9,"ssh-ed25519",11);cr_store32be(p+20,64);
    if !sa_signature(p,88) {return 12;}
    let copy=end-512;cr_copy(copy,p,88);
    let i=0;
    while i<88 {
        cr_copy(end-i,copy,i);
        if sa_signature(end-i,i) {return 13;}
        i=i+1;
    }
    cr_copy(p,copy,88);
    i=0;
    while i<24 {
        store8(p+i,load8(p+i)^1);
        if sa_signature(p,88) {return 14;}
        store8(p+i,load8(p+i)^1);
        i=i+1;
    }
    if !sa_signature(p,88) || sa_signature(p,89) {return 15;}
    let pub=p-32;
    cr_fill(pub,0xaa,32);
    let dest=end-64;
    if sa_sign_header(dest,pub,262080,sa_algorithm())!=end || cr_load32be(dest)!=262144
        || load8(dest+4)!=13 || cr_load32be(dest+5)!=51 || cr_load32be(dest+9)!=11
        || !crypto_equal(dest+13,"ssh-ed25519",11) || cr_load32be(dest+24)!=32
        || !crypto_equal(dest+28,pub,32) || cr_load32be(dest+60)!=262080 {return 16;}
    if sa_sign_size(-1) || sa_sign_size(0)!=68 || sa_sign_size(262080)!=262148
        || sa_sign_size(262081) || sa_sign_size(0x7fffffffffffffff) {return 17;}
    return 0;
}

fn sa_test_limits(end) {
    let path=end-108;let out=path-65;
    cr_fill(path,97,108);cr_fill(out,165,65);
    if sa_path_size(path) {return 18;}
    store8(end-1,0);
    if sa_path_size(path)!=107 || sa_path_size(end-2)!=1 || sa_path_size(end-1)
        || sa_path_size(0) || sa_path_size(0x7ffffffffffffff0) {return 19;}
    if ssh_agent_identity(path,-1,out,100) || ssh_agent_identity(path,2048,out,100)
        || ssh_agent_identity(path,0,path,100) || ssh_agent_identity(path,0,0,100)
        || ssh_agent_identity("",0,out,100) || ssh_agent_identity(0,0,out,100)
        || ssh_agent_identity(path,0,out,0) || ssh_agent_identity(path,0,out,2147483648) {return 20;}
    let pub=out-32;
    cr_fill(pub,0,32);
    if ssh_agent_sign(path,0,0,0,out,100) || ssh_agent_sign(path,pub,0,0,0,100)
        || ssh_agent_sign(path,pub,0,0,pub,100) || ssh_agent_sign(path,pub,out+63,1,out,100)
        || ssh_agent_sign(path,pub,0,1,out,100) || ssh_agent_sign(path,pub,0,0,path,100)
        || ssh_agent_sign(path,pub,0,0,out,100) || ssh_agent_sign(path,pub,pub,-1,out,100)
        || ssh_agent_sign(path,pub,pub,262081,out,100) {return 21;}
    let i=0;
    while i<65 {if load8(out+i)!=165 {return 22;}i=i+1;}
    if sa_deadline(-1,1) || sa_deadline(0,0) || sa_deadline(0,-1)
        || sa_deadline(0,2147483648) || sa_deadline(0x7fffffffffffffff,1)
        || sa_deadline(7,2147483647)!=2147483647000007 {return 23;}
    if sa_remaining(10,10) || sa_remaining(10,-1) || sa_remaining(10,11)
        || sa_remaining(2147483647000001,0) || sa_remaining(10,9)!=1 {return 24;}
    if sa_advance(8,-11) || sa_advance(8,-4) || sa_advance(8,0)!=-1
        || sa_advance(8,-32)!=-1 || sa_advance(8,4)!=4 || sa_advance(8,9)!=-1 {return 25;}
    if sa_publish(out,0,32,0,10,9) || sa_publish(out,0,64,1,10,10)
        || sa_publish(out,0,64,1,10,-1) || sa_publish(out,0,32,2,10,9) {return 38;}
    if !sa_publish(end-64,out,64,1,10,9) || !crypto_equal(end-64,out,64) {return 39;}
    return 0;
}

fn sa_test_blocked_send(fd,w) {
    // Shrink SO_SNDBUF, fill it to EAGAIN and leave the peer unread.
    store64(w+64,4096);
    if syscall(54,fd,1,7,w+64,4,0)!=0 {return 0;}
    let k=1;let i=0;
    while k>0 && i<16 {
        k=syscall(44,fd,w+512,3072,16384,0,0);
        i=i+1;
    }
    if k!=-11 {return 0;}
    let start=sa_now(w);
    return !sa_transfer(fd,w+512,1,1,sa_deadline(start,5),w) && sa_now(w)-start>=5000000;
}

fn sa_test_sockets(w) {
    if syscall(53,1,0x80801,0,w,0,0)!=0 {return 26;}
    let a=load64(w)&0xffffffff;let b=load64(w)>>32;
    let end=sa_deadline(sa_now(w),1000);
    let ok=sa_transfer(a,"abc",3,1,end,w) && sa_transfer(a,"xyz",3,1,end,w)
        && !sa_transfer(b,w+32,6,0,0,w) && sa_transfer(b,w+32,6,0,end,w)
        && crypto_equal(w+32,"abcxyz",6);
    let start=sa_now(w);
    if sa_transfer(b,w+32,1,0,sa_deadline(start,5),w) || sa_now(w)-start<5000000 {ok=0;}
    if !sa_test_blocked_send(a,w) {ok=0;}
    syscall(3,b,0,0,0,0,0);
    // EOF and EPIPE must fail without a process-wide SIGPIPE change.
    if sa_transfer(a,w+32,1,0,end,w) || sa_transfer(a,"x",1,1,end,w) {ok=0;}
    syscall(3,a,0,0,0,0,0);
    if !ok {return 27;}
    return 0;
}

fn sa_test_native(w) {
    if syscall(10,w+4096,4096,0,0,0,0)!=0 {return 28;}
    let rc=sa_test_list(w+4096);
    if !rc {rc=sa_test_sign(w+4096);}
    if !rc {rc=sa_test_limits(w+4096);}
    if !rc {rc=sa_test_sockets(w);}
    if syscall(10,w+4096,4096,3,0,0,0)!=0 {return 29;}
    return rc;
}

fn sa_test_io(writing,p,n) {
    while n>0 {
        let k=syscall(writing,writing,p,n,0,0,0);
        if k>0 {p=p+k;n=n-k;}
        else if k!=-4 {return 0;}
    }
    return 1;
}

// Binary driver: uint32 index (0xffffffff to sign), timeout, then for a
// signature the message length, raw key and message. Report one status
// byte and the output, including unchanged canary bytes on failure.
fn sa_test_peer(path,w) {
    if !sa_test_io(0,w,8) {return 30;}
    let index=cr_load32be(w);let ms=cr_load32be(w+4);
    let out=w+17;let pub=w+96;let msg=w+128;
    cr_fill(out-1,165,66);
    let ok=0;let size=32;
    if index==0xffffffff {
        if !sa_test_io(0,w,4) {return 31;}
        let n=cr_load32be(w);
        if n>262080 || !sa_test_io(0,pub,32+n) {return 32;}
        if !n {msg=0;}
        size=64;
        ok=ssh_agent_sign(path,pub,msg,n,out,ms);
    }else {ok=ssh_agent_identity(path,index,out,ms);}
    if load8(out-1)!=165 || load8(out+size)!=165 || (ok!=0 && ok!=1) {return 33;}
    if !ok {
        let i=0;
        while i<size {if load8(out+i)!=165 {return 34;}i=i+1;}
    }
    store8(out-1,ok);
    if !sa_test_io(1,out-1,size+1) {return 35;}
    return 0;
}

fn main(argc,argv) {
    let size=8192;
    if argc==2 {size=128+262080;}
    let w=cr_alloc(size);
    if !w {return 36;}
    let rc=37;
    if argc==1 {rc=sa_test_native(w);}
    if argc==2 {rc=sa_test_peer(load64(argv+8),w);}
    if rc==29 {return rc;} // Guard page still protected.
    cr_free(w,size);
    return rc;
}
