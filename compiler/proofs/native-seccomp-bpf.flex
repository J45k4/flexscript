import "../seccomp-filter.flex";
import "seccomp-words.flex";

// The architecture check precedes every grant. No x32 syscall can match
// these exact comparisons, including a tagged exit or exit_group.
requires writable_bytes(4096,208);
requires arch>=0 && arch<=0xffffffff && nr>=0 && nr<=0xffffffff;
modifies bytes(4096,208);
ensures result==0x7fff0000 || result==0x50001 || result== -1;
ensures (result==0x7fff0000)==(arch==0xc000003e &&
    (nr==60 || nr==231 || nr==11 || (nr==228 && clock && (id==0 || id==1))
    || (nr==318 && random && (flags==0 || flags==1))));
ensures (result== -1)==(arch==0xc000003e && nr!=60 && nr!=231 && nr!=11 && nr!=228 && nr!=318);
fn sc_prove_prefix(arch,nr,clock,random,id,flags) {
    let p=4096;
    let end=ns_prefix(p,clock,random);
    assert end==p+208;
    return sc_read_prefix(p,arch,nr,id,flags);
}

// Any length is acceptable. The other five arguments must be exact.
requires writable_bytes(4096,256);
requires nr>=0 && nr<=0xffffffff;
modifies bytes(4096,256);
ensures result==0x7fff0000 || result==0x50001 || result== -1;
ensures (result== -1)==(nr!=9);
ensures (result==0x7fff0000)==(nr==9 && !addr && prot==3 && flags==34 && fd== -1 && !offset);
fn sc_prove_mmap(nr,addr,prot,flags,fd,offset) {
    let p=4096;
    let end=ns_mmap(p);
    assert end==p+256;
    return sc_read_mmap(p,nr,addr,prot,flags,fd,offset);
}

requires writable_bytes(4096,40);
requires n>=1 && n<=128 && call>=0 && call<=0xffffffff;
modifies bytes(4096,40);
ensures (result== -1)==(call!=0);
ensures (result== -2)==(call==0 && (fd<0 || fd>0xffffffff));
ensures call!=0 || fd<0 || fd>0xffffffff || result==fd;
fn sc_prove_read(n,call,fd) {
    let p=4096;
    let end=ns_fd_header(p,0,n);
    assert end==p+40;
    return sc_read_io(p,n,call,fd);
}

requires writable_bytes(4096,40);
requires n>=1 && n<=128 && call>=0 && call<=0xffffffff;
modifies bytes(4096,40);
ensures (result== -1)==(call!=1);
ensures (result== -2)==(call==1 && (fd<0 || fd>0xffffffff));
ensures call!=1 || fd<0 || fd>0xffffffff || result==fd;
fn sc_prove_write(n,call,fd) {
    let p=4096;
    let end=ns_fd_header(p,1,n);
    assert end==p+40;
    return sc_read_io(p,n,call,fd);
}

requires writable_bytes(4096,40);
requires n>=1 && n<=128 && call>=0 && call<=0xffffffff;
modifies bytes(4096,40);
ensures (result== -1)==(call!=3);
ensures (result== -2)==(call==3 && (fd<0 || fd>0xffffffff));
ensures call!=3 || fd<0 || fd>0xffffffff || result==fd;
fn sc_prove_close(n,call,fd) {
    let p=4096;
    let end=ns_fd_header(p,3,n);
    assert end==p+40;
    return sc_read_io(p,n,call,fd);
}

requires writable_bytes(4096,88);
requires n>=1 && n<=128 && call>=0 && call<=0xffffffff;
modifies bytes(4096,88);
ensures (result== -1)==(call!=48);
ensures (result== -2)==(call==48 && (how<0 || how>2 || fd<0 || fd>0xffffffff));
ensures call!=48 || how<0 || how>2 || fd<0 || fd>0xffffffff || result==fd;
fn sc_prove_shutdown(n,call,fd,how) {
    let p=4096;
    let end=ns_fd_header(p,48,n);
    assert end==p+88;
    return sc_read_shutdown(p,n,call,fd,how);
}

