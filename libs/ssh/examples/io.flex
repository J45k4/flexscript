// Small Linux helpers shared by the standalone examples.
fn demo_write(fd,p,n) {
    while n>0 {
        let written=syscall(1,fd,p,n,0,0,0);
        if written>0 {p=p+written;n=n-written;}
        else if written!= -4 {return 0;}
    }
    return 1;
}
fn demo_text(fd,z) {return demo_write(fd,z,sw_len(z));}
fn demo_port(z) {
    if !z || !load8(z) {return -1;}
    let v=0;
    while load8(z) {
        let digit=load8(z)-48;
        if digit<0 || digit>9 {return -1;}
        v=v*10+digit;if v>65535 {return -1;}
        z=z+1;
    }
    return v;
}
fn demo_print_port(port) {
    let line=cr_alloc(8);if !line {return 0;}
    store8(line+7,10);let i=7;
    while port>0 {i=i-1;store8(line+i,48+port%10);port=port/10;}
    let ok=demo_write(1,line+i,8-i);
    cr_free(line,8);return ok;
}
fn demo_match(p,z) {return sw_eq(p,sw_len(p),z);}
fn demo_error(s,reason) {
    demo_text(2,reason);
    if s && load8(ssh_error(s)) {demo_text(2,". ");demo_text(2,ssh_error(s));}
    demo_text(2,"\n");return 255;
}
