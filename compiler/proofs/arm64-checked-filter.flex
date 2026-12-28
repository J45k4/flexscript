import "../backends/arm64-seccomp.flex";
import "seccomp-words.flex";

requires writable_bytes(4096,208);
requires arch>=0 && arch<=0xffffffff && nr>=0 && nr<=0xffffffff;
modifies bytes(4096,208);
ensures result==0x7fff0000 || result==0x50001 || result== -1;
ensures (result==0x7fff0000)==(arch==0xc00000b7 &&
    (nr==93 || nr==94 || nr==215 || (nr==113 && clock && (id==0 || id==1))
    || (nr==278 && random && (flags==0 || flags==1))));
ensures (result== -1)==(arch==0xc00000b7 && nr!=93 && nr!=94 && nr!=215 && nr!=113 && nr!=278);
fn ac_filter_prefix(arch,nr,clock,random,id,flags) {
    let p=4096;
    let end=am_prefix(p,clock,random);
    assert end==p+208;
    return sc_read_prefix(p,arch,nr,id,flags);
}

// Any length is acceptable. The other five arguments must be exact.
requires writable_bytes(4096,256);
requires nr>=0 && nr<=0xffffffff;
modifies bytes(4096,256);
ensures result==0x7fff0000 || result==0x50001 || result== -1;
ensures (result== -1)==(nr!=222);
ensures (result==0x7fff0000)==(nr==222 && !addr && prot==3 && flags==34 && fd== -1 && !offset);
fn ac_filter_mmap(nr,addr,prot,flags,fd,offset) {
    let p=4096;
    let end=ns_mmap_rule(p,222);
    assert end==p+256;
    return sc_read_mmap(p,nr,addr,prot,flags,fd,offset);
}

requires writable_bytes(4096,40);
requires n>=1 && n<=128 && call>=0 && call<=0xffffffff;
modifies bytes(4096,40);
ensures (result== -1)==(call!=63);
ensures (result== -2)==(call==63 && (fd<0 || fd>0xffffffff));
ensures call!=63 || fd<0 || fd>0xffffffff || result==fd;
fn ac_filter_read(n,call,fd) {
    let p=4096;
    let end=ns_fd_header(p,63,n);
    assert end==p+40;
    return sc_read_io(p,n,call,fd);
}

requires writable_bytes(4096,40);
requires n>=1 && n<=128 && call>=0 && call<=0xffffffff;
modifies bytes(4096,40);
ensures (result== -1)==(call!=64);
ensures (result== -2)==(call==64 && (fd<0 || fd>0xffffffff));
ensures call!=64 || fd<0 || fd>0xffffffff || result==fd;
fn ac_filter_write(n,call,fd) {
    let p=4096;
    let end=ns_fd_header(p,64,n);
    assert end==p+40;
    return sc_read_io(p,n,call,fd);
}

requires writable_bytes(4096,40);
requires n>=1 && n<=128 && call>=0 && call<=0xffffffff;
modifies bytes(4096,40);
ensures (result== -1)==(call!=57);
ensures (result== -2)==(call==57 && (fd<0 || fd>0xffffffff));
ensures call!=57 || fd<0 || fd>0xffffffff || result==fd;
fn ac_filter_close(n,call,fd) {
    let p=4096;
    let end=ns_fd_header(p,57,n);
    assert end==p+40;
    return sc_read_io(p,n,call,fd);
}

requires writable_bytes(4096,88);
requires n>=1 && n<=128 && call>=0 && call<=0xffffffff;
modifies bytes(4096,88);
ensures (result== -1)==(call!=210);
ensures (result== -2)==(call==210 && (how<0 || how>2 || fd<0 || fd>0xffffffff));
ensures call!=210 || how<0 || how>2 || fd<0 || fd>0xffffffff || result==fd;
fn ac_filter_shutdown(n,call,fd,how) {
    let p=4096;
    let end=ns_fd_header(p,210,n);
    assert end==p+88;
    return sc_read_shutdown(p,n,call,fd,how);
}