requires writable_bytes(4096,184);
requires n>=1 && n<=128 && call>=0 && call<=0xffffffff;
modifies bytes(4096,184);
ensures (result== -1)==(call!=44);
ensures (result>=0)==(call==44 && !addr && !len && fd>=0 && fd<=0xffffffff && !(flags&~0x4040));
ensures result== -1 || result== -2 || (result>=0 && result==fd);
fn sc_prove_send(n,call,fd,addr,len,flags) {
    let p=4096;
    let end=ns_fd_header(p,44,n);
    assert end==p+184;
    return sc_read_connected(p,n,call,fd,addr,len,flags);
}

requires writable_bytes(4096,184);
requires n>=1 && n<=128 && call>=0 && call<=0xffffffff;
modifies bytes(4096,184);
ensures (result== -1)==(call!=45);
ensures (result>=0)==(call==45 && !addr && !len && fd>=0 && fd<=0xffffffff && !(flags&~0x162));
ensures result== -1 || result== -2 || (result>=0 && result==fd);
fn sc_prove_receive(n,call,fd,addr,len,flags) {
    let p=4096;
    let end=ns_fd_header(p,45,n);
    assert end==p+184;
    return sc_read_connected(p,n,call,fd,addr,len,flags);
}

requires writable_bytes(4096,112);
requires n>=0 && n<=128 && call>=0 && call<=0xffffffff;
modifies bytes(4096,112);
ensures (result== -1)==(!n || call!=7);
ensures (result==0x7fff0000)==(n && call==7 && nfds==1 && timeout>=0 && timeout<=2147483647);
ensures (result==0x50001)==(n && call==7 && (nfds!=1 || timeout<0 || timeout>2147483647));
fn sc_prove_poll(n,call,nfds,timeout) {
    let p=4096;
    let end=ns_poll(p,n);
    if end==p {return -1;}
    assert end==p+112;
    let step=sc_jump(load64(p),call);
    if step==14 {return -1;}
    assert step==1;
    let next=sc_pair(p+8,24,nfds);
    if next!= -1 {return next;}
    next=sc_scalar(p+56,32,timeout);
    if next!= -1 {return next;}
    return sc_ret(load64(p+104));
}

requires writable_bytes(4096,200);
requires n>=1 && n<=128 && call>=0 && call<=0xffffffff;
modifies bytes(4096,200);
ensures (result== -1)==(call!=72);
ensures (result>=0)==(call==72 && fd>=0 && fd<=0xffffffff &&
    ((cmd==3 && !arg) || (cmd==4 && arg==2050) || (cmd==2 && arg==1)));
ensures result== -1 || result== -2 || (result>=0 && result==fd);
fn sc_prove_fcntl(n,call,fd,cmd,arg) {
    let p=4096;
    let end=ns_fd_header(p,72,n);
    assert end==p+200;
    return sc_read_fcntl(p,n,call,fd,cmd,arg);
}

// A miss advances one entry (DENY after the last). A hit jumps directly
// to ALLOW. Both properties hold for every index, including n=128.
requires writable_bytes(4096,8);
requires n>=1 && n<=128 && i>=0 && i<n;
requires wanted>=0 && wanted<=2147483647 && fd>=0 && fd<=0xffffffff;
modifies bytes(4096,8);
ensures fd!=wanted || result==n+1;
ensures fd==wanted || result==i+1;
fn sc_prove_choice(n,i,wanted,fd) {
    ns_fd_choice(4096,wanted,n,i);
    let insn=load64(4096);
    assert ((insn>>32)&0xffffffff)==wanted;
    if fd!=wanted {
        let miss=sc_jump(insn,fd);
        assert miss==1;
        return i+miss;
    }
    // Decode after establishing which successor the comparison selects.
    // Only the matching path adds the encoded distance to the index.
    assert ((insn>>32)&0xffffffff)==fd;
    let next=sc_jump(insn,fd);
    assert next==1+((insn>>16)&255);
    assert i+1+((insn>>16)&255)==n+1;
    assert i+next==n+1;
    return i+next;
}

requires writable_bytes(4096,16);
modifies bytes(4096,16);
ensures (result==0x7fff0000)==(match!=0);
ensures (result==0x50001)==(match==0);
fn sc_prove_end(match) {
    let end=ns_fd_end(4096);
    assert end==4112;
    if match {return sc_ret(load64(4104));}
    return sc_ret(load64(4096));
}

requires writable_bytes(4096,472);
modifies bytes(4096,472);
ensures result==0x50001;
fn sc_prove_default() {
    let size=ns_filter(4096,0,0,0,0,0);
    assert size==59;
    return sc_ret(load64(4096+58*8));
}
