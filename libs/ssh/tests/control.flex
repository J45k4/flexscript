// Offline control protocol, filesystem metadata and multiplexing policy.
import "../control.flex";

fn sctl_test_endpoint(w) {
    let st=w+288;let uid=0x87543210;
    cr_store32le(st+24,0x41c0);cr_store32le(st+28,uid);
    if !sctl_directory(st,uid) || sctl_directory(st,uid+1) || sctl_private(st,uid) {return 1;}
    let bit=1;
    while bit<=32 {
        cr_store32le(st+24,0x41c0|bit);
        if sctl_directory(st,uid) {return 2;}
        bit=bit*2;
    }
    cr_store32le(st+24,0xc180);store64(st+16,1);
    store64(st,91);store64(st+8,0x1234567887654321);
    if !sctl_same(st,uid,91,0x1234567887654321,0xc180) || sctl_same(st,uid+1,91,0x1234567887654321,0xc180)
        || sctl_same(st,uid,92,0x1234567887654321,0xc180) || sctl_same(st,uid,91,0x87654321,0xc180)
        || sctl_same(st,uid,91,0x1234567887654321,0xc100) {return 3;}
    store64(st+16,2);
    if sctl_private(st,uid) {return 4;}
    store64(st+16,1);cr_store32le(st+24,0xa180);
    if sctl_private(st,uid) {return 5;}
    cr_store32le(st+24,0xc1b6);
    if sctl_private(st,uid) {return 6;}
    cr_store32le(w,23);cr_store32le(w+4,uid);
    if !sctl_credential(w,12,uid) || sctl_credential(w,11,uid) || sctl_credential(w,13,uid)
        || sctl_credential(w,12,0x7543210) {return 7;}
    cr_store32le(w,0);
    if sctl_credential(w,12,uid) {return 8;}
    let addr=w+176;
    if sctl_address(addr,3,0)!=18 || load8(addr)!=1 || load8(addr+1)
        || !sw_eq(addr+2,15,"/proc/self/fd/3") {return 9;}
    if sctl_address(addr,2147483647,"x")!=29 || !sw_eq(addr+2,26,"/proc/self/fd/2147483647/x")
        || sctl_address(addr,-1,"x") {return 10;}
    cr_fill(w+64,97,92);store8(w+156,0);store8(addr+110,42);
    if sctl_address(addr,3,w+64) {return 11;}
    store8(w+155,0);
    if sctl_address(addr,3,w+64)!=110 || load8(addr+109) || load8(addr+110)!=42 {return 12;}
    return 0;
}
fn sctl_test_frames(w) {
    let p=w+32;let kind=1;
    while kind<=3 {
        let command="";if kind==1 {command="printf test";}
        let n=sctl_request(w,kind,"[::1]",22,"user",command);
        if !n || sctl_parse(w,n,"[::1]",22,"user") || sctl_parse(w,n,"::1",23,"user")
            || sctl_parse(w,n,"::1",22,"User") || sctl_parse(w,n,"::1",22,"usr")
            || sctl_parse(w,n,"::1",22,"user")!=kind {return 13;}
        if kind==1 && !sw_eq(load64(w),11,command) {return 14;}
        let i=0;
        while i<n {
            if sctl_parse(w,i,"::1",22,"user") {return 15;}
            i=i+1;
        }
        cr_store32be(p+4,n-7);
        if sctl_parse(w,n+1,"::1",22,"user") {return 16;}
        kind=kind+1;
    }
    let size=sctl_request(w,1,"h",1,"u","abc");
    if size!=29 || sctl_frame(p,size)!=1 {return 17;}
    store8(p+27,0);
    if sctl_parse(w,size,"h",1,"u") {return 18;}
    cr_store32be(p+12,0xffffffff);
    if sctl_parse(w,size,"h",1,"u") {return 19;}
    if sctl_request(w,1,"[bad]",22,"u","cmd") || sctl_request(w,2,"h",22,"u","cmd")
        || sctl_request(w,3,"h",0,"u","") || sctl_request(w,3,"h",65536,"u","")
        || sctl_request(w,1,"h",22,"","cmd") || sctl_request(w,1,"",22,"u","cmd")
        || sctl_request(w,1,"h",22,"u","") {return 20;}
    if sctl_header(p,4,0) || sctl_header(p,6,32769) || sctl_header(p,5,1) || sctl_header(p,8,3)
        || sctl_header(p,0,0) || sctl_header(p,132,0) {return 21;}
    if sctl_header(p,8,4)!=12 || sctl_frame(p,12)!=8 || sctl_frame(p,13) {return 22;}
    store8(p,0);
    if sctl_frame(p,12) {return 23;}
    let name=w+34000;let command=w+35000;
    cr_fill(name,97,255);store8(name+255,0);
    cr_fill(command,127,32769);store8(command+32769,0);
    if sctl_request(w,1,name,65535,name,command) {return 24;}
    store8(command+32768,0);store8(p+33303,51);
    size=sctl_request(w,1,name,65535,name,command);
    if size!=33302 || sctl_parse(w,size,name,65535,name)!=1
        || !sw_eq(load64(w),32768,command) || load8(p+size) || load8(p+size+1)!=51 {return 25;}
    store8(p+sctl_max()+1,52);
    size=sctl_build(w,10,name,65535,name,command,name,0xffffffff);
    if size!=sctl_max() || sctl_parse(w,size,name,65535,name)!=10
        || !sw_eq(load64(w),32768,command) || !sw_eq(load64(w+8),255,name)
        || load64(w+16)!=65535 || load64(w+24)!=65535
        || load8(p+size) || load8(p+size+1)!=52 {return 36;}
    return 0;
}
fn sctl_test_requests(w) {
    let p=w+32;let kind=9;
    while kind<=13 {
        let n=sctl_request(w,kind,"h",22,"u","");
        if n!=26 || sctl_parse(w,n,"h",22,"u")!=kind
            || load64(w) || load64(w+8) || load64(w+16) || load64(w+24)
            || sctl_request(w,kind,"h",22,"u","hidden") {return 37;}
        kind=kind+2;
    }
    if sctl_build(w,10,"h",22,"u","","x",0) || sctl_build(w,10,"h",22,"u","","x",65536)
        || sctl_build(w,10,"h",22,"u","","",65537)
        || sctl_build(w,9,"h",22,"u","","x",65537) {return 38;}
    let n=sctl_build(w,10,"h",22,"u","","x",65537);
    if n!=39 || sctl_parse(w,n,"h",22,"u")!=10 || load64(w)
        || !sw_eq(load64(w+8),1,"x") || load64(w+16)!=1 || load64(w+24)!=1 {return 39;}
    let i=0;
    while i<n {
        if sctl_parse(w,i,"h",22,"u") {return 40;}
        i=i+1;
    }
    cr_store32be(p+22,0);
    if sctl_parse(w,n,"h",22,"u") {return 41;}
    cr_store32be(p+22,1);cr_store32be(p+26,65536);
    if sctl_parse(w,n,"h",22,"u") {return 42;}
    cr_store32be(p+26,1);store8(p+34,0);
    if sctl_parse(w,n,"h",22,"u") {return 43;}
    if sctl_rule(w,3,0,0,0)!=24 || sctl_frame(p,24)!=14 || sctl_rule(w,3,0,"h",0)
        || sctl_rule(w,1,1,"",22) || sctl_rule(w,2,2,"bad\nhost",22)
        || sctl_rule(w,2,65536,"x",22) || sctl_rule(w,1,0,"x",0)
        || sctl_rule(w,1,0,"x",65535)!=25 {return 44;}
    if !sctl_input_ok(12,1,2) || sctl_input_ok(12,0,0) || sctl_input_ok(4,1,2)
        || sctl_input_ok(5,1,1) || sctl_input_ok(8,1,0) {return 45;}
    return 0;
}
fn sctl_test_idle(w) {
    if sctl_start_idle(1,-1)!=30001 || sctl_start_idle(2,0) || sctl_start_idle(5,17)!=22
        || sctl_start_idle(0x7fffffffffffffff,1)!= -1 || sctl_start_idle(22,-2)!= -1 {return 46;}
    store64(w+528,100);store64(w+536,0);
    if sctl_idle(w,500,1,27)!=27 || load64(w+536) || sctl_idle(w,509,0,-1)!=100
        || load64(w+536)!=609 || sctl_idle(w,575,0,20)!=20 || sctl_idle(w,575,0,45)!=34
        || sctl_idle(w,609,0,-1)!= -3 {return 47;}
    store64(w+528,-1);store64(w+536,0);
    if sctl_idle(w,700,1,-1)!= -1 || sctl_idle(w,701,0,50)!= -3
        || sctl_pair(2,3) || sctl_pair(3,3) || sctl_pair(3,2147483648) || !sctl_pair(3,4) {return 48;}
    return 0;
}
fn sctl_test_stream(v) {
    let buf=v+40+32776;let dest=v+40;
    cr_fill(dest,42,16);
    sctl_header(buf,7,5);cr_copy(buf+8,"a\0bcd",5);
    store64(v+8,0);store64(v+16,5);
    if sctl_stream_take(v,dest,2,v+24)!=2 || load64(v+24)!=1 || load64(v+8)!=2
        || load64(v+16)!=3 || !crypto_equal(dest,"a\0",2) || load8(dest+2)!=42 {return 49;}
    if sctl_stream_take(v,dest+2,32768,v+24)!=3 || load64(v+16)
        || !crypto_equal(dest,"a\0bcd",5) || load8(dest+5)!=42 {return 50;}
    return 0;
}
fn sctl_test_state(s) {
    if ssh_control_master(0,0,0) || ssh_control_check(0,"host",22,"u")
        || ssh_control_stop(0,"host",22,"u") || ssh_control_exec(0,"host",22,"u","cmd")!= -1 {return 26;}
    store64(s,7);store64(s+96,22);cr_copy(s+640,"host",5);
    if !su_record_user(s,"alice",5) || sctl_ready(s,"alice") {return 27;}
    store64(s+32,3);
    if !sctl_ready(s,"alice") || sctl_ready(s,"Alice") || sctl_ready(s,"alice2") {return 28;}
    store64(s+8,1);
    if sctl_ready(s,"alice") {return 29;}
    store64(s+8,0);store64(s+24,1);
    if sctl_ready(s,"alice") {return 30;}
    if sctl_interest(0,0,0,0,0)!=1 || sctl_interest(1,0,0,0,64)!=4
        || sctl_interest(0,0,10,0,0)!=0 || sctl_interest(0,0,10,1,1)!=12
        || sctl_interest(0,1,10,3,0)!=0 {return 31;}
    let q=s+256;
    sctl_header(q+16,8,4);cr_store32be(q+24,0xffffffff);
    if sctl_deliver(q,12)!=0xffffffff || sctl_deliver(q,11)!= -1 {return 33;}
    sctl_header(q+16,4,8);
    if sctl_deliver(q,16)!= -1 {return 34;}
    sctl_header(q+16,7,32768);
    if sctl_deliver(q,32776)!= -2 || load64(q+16)!=1 || load64(q+8)!=32768 {return 35;}
    return 0;
}
fn main() {
    let w=cr_alloc(st_size());if !w {return 32;}
    let r=sctl_test_endpoint(w);
    if !r {r=sctl_test_frames(w);}
    if !r {r=sctl_test_requests(w);}
    if !r {r=sctl_test_idle(w);}
    if !r {r=sctl_test_stream(w);}
    crypto_wipe(w,st_size());
    if !r {r=sctl_test_state(w);}
    cr_free(w,st_size());return r;
}