requires writable_bytes(4096,184);
requires n>=1 && n<=128 && call>=0 && call<=0xffffffff;
modifies bytes(4096,184);
ensures (result== -1)==(call!=206);
ensures (result>=0)==(call==206 && !addr && !len && fd>=0 && fd<=0xffffffff && !(flags&~0x4040));
ensures result== -1 || result== -2 || (result>=0 && result==fd);
fn ac_filter_send(n,call,fd,addr,len,flags) {
    let p=4096;
    let end=ns_fd_header(p,206,n);
    assert end==p+184;
    return sc_read_connected(p,n,call,fd,addr,len,flags);
}

requires writable_bytes(4096,184);
requires n>=1 && n<=128 && call>=0 && call<=0xffffffff;
modifies bytes(4096,184);
ensures (result== -1)==(call!=207);
ensures (result>=0)==(call==207 && !addr && !len && fd>=0 && fd<=0xffffffff && !(flags&~0x162));
ensures result== -1 || result== -2 || (result>=0 && result==fd);
fn ac_filter_receive(n,call,fd,addr,len,flags) {
    let p=4096;
    let end=ns_fd_header(p,207,n);
    assert end==p+184;
    return sc_read_connected(p,n,call,fd,addr,len,flags);
}

requires writable_bytes(4096,200);
requires n>=1 && n<=128 && call>=0 && call<=0xffffffff;
modifies bytes(4096,200);
ensures (result== -1)==(call!=25);
ensures (result>=0)==(call==25 && fd>=0 && fd<=0xffffffff &&
    ((cmd==3 && !arg) || (cmd==4 && arg==2050) || (cmd==2 && arg==1)));
ensures result== -1 || result== -2 || (result>=0 && result==fd);
fn ac_filter_fcntl(n,call,fd,cmd,arg) {
    let p=4096;
    let end=ns_fd_header(p,25,n);
    assert end==p+200;
    return sc_read_fcntl(p,n,call,fd,cmd,arg);
}

requires writable_bytes(4096,160);
requires n>=0 && n<=128 && call>=0 && call<=0xffffffff;
modifies bytes(4096,160);
ensures (result== -1)==(!n || call!=73);
ensures (result==0x7fff0000)==(n && call==73 && nfds==1 && !mask && size==8);
ensures (result==0x50001)==(n && call==73 && (nfds!=1 || mask || size!=8));
fn ac_filter_ppoll(n,call,nfds,mask,size) {
    let p=4096;
    let end=am_ppoll_rule(p,n);
    if end==p {return -1;}
    assert end==p+160;
    let step=sc_jump(load64(p),call);
    if step==20 {return -1;}
    assert step==1;
    let next=sc_pair(p+8,24,nfds);if next!= -1 {return next;}
    next=sc_pair(p+56,40,mask);if next!= -1 {return next;}
    next=sc_pair(p+104,48,size);if next!= -1 {return next;}
    return sc_ret(load64(p+152));
}

requires writable_bytes(4096,472);
modifies bytes(4096,472);
ensures result==0x50001;
fn ac_filter_default() {
    let size=am_filter(4096,0,0,0,0,0);
    assert size==59;
    return sc_ret(load64(4096+58*8));
}

ensures (result==0)==(r<0 || r>128 || w<0 || w>128 || s<0 || s>128);
ensures !result || (result>=59 && result<=1086 && result*8<=12288);
ensures !result || (r+6<=255 && w+6<=255 && s+26<=255);
fn ac_filter_length(r,w,s) {
    let count=am_length(r,w,s);
    if count {
        assert r>=0 && r<=128 && w>=0 && w<=128 && s>=0 && s<=128;
        assert 5*s>=0 && 5*s<=640;
        assert r+w>=0 && r+w<=256;
        let base=59+r+w+5*s;
        assert base>=59 && base<=955;
    }
    return count;
}
