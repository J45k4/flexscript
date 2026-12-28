// Offline tests for the actual CLI parser, login policy and PK_OK decoder.
import "../cli.flex";

fn cli_args(w,argv) {
    store64(w+16,"/home/test");store64(w+24,"user");
    store64(argv,"flexssh");store64(argv+8,"-Fnone");store64(argv+16,"-Tv");
    store64(argv+24,"-p");store64(argv+32,"2022");
    store64(argv+40,"-i");store64(argv+48,"~/.ssh/private");
    store64(argv+56,"-oBatchMode=yes");store64(argv+64,"-Jalice@[::1]:2323");
    store64(argv+72,"--");store64(argv+80,"bob@Host");
    store64(argv+88,"printf");store64(argv+96,"-p");store64(argv+104,"33");
    if !scl_options(w,14,argv) {return 1;}
    let c=load64(w);let r=load64(w+192);let other=ssh_route_config(r,0);
    if ssh_route_count(r)!=1 || ssh_route_config(r,1)!=c {return 1;}
    if !scl_equal(ssh_config_host(c),"host") || !scl_equal(ssh_config_user(c),"bob")
        || ssh_config_port(c)!=2022 || !scl_equal(ssh_config_identity(c,0),"/home/test/.ssh/private")
        || !ssh_config_batch(c) || ssh_config_ask(c) || load64(w+48)!=1 || !load64(w+136)
        || !scl_equal(load64(w+152),"printf -p 33") {return 2;}
    if !scl_equal(ssh_config_host(other),"::1") || ssh_config_port(other)!=2323
        || !scl_equal(ssh_config_user(other),"alice") || !ssh_config_batch(other)
        || ssh_config_ask(other) || ssh_config_jump(other) {return 3;}
    return 0;
}
fn cli_rules(w) {
    if !scl_forward(w,1,"127.0.0.1:0:[::1]:443") || !scl_forward(w,2,"1234:example.org:23")
        || !scl_forward(w,3,"localhost:2222") {return 4;}
    let a=scl_rule(w,0);let b=scl_rule(w,1);let c=scl_rule(w,2);
    if load64(a)!=1 || load64(a+8) || load64(a+16)!=443 || !scl_equal(a+32,"::1")
        || load64(b)!=2 || load64(b+8)!=1234 || load64(b+16)!=23 || !scl_equal(b+32,"example.org")
        || load64(c)!=3 || load64(c+8)!=2222 || load64(c+16) {return 5;}
    if scl_forward(w,1,"*:22:host:22") || scl_forward(w,3,"0.0.0.0:0")
        || scl_forward(w,1,"1234:[::1:22") || scl_forward(w,2,"0::23")
        || scl_forward(w,3,"65536") || load64(w+112)!=3 {return 6;}
    let i=3;
    while i<16 {
        if !scl_forward(w,3,"0") {return 7;}
        i=i+1;
    }
    if scl_forward(w,3,"0") || load64(w+112)!=16 {return 8;}
    return 0;
}
fn cli_pk(s,pub) {
    let c=sw_begin(s+896,st_in(s),256);
    sw_byte(c,60);sw_text(c,"ssh-ed25519");sw_ed_put(c,pub,32);
    let len=sw_size(c);let expected=st_out(s);cr_copy(expected,st_in(s)+1,70);
    if len!=71 || scl_offer_reply(s,len,expected,70)!=1 {return 9;}
    let n=0;
    while n<len {
        if scl_offer_reply(s,n,expected,70)!= -1 {return 10;}
        n=n+1;
    }
    if scl_offer_reply(s,len+1,expected,70)!= -1 {return 11;}
    let i=0;
    while i<len {
        let p=st_in(s)+i;let b=load8(p);store8(p,b^1);
        if scl_offer_reply(s,len,expected,70)!= -1 {return 12;}
        store8(p,b);i=i+1;
    }
    store8(st_in(s),52);
    if scl_offer_reply(s,1,expected,70)!= -1 {return 13;}
    sw_begin(c,st_in(s),256);sw_byte(c,51);sw_text(c,"password,publickey");sw_byte(c,0);
    len=sw_size(c);
    if scl_offer_reply(s,len,expected,70)!=0 || scl_offer_reply(s,len-1,expected,70)!= -1
        || scl_offer_reply(s,len+1,expected,70)!= -1 {return 14;}
    store8(st_in(s)+len-1,1);
    if scl_offer_reply(s,len,expected,70)!= -1 {return 15;}
    sw_begin(c,st_in(s),256);sw_byte(c,51);sw_text(c,"password");sw_byte(c,0);
    if scl_offer_reply(s,sw_size(c),expected,70)!= -1 {return 16;}
    return 0;
}
// Encoded security-key offers vary with the relying-party name. Check
// every supported comparison length, including every tail length of the
// byte comparator. A short packet must fail even with a matching buffer.
fn cli_sk_echo(s) {
    let packet=st_in(s);let offer=st_out(s);store8(packet,60);
    let i=0;
    while i<420 {
        store8(offer+i,i);store8(packet+1+i,i);i=i+1;
    }
    let n=108;
    while n<=420 {
        if scl_offer_reply(s,n+1,offer,n)!=1 || scl_offer_reply(s,n,offer,n)!= -1
            || scl_offer_reply(s,n+2,offer,n)!= -1 {return 23;}
        let last=load8(packet+n);
        store8(packet+n,last^1);
        if scl_offer_reply(s,n+1,offer,n)!= -1 {return 24;}
        store8(packet+n,last);
        n=n+1;
    }
    if scl_offer_reply(s,108,offer,107)!= -1 || scl_offer_reply(s,422,offer,421)!= -1 {return 25;}
    return 0;
}
fn cli_gates(s) {
    let mode=0;
    while mode<=7 {
        let ok=mode==0 || mode==5 || mode==7;
        if !scl_auth_permitted(mode,0,0) || scl_auth_permitted(mode,1,0)!=ok
            || scl_auth_permitted(mode,1,1) {return 17;}
        mode=mode+1;
    }
    store64(s+32,1);
    if scl_login(0,s,0,0) || scl_login(0,s,0,1) {return 18;}
    store64(s+32,3);
    if !sg_idle(s) || !sc_allocate(s,0) || !ssh_channel_select(s,0) || sg_idle(s)
        || !ssh_channel_select(s,1) || !sc_release(s) || !sg_idle(s) {return 19;}
    store64(sg_ports(s)+56,22);
    if sg_idle(s) {return 20;}
    store64(sg_ports(s)+56,0);store64(sg_operation(s),2);
    if sg_idle(s) {return 21;}
    return 0;
}
fn main() {
    let w=cr_alloc(scl_size());let argv=cr_alloc(128);let s=cr_alloc(st_size());
    if !w || !argv || !s {return 22;}
    let result=cli_args(w,argv);
    if !result {result=cli_rules(w);}
    if !result {result=cli_pk(s,argv);}
    if !result {result=cli_sk_echo(s);}
    if !result {result=cli_gates(s);}
    scl_free(w);cr_free(argv,128);cr_free(s,st_size());
    return result;
}
