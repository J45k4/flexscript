// Optional Linux file adapter for local tools. Share the SSH identity
// reader and exclusive private-file publisher. The protocol and WebAuthn
// verifier are independent of this adapter.
import "../ssh/sk-key.flex";

fn fido_write_new(path,data,n) {
    let len=fc_strlen(path,4095);
    if len<1 || load8(path+len-1)==47 || n<1 || n>8192 || !cr_span(data,n) {return 0;}
    let w=cr_alloc(4096);if !w {return 0;}
    let ok=ssk_publish(w,path,len,data,n);
    cr_free(w,4096);return ok;
}
fn fido_store(path,c) {
    return c>0 && fido_write_new(path,fido_cred_data(c),fido_cred_size(c));
}
// Provide the expected RP from trusted configuration. The file is the
// exact registration authenticatorData, containing no PIN or private key.
fn fido_load(path,rp,uv) {
    if fc_strlen(path,4095)<1 || !fido_rp_len(rp) {return 0;}
    let w=cr_alloc(288+65537);if !w {return 0;}
    let fd=syscall(2,path,0xa0900,0,0,0,0);
    let c=0;
    if fd>=0 {
        let n=skey_read(fd,w,w+288);
        if !syscall(3,fd,0,0,0,0,0) && n>0 {c=fido_cred_parse(rp,w+288,n,uv);}
    }
    cr_free(w,288+65537);return c;
}
