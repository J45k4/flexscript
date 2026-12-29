// Build and parse a real COSE registration for a disposable signing key.
// Exercise the same approval verification code used with USB credentials.
import "../approval.flex";

fn fat_record(w,alg,rp,seed) {
    let point=w+32;let auth=w+96;
    if alg== -7 {
        if !crypto_p256_public(seed,point) {return 0;}
    }else if !crypto_ed25519_public(seed,point) {return 0;}
    cr_fill(auth,0,320);
    if !crypto_sha256(rp,fido_rp_len(rp),auth) {return 0;}
    store8(auth+32,69);store8(auth+54,4);cr_copy(auth+55,"id01",4);
    fc_writer(w,auth+59,256);
    fc_map(w,4+(alg== -7));
    fc_int(w,1);fc_int(w,1+(alg== -7));
    fc_int(w,3);fc_int(w,alg);
    fc_int(w,-1);fc_int(w,1+5*(alg== -8));
    fc_int(w,-2);fc_bytes(w,point,32);
    if alg== -7 {fc_int(w,-3);fc_bytes(w,point+32,32);}
    let n=59+fc_size(w);
    let i=0;
    while i<n {if fido_cred_parse(rp,auth,i,1) {return 0;}i=i+1;}
    if fido_cred_parse(rp,auth,n+1,1) || fido_cred_parse("missing",auth,n,1) {return 0;}
    store8(auth+32,65);
    if fido_cred_parse(rp,auth,n,1) {return 0;}
    store8(auth+32,69);store8(auth+54,0);
    if fido_cred_parse(rp,auth,n,1) {return 0;}
    store8(auth+54,4);
    let c=fido_cred_parse(rp,auth,n,1);
    cr_fill(auth,0,n);
    if !c || !crypto_equal(fido_cred_id(c),"id01",4) || fido_cred_id_len(c)!=4
        || !crypto_equal(point,fido_cred_pub(c),fido_pub_size(alg)) {return 0;}
    return c;
}
fn fat_sign(w,c,seed,hash,flags,count,out) {
    cr_copy(w,fido_cred_data(c),32);
    store8(w+32,flags);cr_store32be(w+33,count);cr_copy(w+37,hash,32);
    cr_copy(out+64,w+32,5);cr_fill(out+69,0,3);
    if fido_cred_alg(c)== -8 {return crypto_ed25519_sign(seed,w,69,out);}
    return crypto_sha256(w,69,w+69) && crypto_p256_sign(seed,w+69,out);
}
fn fat_attempt(w,c,kind,seed,digest,fault) {
    let subject="alice";
    let req=fido_request(c,kind,subject,digest,1000,12000);
    if !req || !fido_challenge(req) {return 0;}
    let raw=w+128;let now=1100;let previous=0;let n=72;
    let flags=5;let count=1;
    if fault==1 {flags=1;}
    if fault==2 {flags=4;}
    if fault==3 {flags=13;}
    if fault==4 {previous=1;}
    if fault==5 {now=13000;}
    if fault==6 {now=999;}
    if fault==7 {n=71;}
    if fault==8 {n=73;}
    if fault==9 {subject="bob";}
    if fault==10 {kind=kind^1;}
    if fault==11 {count=0;}
    if fault==12 {count=0xffffffff;}
    if !fat_sign(w,c,seed,req+56,flags,count,raw) {return 0;}
    if fault==13 {store8(raw+71,1);}
    if fault==14 {store8(raw,load8(raw)^1);}
    if fault==15 {store8(req+24,load8(req+24)^1);}
    if fault==16 {digest=w;}
    let result=fido_finish(req,c,kind,subject,digest,now,previous,raw,n);
    let expected= -1;
    if !fault || fault==11 || fault==12 {expected=count;}
    if result!=expected || fido_challenge(req)
        || fido_finish(req,c,kind,"alice",digest,1100,0,raw,72)!= -1 {return 0;}
    fido_request_free(req);
    return 1;
}
fn fat_test(w,alg,rp,kind) {
    let seed=w+448;cr_fill(seed,0x33,32);
    let digest=0;
    if fa_digest_kind(kind) {digest=w+480;cr_fill(digest,0x66,32);}
    let c=fat_record(w,alg,rp,seed);
    if !c || fido_request(c,kind,"",digest,0,1) || fido_request(c,kind,"x",digest,0,300001)
        || fido_request(c,kind,"x",digest,0,0) || fido_request(c,kind,"x",digest,-1,1)
        || fido_request(c,kind,"x",digest,253402300799999,1)
        || fido_request(c,kind^2,"x",digest,10,1) {return 2;}
    let i=0;
    while i<=16 {
        if !fat_attempt(w,c,kind,seed,digest,i) {return 10+i;}
        i=i+1;
    }
    return fido_cred_free(c);
}
fn fat_info(w,configured,scoped,blocked,change) {
    let p=w+24;fc_writer(w,p,488);
    fc_map(w,3);fc_int(w,4);fc_map(w,3);
    fc_text(w,"clientPin");fc_bool(w,configured);
    fc_text(w,"pinUvAuthToken");
    if scoped==2 {fc_int(w,1);}else {fc_bool(w,scoped);}
    fc_text(w,"noMcGaPermissionsWithClientPin");fc_bool(w,blocked);
    fc_int(w,6);fc_array(w,3);fc_int(w,2);fc_int(w,1);fc_int(w,3);
    fc_int(w,12);fc_bool(w,change);
    if !fc_canonical(p,fc_size(w)) {return -1;}
    return fido_info_protocols(p,p+fc_size(w));
}
fn main() {
    let w=cr_alloc(512);if !w {return 1;}
    if fat_info(w,1,1,0,0)!=7 || fat_info(w,1,0,0,0)!=3 || fat_info(w,1,1,1,0)!=0
        || fat_info(w,1,1,0,1)!=0 || fat_info(w,0,1,0,0)!=0 || fat_info(w,1,2,0,0)!=0 {return 3;}
    if !fa_live(0,300000,299999) || fa_live(1,300002,1) || fa_live(2,3,1) || fa_live(0,1,1)
        || fa_deadline(253402300799998,1)!=253402300799999 || fa_deadline(0x7fffffffffffffff,10) {return 4;}
    let code=fat_test(w,-7,"flex:login:demo",fido_login_kind());if code {return code;}
    code=fat_test(w,-8,"flex:release:prod",fido_release_kind());if code {return code+30;}
    code=fat_test(w,-8,"flexos:login",fido_os_login_kind());if code {return code+60;}
    code=fat_test(w,-7,"flexos:grant",fido_os_grant_kind());if code {return code+90;}
    return cr_free(w,512);
}
