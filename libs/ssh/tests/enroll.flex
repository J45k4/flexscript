// Offline signed-session vectors and the real client for tests/ssh/enroll.py.
import "../enroll.flex";

fn sent_replies(p) {
    let i=0;
    while i<4 {
        cr_copy(p,"yes\n",4);
        let c=0;
        while c<256 {
            store8(p+i,c);
            if sen_yes(p,4)!=(c==load8("yes\n"+i) || (i==3 && c==13)) {return 1;}
            c=c+1;
        }
        i=i+1;
    }
    if sen_yes(0,0) || sen_yes(0,3) || sen_yes("yes\n!",5) {return 2;}
    let status= -4;
    while status<=2 {
        if sen_may_ask(status,1)!=(status==0) || sen_may_ask(status,0)
            || sen_may_ask(status,2) || sen_may_ask(status,-1) {return 3;}
        status=status+1;
    }
    if sen_total(0,1,0)!=83 || sen_total(1048230,263,1)!=1048576
        || sen_total(1048231,263,1) || sen_total(1048576,1,0)
        || sen_total(-1,1,1) || sen_total(0,264,0) || sen_total(1,1,2) {return 4;}
    return 0;
}
fn sent_permissions(st) {
    cr_fill(st,0,288);store64(st+16,1);
    let perms=0;
    while perms<=4095 {
        cr_store32le(st+24,0x8000|perms);cr_store32le(st+28,123);
        if sen_regular(st,123)!=((perms&(~420))==0) || sen_regular(st,456)
            || sen_writable(st,123)!=((perms&128)!=0) || sen_writable(st,456) {return 5;}
        cr_store32le(st+24,0x4000|perms);
        if sen_directory(st,123,1)!=((perms&18)==0) || sen_directory(st,456,0)
            || sen_regular(st,123) {return 6;}
        perms=perms+1;
    }
    store64(st+24,0x43ff);
    if !sen_directory(st,123,0) || sen_directory(st,123,1) {return 7;}
    store64(st+24,0x8180);store64(st+16,2);
    if sen_regular(st,0) {return 8;}
    store64(st+16,1);store64(st+48,1048577);
    if sen_regular(st,0) {return 9;}
    return 0;
}
fn sent_setup(s,seed) {
    // RFC 8032 example key, signing an artificial exchange hash for this test.
    store64(s,-1);store64(s+32,1);store64(s+40,1);store64(s+96,2222);
    cr_copy(s+640,"ExAmPle.Test",13);
    cr_fill(st_sid(s),42,32);
    return crypto_unhex("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60",64,seed,32)==32
        && crypto_ed25519_public(seed,st_pub(s))
        && crypto_ed25519_sign(seed,st_sid(s),32,st_host_signature(s));
}
fn sent_signed(s,w) {
    if !sent_setup(s,w) {return 10;}
    let out=w+1;cr_fill(w,165,104);
    if ssh_host_fingerprint(s,out,50)!= -1 || ssh_host_fingerprint(0,out,51)!= -1
        || ssh_host_fingerprint(s,0,51)!= -1 || ssh_host_fingerprint(s,s+640,51)!= -1
        || !crypto_equal(out,w+52,51) {return 11;}
    let known="SHA256:bbXpuKG6zhzdmnxq256TlqzFBzRl2f6OOg722cYNbU8";
    if ssh_host_fingerprint(s,out,51)!=50 || !crypto_equal(out,known,51)
        || load8(w)!=165 || load8(w+52)!=165 || !st_untrusted(s) {return 12;}
    let line="[example.test]:2222 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINdamAGCsQq31Uv+08lkBzoO4XLz2qYjJa8CGmj3B1Ea\n";
    if !sen_record(w,s) || load64(w+40)!=19 || !crypto_equal(w+576,known,51)
        || !crypto_equal(w+640,line,101) || !ssh_known_hosts_check(w+640,101,s+640,2222,st_pub(s)) {return 13;}
    cr_fill(s+640,65,255);store8(s+895,0);store64(s+96,65535);
    store8(w+985,165);
    if !sen_record(w,s) || load64(w+40)!=263 || load8(w+985)!=165 || load8(w+984)!=10
        || !ssh_known_hosts_check(w+640,345,s+640,65535,st_pub(s)) {return 14;}
    store8(s+640,27);
    if sen_record(w,s) {return 15;}
    store64(s+32,0);
    if ssh_verify_host_interactive(s,1,1,1) || ssh_host_fingerprint(s,out,51)!= -1 {return 16;}
    store64(s+32,1);store64(s+8,1);
    if ssh_verify_host_interactive(s,1,1,1) || ssh_host_fingerprint(s,out,51)!= -1 {return 17;}
    store64(s+8,0);store64(s+40,0);
    if ssh_host_fingerprint(s,out,51)!= -1 {return 18;}
    store64(s+40,1);store8(st_sid(s),43);
    if ssh_host_fingerprint(s,out,51)!= -1 {return 19;}
    store8(st_sid(s),42);store8(st_host_signature(s),load8(st_host_signature(s))^1);
    // Even a pending session with a valid key cannot touch the path or tty
    // after the retained signature has been corrupted.
    if ssh_host_fingerprint(s,out,51)!= -1 || ssh_verify_host_interactive(s,1,1,500)
        || st_live(s) || ssh_verify_key(s,1) || ssh_auth_key(s,1,1,0,0) {return 20;}
    return 0;
}
fn sent_native() {
    let s=cr_alloc(st_size());let w=cr_alloc(sen_size());
    if !s || !w {return 21;}
    let code=sent_replies(w);
    if !code {code=sent_permissions(w);}
    if !code {code=sent_signed(s,w);}
    cr_free(w,sen_size());cr_free(s,st_size());
    return code;
}

