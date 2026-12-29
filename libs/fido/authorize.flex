// Linux command adapter for passwordless login and exact-artifact
// approvals. Trust the account-to-record mapping and environment supplied
// by the invoking service. It must deploy only bytes matching the output.
import "console.flex";

fn fido_authorize(dev,mode,rp,path,subject,file) {
    if dev<=0 || (mode!=2 && mode!=3) || !fcl_label(rp,255) || !fcl_label(subject,255) {return 0;}
    let kind=fido_login_kind();if file {kind=fido_release_kind();}
    if !fa_scope(kind,rp,fido_rp_len(rp)) {return 0;}
    let c=fido_load(path,rp,1);if !c {return 0;}
    let w=cr_alloc(96);let digest=0;
    if file {digest=w;}
    let ok=w && (!file || fcl_hash(file,256,digest))
        && fido_local_approve(dev,c,kind,subject,digest,mode,fido_cred_counter(c))>=0;
    if ok {
        if file {ok=crypto_hex(digest,32,w+32,64)==64 && fcl_write(1,w+32,64);}
        else {ok=fcl_text(1,subject);}
        ok=ok && fcl_text(1,"\n");
    }
    cr_free(w,96);fido_cred_free(c);return ok;
}
