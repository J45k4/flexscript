// Exercise multiple channels, early close, explicit and automatic rekeys
// against the same disposable OpenSSH connection.
import "ssh";
import "../../libs/ssh/examples/io.flex";

// All paths come from the disposable directory in interop.py. Only
// remove files created by this test in its newly acquired directory.
fn metadata(f,paths,p) {
    let source=load64(paths);let link=load64(paths+8);
    let dir=load64(paths+16);let first=load64(paths+24);let last=load64(paths+32);
    let a=p+4096;
    if !ssh_sftp_lstat(f,link,a) || (load64(a+32)&0xf000)!=0xa000
        || !ssh_sftp_stat(f,link,a) || (load64(a+32)&0xf000)!=0x8000
        || load64(a+8)!=17 {return 0;}
    if ssh_sftp_readlink(f,link,p,4096)!=6 || !sw_eq(p,6,"sample")
        || ssh_sftp_realpath(f,link,p,4096)!=sw_len(source)
        || !sw_eq(p,sw_len(source),source) {return 0;}
    if !ssh_sftp_mkdir(f,dir,448) || !ssh_sftp_put(f,source,first)
        || !ssh_sftp_chmod(f,first,256) || !ssh_sftp_rename(f,first,last)
        || !ssh_sftp_opendir(f,dir) {return 0;}
    let seen=0;let n=ssh_sftp_readdir(f,p,4096,a);
    while n>0 {
        if sw_eq(p,n,"renamed") {
            if seen || (load64(a+32)&511)!=256 || load64(a+8)!=17 {return 0;}
            seen=1;
        }
        n=ssh_sftp_readdir(f,p,4096,a);
    }
    return seen && !n && ssh_sftp_closedir(f) && ssh_sftp_remove(f,last)
        && !ssh_sftp_stat(f,last,a) && ssh_sftp_status(f)==2 && ssh_sftp_rmdir(f,dir);
}
fn reuse(s,user,path,paths) {
    if !ssh_auth_key(s,user,path,0,0) || ssh_epoch(s)!=1 || !ssh_rekey(s) || ssh_epoch(s)!=2 {return 2;}
    let p=cr_alloc(400032);if !p {return 3;}
    if !ssh_set_rekey_limit(s,65536) {return 4;}
    let code=ssh_exec_capture(s,"head -c 400000 /dev/zero",p+32,400000,0,0,p);
    if code || load64(p)!=400000 || load64(p+8)!=0 || ssh_epoch(s)<3 {return 5;}
    let i=0;
    while i<400000 {if load8(p+32+i) {return 6;}i=i+1;}
    if ssh_exec_capture(s,"printf long",p+32,3,0,0,p)!= -1 || load64(p)!=3 {return 7;}
    if ssh_exec_capture(s,"printf ok",p+32,2,0,0,p)!=0 || load64(p)!=2 || !crypto_equal(p+32,"ok",2) {return 8;}
    let f=ssh_sftp_open(s);if !f {return 9;}
    let ok=metadata(f,paths,p+32);
    if !ssh_sftp_close(f) || !ok {return 10;}
    if ssh_exec_capture(s,"exit 19",0,0,0,0,p)!=19 {return 11;}
    return cr_free(p,400032);
}
fn main(argc,argv) {
    if argc!=11 {return 1;}
    let port=demo_port(load64(argv+8));
    let pin=cr_alloc(32);
    if !pin || !ssh_public_key(load64(argv+80),pin) {return 1;}
    let pinned=ssh_connect_pinned("127.0.0.1",port,pin,15000);
    cr_free(pin,32);
    if !pinned || !ssh_auth_key(pinned,load64(argv+24),load64(argv+32),0,0) {return 12;}
    ssh_close(pinned);
    let s=ssh_connect_known("127.0.0.1",port,load64(argv+16),15000);
    if !s {return 1;}
    let result=reuse(s,load64(argv+24),load64(argv+32),argv+40);
    if result {demo_error(s,"SSH session reuse");}
    ssh_close(s);return result;
}
