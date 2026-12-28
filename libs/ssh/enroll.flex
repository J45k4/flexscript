// Explicit, interactive first use. The transport must already have checked
// the server's KEX signature. No username or credential is needed here.
import "transport.flex";
import "enroll-file.flex";
import "prompt.flex";

fn sen_client(s) {
    return st_live(s) && !st_server(s) && load64(s+40)>0
        && load64(s+32)>=1 && load64(s+32)<=3;
}
// Check the retained proof of possession again before displaying or
// persisting a key. The first signed exchange hash is the session ID.
fn sen_signed(s) {
    return sen_client(s) && crypto_ed25519_verify(st_pub(s),st_sid(s),32,st_host_signature(s));
}

// Exactly K_S, without the outer SSH string length. The fingerprint and
// known_hosts Base64 field must both cover the same 51 bytes.
fn sen_blob(s,p) {
    let alg="ssh-ed25519";
    let first=load64(alg);let last=load64(alg+3);
    cr_store32be(p,11);
    store64(p+4,first);store64(p+7,last);
    cr_store32be(p+15,32);cr_copy(p+19,st_pub(s),32);
    return p;
}
fn sen_render(digits,out) {
    store64(out,load64("SHA256:"));
    cr_copy(out+7,digits,43);store8(out+50,0); // discard the final '='
    return 50;
}
fn sen_fingerprint(p,out) {
    let digest=p+64;let digits=p+96;
    if !crypto_sha256(p,51,digest) || crypto_base64(digest,32,digits,44)!=44 {return -1;}
    return sen_render(digits,out);
}
// 50 ASCII bytes and NUL, or -1 without publishing a partial fingerprint.
// Inspecting a fingerprint alone never marks a server trusted.
fn ssh_host_fingerprint(s,out,capacity) {
    if capacity<51 || !cr_span(out,capacity) || !sen_signed(s)
        || cr_overlap(s,st_size(),out,51) {return -1;}
    let p=cr_alloc(140);if !p {return -1;}
    let n=sen_fingerprint(sen_blob(s,p),out);
    cr_free(p,140);
    return n;
}
fn sen_record(w,s) {
    let name=w+640;let m=shost_name(s+640,load64(s+96),name);
    let p=sen_blob(s,w+5120);
    if !m || sen_fingerprint(p,w+576)!=50 || crypto_base64(p,51,name+m+13,68)!=68 {return 0;}
    store64(w+40,m);
    cr_copy(name+m," ssh-ed25519 ",13);
    store8(name+m+81,10);
    return 1;
}

// A single complete, literal answer. No trimming, prefix acceptance,
// case folding, editing escapes or submission of unterminated input.
fn sen_yes(p,n) {
    return n==4 && load8(p)==121 && load8(p+1)==101 && load8(p+2)==115
        && (load8(p+3)==13 || load8(p+3)==10);
}
fn sen_question(w,g) {
    let warning="Check the fingerprint with the server administrator before accepting.";
    let question="Trust and save this host key? Type 'yes' to accept (yes/no) ";
    if !smp_display(g,"Unknown SSH host ",w+640,load64(w+40),0)
        || !smp_display(g,"ED25519 key fingerprint is ",w+576,50,0)
        || !smp_display(g,"",warning,sw_len(warning),0)
        || !smp_display(g,"",question,sw_len(question),1) {return 0;}
    let reply=w+632;let n=0;let done=0;
    while n<4 && !done {
        if !smp_io(g,0,reply+n,1) {return 0;}
        let c=load8(reply+n);n=n+1;
        done=c<32 || c==127;
    }
    return smp_io(g,1,"\r\n",2) && sen_yes(reply,n);
}
fn sen_confirm(w) {
    let g=smp_open(-1,-1,load64(w+16));if !g {return 0;}
    let yes=sen_question(w,g);
    return smp_close(g) && yes;
}
fn sen_may_ask(status,ask) {return status==0 && ask==1;}
fn sen_verify(w,s,path,ask,timeout_ms) {
    let uid=syscall(107,0,0,0,0,0,0);
    let end=sn_deadline(sn_clock(w),timeout_ms);
    if uid<0 || end<=0 || !sen_record(w,s) {return -3;}
    store64(w+16,end);store64(w+24,uid);
    let status=sen_lookup(w,s,path,0);
    if !sen_may_ask(status,ask) {return status;}
    if !sen_confirm(w) {return -4;}
    return sen_lookup(w,s,path,1);
}
fn ssh_verify_host_interactive(s,path,ask,timeout_ms) {
    if !st_untrusted(s) {return 0;}
    if (ask!=0 && ask!=1) || timeout_ms<1 || timeout_ms>2147483647 || !sen_signed(s) {
        return st_fail(s,"Invalid SSH host verification request");
    }
    let w=cr_alloc(sen_size());
    if !w {return st_fail(s,"SSH host verification allocation failed");}
    let status=sen_verify(w,s,path,ask,timeout_ms);
    cr_free(w,sen_size());
    if st_mark_trusted(s,status) {return 1;}
    if status==0 {return st_fail(s,"Unknown SSH host key");}
    if status== -1 {return st_fail(s,"SSH host key changed or conflicts with host policy");}
    if status== -2 {return st_fail(s,"SSH host key revoked");}
    if status== -4 {return st_fail(s,"SSH host key confirmation declined, unavailable or timed out");}
    return st_fail(s,"Unsafe, invalid or inaccessible SSH known_hosts file");
}