fn sent_number(p) {
    let n=0;if !load8(p) {return -1;}
    while load8(p) {
        let c=load8(p);if c<48 || c>57 || n>2147483647 {return -1;}
        n=n*10+c-48;p=p+1;
    }
    return n;
}
fn sent_verify(s,argv,out) {
    let path=load64(argv+24);let ask=sent_number(load64(argv+32));
    let timeout=sent_number(load64(argv+40));let expected=load64(argv+64);
    if ssh_auth_key(s,1,1,0,0) || !st_untrusted(s) || ssh_host_fingerprint(s,out,51)!=50
        || !sw_eq(out,50,expected) || load8(out+50) {return 4;}
    if !ssh_verify_host_interactive(s,path,ask,timeout) {
        if st_live(s) || ssh_fd(s)>=0 || ssh_auth_key(s,1,1,0,0)
            || ssh_verify_host_interactive(s,1,1,1) || ssh_host_fingerprint(s,out,51)!= -1 {return 5;}
        let msg=ssh_error(s);let n=sw_len(msg);
        if n<=0 || syscall(1,2,msg,n,0,0,0)!=n {return 5;}
        return 1;
    }
    if load64(s+32)!=2 || ssh_verify_host_interactive(s,1,1,1)
        || ssh_authenticated(s) || ssh_verify_key(s,1) || !st_live(s) {return 6;}
    if !ssh_auth_key(s,load64(argv+48),load64(argv+56),0,0) || !ssh_authenticated(s)
        || ssh_host_fingerprint(s,out,51)!=50 || !sw_eq(out,50,expected) {return 7;}
    return 0;
}
// The optional algorithm argument also exercises retained signature
// verification independently of the already completed exchange.
fn sent_retained(s,algorithm,out) {
    let n=st_signature_len(s);
    if n<1 || !sw_eq(algorithm,sw_len(algorithm),ssh_host_algorithm(s)) {return 0;}
    let last=st_signature_blob(s)+n-1;let saved=load8(last);
    store8(last,saved^1);
    let result=ssh_host_fingerprint(s,out,51);
    store8(last,saved);
    return result== -1 && st_untrusted(s);
}
fn main(argc,argv) {
    if argc==1 {return sent_native();}
    if argc!=10 && argc!=11 {return 2;}
    let port=sent_number(load64(argv+16));
    let fd=ssh_tcp_connect(load64(argv+8),port,5000);
    let s=ssh_client_fd(fd,load64(argv+72),port,5000);
    if !s {return 3;}
    let p=cr_alloc(51);if !p {ssh_close(s);return 2;}
    let code=8;
    if argc==10 || sent_retained(s,load64(argv+80),p) {code=sent_verify(s,argv,p);}
    cr_free(p,51);ssh_close(s);
    return code;
}
