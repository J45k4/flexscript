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
    store8(command+32768,0);store8(p+sctl_max()+1,51);
    size=sctl_request(w,1,name,65535,name,command);
    if size!=sctl_max() || sctl_parse(w,size,name,65535,name)!=1
        || !sw_eq(load64(w),32768,command) || load8(p+size) || load8(p+size+1)!=51 {return 25;}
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
    crypto_wipe(w,st_size());
    if !r {r=sctl_test_state(w);}
    cr_free(w,st_size());return r;
}
