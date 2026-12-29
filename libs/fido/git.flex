// Signing half of Git's gpg.ssh.program protocol. Only sign the "git"
// namespace using an explicit ssh:git identity. The caller opens the key.
import "sshsig.flex";
import "console.flex";

fn fgit_args(argc,argv) {
    return (argc==7 || argc==8) && fcl_same(load64(argv+8),"-Y")
        && fcl_same(load64(argv+16),"sign") && fcl_same(load64(argv+24),"-n")
        && fcl_same(load64(argv+32),"git") && fcl_same(load64(argv+40),"-f");
}
fn fgit_publish(path,text,n) {
    if !path || fcl_same(path,"-") {return fcl_write(1,text,n);}
    let len=fc_strlen(path,4091);if len<1 {return 0;}
    let name=cr_alloc(len+5);if !name {return 0;}
    cr_copy(name,path,len);cr_copy(name+len,".sig",5);
    let ok=fido_write_new(name,text,n);
    cr_free(name,len+5);return ok;
}
fn fgit_device() {
    let i=fido_find(0);
    if i<0 || fido_find(i+1)>=0 {return 0;}
    return fido_open_index(i,60000);
}
fn fgit_armor(dev,key,digest,text) {
    if !fsg_key(key) || !dev {return 0;}
    let w=cr_alloc(64);if !w {return 0;}
    let mode=1;if ssh_sk_uv(key) {mode=fcl_auto_mode(dev);}
    let n=fcl_pin(mode,w);let pin=0;if n>0 {pin=w;}
    let size=0;
    if n>=0 && fcl_touch() {
        size=fido_git_sign(key,dev,pin,n,digest,text,1024);
        crypto_wipe(w,64);
        if size<1 || !fido_git_verify(ssk_blob(key),load64(key+24),digest,text,size,ssh_sk_uv(key)) {size=0;}
    }
    cr_free(w,64);return size;
}
fn fgit_sign(dev,key,path) {
    if !fsg_key(key) || !dev {return 0;}
    let w=cr_alloc(1088);if !w {return 0;}
    let n=0;
    if fcl_hash(path,512,w) {n=fgit_armor(dev,key,w,w+64);}
    let ok=n>0 && fgit_publish(path,w+64,n);
    cr_free(w,1088);return ok;
}
fn fgit_run(dev,argc,argv) {
    if !fgit_args(argc,argv) {return 0;}
    let path=0;if argc==8 {path=load64(argv+56);}
    let key=ssh_sk_load(load64(argv+48),0,0);
    let ok=key && fgit_sign(dev,key,path);
    ssh_sk_free(key);return ok;
}
