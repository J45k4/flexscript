// Interpret the production words as Linux classic BPF. -1 denotes a
// fall-through and -2 an invalid encoding. Neither is a kernel action.

fn sc_load(word) {
    if (word&0xffffffff)!=0x20 {return -2;}
    return (word>>32)&0xffffffff;
}
fn sc_ret(word) {
    if (word&0xffffffff)!=6 {return -2;}
    return (word>>32)&0xffffffff;
}
fn sc_jump(word,a) {
    if (word&65535)!=0x15 {return -2;}
    if ((word>>32)&0xffffffff)==a {return 1+((word>>16)&255);}
    return 1+((word>>24)&255);
}
fn sc_test(p,offset,a) {
    if sc_load(load64(p))!=offset {return -2;}
    let step=sc_jump(load64(p+8),a);
    if step==2 {return -1;}
    if step==1 {return sc_ret(load64(p+16));}
    return -2;
}
fn sc_pair(p,offset,x) {
    let next=sc_test(p,offset,x&0xffffffff);
    if next!= -1 {return next;}
    return sc_test(p+24,offset+4,(x>>32)&0xffffffff);
}
fn sc_scalar(p,offset,x) {
    let next=sc_test(p,offset+4,(x>>32)&0xffffffff);
    if next!= -1 {return next;}
    if sc_load(load64(p+24))!=offset {return -2;}
    let word=load64(p+32);
    let op=word&65535;let k=(word>>32)&0xffffffff;
    let a=x&0xffffffff;
    let yes=0;
    if op==0x25 {yes=a>k;}
    else if op==0x45 {yes=a&k;}
    else {return -2;}
    let skip=(word>>24)&255;
    if yes {skip=(word>>16)&255;}
    if skip==1 {return -1;}
    if skip==0 {return sc_ret(load64(p+40));}
    return -2;
}
fn sc_action(p,nr) {
    let step=sc_jump(load64(p),nr);
    if step==2 {return -1;}
    if step==1 {return sc_ret(load64(p+8));}
    return -2;
}
fn sc_optional(p,nr,offset,value) {
    let step=sc_jump(load64(p),nr);
    if step==8 {return -1;}
    if step!=1 {return -2;}
    let next=sc_scalar(p+8,offset,value);
    if next!= -1 {return next;}
    return sc_ret(load64(p+56));
}

// For descriptor rules return -1 to continue to the next syscall rule,
// -2 after checking a kernel denial, or the word passed to the JEQ list.
fn sc_descriptor(p,fd) {
    let next=sc_test(p,20,(fd>>32)&0xffffffff);
    if next==0x50001 {return -2;}
    if next!= -1 || sc_load(load64(p+24))!=16 {return -3;}
    return fd&0xffffffff;
}

// For a command hit, only a jump to the beginning of the common
// descriptor test counts as success. A miss must land on the next pair.
fn sc_command(p,cmd,arg,end) {
    let step=sc_jump(load64(p),cmd&0xffffffff);
    if step==4 {return -1;}
    if step!=1 || sc_load(load64(p+8))!=32 {return -2;}
    step=sc_jump(load64(p+16),arg&0xffffffff);
    if step==1 {return sc_ret(load64(p+24));}
    if p+16+8*step==end {return 1;}
    return -2;
}
fn sc_fcntl(p,cmd,arg) {
    let next=sc_test(p,28,(cmd>>32)&0xffffffff);
    if next!= -1 {return next;}
    next=sc_test(p+24,36,(arg>>32)&0xffffffff);
    if next!= -1 {return next;}
    if sc_load(load64(p+48))!=24 {return -2;}
    next=sc_command(p+56,cmd,arg,p+160);if next!= -1 {return next;}
    next=sc_command(p+88,cmd,arg,p+160);if next!= -1 {return next;}
    next=sc_command(p+120,cmd,arg,p+160);if next!= -1 {return next;}
    return sc_ret(load64(p+152));
}

fn sc_read_prefix(p,arch,nr,id,flags) {
    let next=sc_test(p,4,arch);
    if next!= -1 {return next;}
    if sc_load(load64(p+24))!=0 {return -2;}
    next=sc_action(p+32,nr);if next!= -1 {return next;}
    next=sc_action(p+48,nr);if next!= -1 {return next;}
    next=sc_action(p+64,nr);if next!= -1 {return next;}
    next=sc_optional(p+80,nr,16,id);if next!= -1 {return next;}
    return sc_optional(p+144,nr,32,flags);
}
fn sc_read_mmap(p,nr,addr,prot,flags,fd,offset) {
    let step=sc_jump(load64(p),nr);
    if step==32 {return -1;}
    if step!=1 {return -3;}
    let next=sc_pair(p+8,16,addr);if next!= -1 {return next;}
    next=sc_pair(p+56,32,prot);if next!= -1 {return next;}
    next=sc_pair(p+104,40,flags);if next!= -1 {return next;}
    next=sc_pair(p+152,48,fd);if next!= -1 {return next;}
    next=sc_pair(p+200,56,offset);if next!= -1 {return next;}
    return sc_ret(load64(p+248));
}
fn sc_read_io(p,n,call,fd) {
    let step=sc_jump(load64(p),call);
    if step==n+7 {return -1;}
    if step!=1 {return -3;}
    return sc_descriptor(p+8,fd);
}
fn sc_read_shutdown(p,n,call,fd,how) {
    let step=sc_jump(load64(p),call);
    if step==n+13 {return -1;}
    if step!=1 {return -3;}
    let next=sc_scalar(p+8,24,how);
    if next!= -1 {if next==0x50001 {return -2;}return -3;}
    return sc_descriptor(p+56,fd);
}
fn sc_read_connected(p,n,call,fd,addr,len,flags) {
    let step=sc_jump(load64(p),call);
    if step==n+25 {return -1;}
    if step!=1 {return -3;}
    let next=sc_pair(p+8,48,addr);
    if next!= -1 {if next==0x50001 {return -2;}return -3;}
    next=sc_pair(p+56,56,len);
    if next!= -1 {if next==0x50001 {return -2;}return -3;}
    next=sc_scalar(p+104,40,flags);
    if next!= -1 {if next==0x50001 {return -2;}return -3;}
    return sc_descriptor(p+152,fd);
}
fn sc_read_fcntl(p,n,call,fd,cmd,arg) {
    let step=sc_jump(load64(p),call);
    if step==n+27 {return -1;}
    if step!=1 {return -3;}
    let next=sc_fcntl(p+8,cmd,arg);
    if next!=1 {if next==0x50001 {return -2;}return -3;}
    return sc_descriptor(p+168,fd);
}
