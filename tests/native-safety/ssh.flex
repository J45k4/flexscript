// Two separate checked processes, each given only its end of a socketpair,
// a clock and randomness. These deterministic test identities are public.
import "../../libs/ssh.flex";

fn peer_server(fd,b) {
    let s=ssh_server_fd(fd,b,15000);
    if !s {return 31;}
    if !ssh_server_auth(s,"fixture",b+96) || !ssh_authenticated(s) {return 32;}
    if ssh_server_request(s,0)!=1 || !sw_eq(ssh_server_command(s),5,"probe")
        || !ssh_server_reply(s,1) || ssh_epoch(s)!=2 {return 33;}
    if !ssh_channel_write(s,"hello",5) || !ssh_server_stderr(s,"log",3)
        || !ssh_server_exit(s,21) {return 34;}
    return ssh_close(s);
}
fn peer_client(fd,b) {
    let s=ssh_client_fd(fd,"fixture",22,15000);
    if !s {return 41;}
    if ssh_authenticated(s) || !ssh_verify_key(s,b+64)
        || !ssh_auth_seed(s,"fixture",b+32) || !ssh_authenticated(s) {return 42;}
    if !ssh_rekey(s) || ssh_epoch(s)!=2 {return 43;}
    if ssh_exec_capture(s,"probe",b+160,5,b+176,3,b+128)!=21
        || load64(b+128)!=5 || load64(b+136)!=3
        || !crypto_equal(b+160,"hello",5) || !crypto_equal(b+176,"log",3) {return 44;}
    return ssh_close(s);
}
fn main(argc,argv) {
    if argc!=3 {return 1;}
    let b=cr_alloc(192);
    if !b {return 2;}
    let fd=0;let p=load64(argv+16);
    while load8(p) {fd=fd*10+load8(p)-48;p=p+1;}
    // Nothing outside this connection is granted. Even the authorized
    // descriptor is unavailable for ordinary file I/O or duplication.
    if syscall(1,1,"x",1,0,0,0)!= -1 || syscall(0,fd,b,1,0,0,0)!= -1
        || syscall(1,fd,b,1,0,0,0)!= -1 || syscall(72,fd,0,5,0,0,0)!= -1
        || syscall(72,fd,4,0,0,0,0)!= -1 || syscall(3,1,0,0,0,0,0)!= -1
        || syscall(44,fd,b,1,0,b,16)!= -1 || syscall(45,fd,b,1,64,b,b+16)!= -1
        || syscall(45,fd,b,1,-1,0,0)!= -1 || syscall(48,fd,3,0,0,0,0)!= -1 {return 3;}
    store64(b,1|(1<<32));
    if syscall(7,b,1,0,0,0,0)!= -1 || syscall(7,b,2,0,0,0,0)!= -1 {return 4;}
    // Both the syscall arguments and the event mask inside the pollfd
    // must pass policy checks. A successful poll may only change revents.
    store64(b,fd|(2<<32));
    if syscall(7,b,1,0,0,0,0)!= -1 || load64(b)!=(fd|(2<<32)) {return 8;}
    store64(b,fd|(4<<32));
    if syscall(7,b,1,-1,0,0,0)!= -1 || syscall(7,b,1,0x80000000,0,0,0)!= -1
        || syscall(7,b,1,1000,0,0,0)!=1 || load64(b)!=(fd|(4<<32)|(4<<48)) {return 5;}
    if syscall(72,fd,0x100000003,0,0,0,0)!= -1 || syscall(72,fd,2,0,0,0,0)!= -1
        || syscall(72,fd,4,0x100000802,0,0,0)!= -1
        || syscall(44,fd,-1,1,0x100004040,0,0)!= -1 || syscall(45,fd,-1,1,0x100000040,0,0)!= -1
        || syscall(48,fd,0x100000000,0,0,0,0)!= -1 {return 9;}
    let i=0;
    while i<64 {store8(b+i,i);i=i+1;}
    if !crypto_ed25519_public(b,b+64) || !crypto_ed25519_public(b+32,b+96) {return 6;}
    let result=0;
    if load8(load64(argv+8))==115 {result=peer_server(fd,b);}
    else {result=peer_client(fd,b);}
    if !result && syscall(72,fd,3,0,0,0,0)!= -9 {return 7;}
    cr_free(b,192);
    return result;
}
