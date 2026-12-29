// Local credentials. New OpenSSH entries are opaque, non-exportable-key
// handles. Other applications store their registration authenticatorData.
import "console.flex";
import "enroll.flex";

fn fcl_identity_mode(rp,mode) {
    let n=fido_rp_len(rp);
    if !n || mode<1 || mode>3 {return 0;}
    if ssk_namespace(rp,n) {return 1;}
    if mode==1 {return 0;}
    return fa_scope(1,rp,n) || fa_scope(2,rp,n) || fa_scope(3,rp,n) || fa_scope(4,rp,n);
}
fn fcl_store_identity(c,uv,path,line) {
    let rp=fido_cred_rp(c);
    if !ssk_namespace(rp,fido_rp_len(rp)) {
        if fido_store(path,c) {return 0;}
        return -1;
    }
    let key=ssh_sk_new(rp,fido_cred_alg(c),fido_cred_pub(c),fido_cred_id(c),fido_cred_id_len(c),uv);
    if !key {return -1;}
    let n=ssh_sk_line(key,line,540);
    if n<1 || !ssh_sk_save(key,path) {n= -1;}
    ssh_sk_free(key);
    return n;
}
// A random, opaque account handle keeps visible labels out of the signed
// identity. This CLI creates non-discoverable credentials. The library
// interface accepts a caller-assigned handle and resident-key preference.
fn fcl_create(dev,alg,mode,rp,label,path) {
    if !dev || !alg || !fcl_identity_mode(rp,mode) || !fcl_label(rp,255)
        || !fcl_label(label,64) || fc_strlen(path,4095)<1 {return 0;}
    // Catch an existing path before touching the key. Publication still
    // uses linkat without replacement, so this check is only for usability.
    let w=cr_alloc(640);if !w {return 0;}
    if syscall(6,path,w,0,0,0,0)!= -2 || !crypto_random(w+64,32) {return cr_free(w,640);}
    let n=fcl_pin(mode,w);let pin=0;if n>0 {pin=w;}
    let ok=0;
    if n>=0 && fcl_text(2,"Confirm creation and then confirm a second assertion on the key.\n") {
        let c=fido_enroll(dev,rp,w+64,32,label,alg,0,mode!=1,pin,n);
        crypto_wipe(w,64);
        if c {
            let bytes=fcl_store_identity(c,mode!=1,path,w+96);
            ok=bytes>=0 && fcl_write(1,w+96,bytes);
            fido_cred_free(c);
        }
    }
    cr_free(w,640);
    return ok;
}
