// Linux console adapter shared by the enrollment, approval and signing
// commands. A PIN comes only from the controlling terminal.
import "approval.flex";
import "store.flex";
import "../ssh/prompt.flex";

fn fcl_write(fd,p,n) {
    if !cr_span(p,n) {return 0;}
    while n>0 {
        let k=syscall(1,fd,p,n,0,0,0);
        if k>0 && k<=n {p=p+k;n=n-k;}
        else if k!= -4 {return 0;}
    }
    return 1;
}
fn fcl_text(fd,s) {return fcl_write(fd,s,fc_strlen(s,4095));}
fn fcl_same(s,t) {return sw_eq(s,fc_strlen(s,4095),t);}
fn fcl_fail(msg) {fcl_text(2,msg);fcl_text(2,"\n");return 1;}
// Keep user-visible security decisions to nonempty printable ASCII tokens.
fn fcl_label(s,limit) {
    let n=fc_strlen(s,limit);if n<1 {return 0;}
    let i=0;
    while i<n {
        let b=load8(s+i);
        if b<33 || b>126 {return 0;}
        i=i+1;
    }
    return 1;
}
fn fcl_mode(s) {
    if fcl_same(s,"touch") {return 1;}
    if fcl_same(s,"uv") {return 2;}
    if fcl_same(s,"pin") {return 3;}
    return 0;
}
fn fcl_algorithm(s) {
    if fcl_same(s,"es256") {return -7;}
    if fcl_same(s,"ed25519") {return -8;}
    return 0;
}
fn fcl_info_mode(info,end) {
    if fc_true(fc_named(fc_get(info,end,4),end,"uv"),end) {return 2;}
    if fido_info_protocols(info,end) {return 3;}
    return 0;
}
fn fcl_auto_mode(dev) {
    let p=cr_alloc(7608);if !p {return 0;}
    let n=fido_get_info(dev,p,7608);let mode=0;
    if n>0 {mode=fcl_info_mode(p,p+n);}
    cr_free(p,7608);return mode;
}
fn fcl_pin(mode,storage) {
    if mode==1 || mode==2 {return 0;}
    if mode!=3 {return -1;}
    let n=ssh_read_secret("Security key PIN: ",storage,63,60000);
    if !fpin_valid_pin(storage,n) {return -1;}
    return n;
}
fn fcl_touch() {return fcl_text(2,"Touch or verify on your security key.\n");}
fn fcl_show(kind,rp,subject,digest) {
    let ok=fcl_text(2,"Approve ") && fcl_text(2,fa_action(kind)) && fcl_text(2," for ")
        && fcl_text(2,subject) && fcl_text(2," under ") && fcl_text(2,rp) && fcl_text(2,"\n");
    if ok && digest {
        let hex=cr_alloc(64);
        ok=hex && crypto_hex(digest,32,hex,64)==64 && fcl_text(2,"SHA-256 ")
            && fcl_write(2,hex,64) && fcl_text(2,"\n");
        cr_free(hex,64);
    }
    return ok;
}

// Hash a file from its current position with bounded working storage.
// No buffer containing a complete artifact or commit is needed.
fn fcl_hash_fd(fd,bits,out) {
    if fd<0 || (bits!=256 && bits!=512) || !cr_span(out,bits/8) {return 0;}
    let size=crypto_sha512_size()+16384;
    let ctx=cr_alloc(size);if !ctx {return 0;}
    let p=ctx+crypto_sha512_size();
    let ok=cr_sha2_init(ctx,bits/4);
    while ok {
        let n=syscall(0,fd,p,16384,0,0,0);
        if n>0 {ok=cr_sha2_update(ctx,p,n,bits/4);}
        else if !n {
            ok=cr_sha2_final(ctx,out,bits/4);
            cr_free(ctx,size);return ok;
        }else if n!= -4 {ok=0;}
    }
    return cr_free(ctx,size);
}
fn fcl_hash(path,bits,out) {
    if !path || fcl_same(path,"-") {return fcl_hash_fd(0,bits,out);}
    let fd=syscall(2,path,0xa0900,0,0,0,0);
    if fd<0 {return 0;}
    let st=cr_alloc(144);
    let ok=st && !syscall(5,fd,st,0,0,0,0) && (cr_load32le(st+24)&0xf000)==0x8000
        && fcl_hash_fd(fd,bits,out);
    cr_free(st,144);
    return !syscall(3,fd,0,0,0,0,0) && ok;
}

// One local approval. A server or long-running app should keep its own
// pending request and durable counter, and call fido_finish directly.
fn fido_local_approve(dev,c,kind,subject,digest,mode,previous) {
    if dev<=0 || (mode!=2 && mode!=3) || !fa_fields(c,kind,subject,digest)
        || !fcl_label(subject,255) || !fcl_label(fido_cred_rp(c),255)
        || !fcl_show(kind,fido_cred_rp(c),subject,digest) {return -1;}
    let w=cr_alloc(136);if !w {return -1;}
    let n=fcl_pin(mode,w);let pin=0;if n>0 {pin=w;}
    let count= -1;
    if n>=0 {
        let req=fido_request(c,kind,subject,digest,sn_now(),120000);
        if req && fcl_touch() && fido_respond(dev,c,kind,subject,digest,fido_challenge(req),48,pin,n,w+64) {
            count=fido_finish(req,c,kind,subject,digest,sn_now(),previous,w+64,72);
        }
        fido_request_free(req);
    }
    cr_free(w,136);return count;
}
