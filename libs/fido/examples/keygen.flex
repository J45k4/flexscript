// Native Linux security-key discovery and enrollment.
import "../identity.flex";

fn fk_list() {
    let p=cr_alloc(14);if !p {return 1;}
    let i=fido_find(0);
    while i>=0 {
        if !fcl_text(1,fh_path(p,i)) || !fcl_text(1,"\n") {cr_free(p,14);return 1;}
        i=fido_find(i+1);
    }
    return cr_free(p,14);
}
fn fk_info(dev) {
    let p=cr_alloc(7608);if !p {return 0;}
    let n=fido_get_info(dev,p,7608);
    if n<=0 {return cr_free(p,7608);}
    let protocols=fido_info_protocols(p,p+n);
    let options=fc_get(p,p+n,4);
    let ok=fcl_text(1,"USB FIDO2\n");
    if protocols&1 {ok=ok && fcl_text(1,"PIN protocol 1\n");}
    if protocols&2 {ok=ok && fcl_text(1,"PIN protocol 2\n");}
    if protocols&4 {ok=ok && fcl_text(1,"Scoped PIN tokens\n");}
    if fc_true(fc_named(options,p+n,"uv"),p+n) {ok=ok && fcl_text(1,"Built-in verification\n");}
    if fc_true(fc_named(options,p+n,"rk"),p+n) {ok=ok && fcl_text(1,"Discoverable credentials\n");}
    cr_free(p,7608);return ok;
}
// Recover the public line from a saved OpenSSH handle without requiring
// another enrollment or access to the authenticator.
fn fk_public(path) {
    let key=ssh_sk_load(path,0,0);if !key {return 0;}
    let line=cr_alloc(540);let n=ssh_sk_line(key,line,540);
    ssh_sk_free(key);
    let ok=n>0 && fcl_write(1,line,n);
    cr_free(line,540);return ok;
}
fn main(argc,argv) {
    if argc==2 && fcl_same(load64(argv+8),"list") {return fk_list();}
    if argc==3 && fcl_same(load64(argv+8),"public") {
        if fk_public(load64(argv+16)) {return 0;}
        return fcl_fail("Could not read the public key from a plain OpenSSH security-key identity.");
    }
    let info=argc==3 && fcl_same(load64(argv+8),"info");
    let create=argc==8 && fcl_same(load64(argv+8),"create");
    if !info && !create {
        return fcl_fail("Usage: flexkey list | info DEVICE | public IDENTITY | create DEVICE es256|ed25519 touch|uv|pin RP LABEL OUTPUT");
    }
    let dev=fido_open(load64(argv+16),60000);
    if !dev {return fcl_fail("Could not open a USB FIDO2 authenticator.");}
    let ok=0;
    if info {ok=fk_info(dev);}
    else {
        ok=fcl_create(dev,fcl_algorithm(load64(argv+24)),fcl_mode(load64(argv+32)),
            load64(argv+40),load64(argv+48),load64(argv+56));
    }
    fido_close(dev);
    if !ok {return fcl_fail("Security-key operation failed. Check options, device and output path.");}
    return 0;
}
