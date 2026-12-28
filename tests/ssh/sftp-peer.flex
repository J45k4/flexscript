// Native API fixture. All credentials, host trust and paths come from
// sftp_openssh.py's private loopback server and temporary directory.
import "ssh";

fn sftp_test_number(p) {
    let n=0;
    while load8(p) {
        let c=load8(p);if c<48 || c>57 || n>6553 {return -1;}
        n=n*10+c-48;p=p+1;
    }
    return n;
}
fn sftp_test_channels(s,f,path) {
    let first=ssh_channel_current(s);
    if !first || !ssh_channel_select(s,0) {return 0;}
    let other=ssh_sftp_open(s);if !other {return 0;}
    let second=ssh_channel_current(s);let a=cr_alloc(56);
    let ok=a && second && second!=first && !ssh_sftp_lstat(f,path,a)
        && ssh_sftp_status(f)== -1 && ssh_sftp_lstat(other,path,a)
        && ssh_channel_select(s,first);
    if !ssh_sftp_close(other) || ssh_channel_current(s)!=first || ssh_channel_select(s,second) {ok=0;}
    cr_free(a,56);return ok;
}
fn main(argc,argv) {
    if argc!=11 {return 10;}
    let port=sftp_test_number(load64(argv+8));
    let known=load64(argv+16);
    let s=ssh_connect_known("127.0.0.1",port,known,15000);
    if !s {return 11;}
    if !ssh_auth_key(s,load64(argv+24),load64(argv+32),0,0) || !ssh_set_rekey_limit(s,262144) {
        ssh_close(s);return 12;
    }
    let f=ssh_sftp_open(s);if !f {ssh_close(s);return 13;}
    let local=load64(argv+48);let remote=load64(argv+56);
    let recursive=sftp_test_number(load64(argv+64));let resume=sftp_test_number(load64(argv+72));
    let depth=sftp_test_number(load64(argv+80));let op=load8(load64(argv+40));
    let ok=0;
    if op==117 {ok=ssh_sftp_upload(f,local,remote,recursive,resume,depth);}
    if op==100 {ok=ssh_sftp_download(f,remote,local,recursive,resume,depth);}
    if op==99 {ok=sftp_test_channels(s,f,known);}
    let status=ssh_sftp_status(f);
    let a=cr_alloc(56);
    let usable=a && ssh_sftp_lstat(f,known,a);
    let closed=ssh_sftp_close(f);
    cr_free(a,56);ssh_close(s);
    if !closed || !usable {return 14;}
    if op==99 {if ok {return 0;}return 15;}
    if ok && !status {return 0;}
    if !ok && (status== -1 || status>0) {return 1;}
    return 16;
}
