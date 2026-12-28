// Standalone native identity tests. Optional arguments drive disposable
// ssh-keygen files or the encrypted test peer in tests/ssh/identity.py.
import "../identity-agent.flex";

// Build a small, unencrypted OpenSSH P-256 record from scalar one. This
// exercises a minimal one-byte mpint, as well as a nonempty comment.
fn sit_record(w) {
    let c=w;let data=si_raw(w);let d=si_pass(w);
    crypto_wipe(d,32);store8(d+31,1);
    if !crypto_p256_public(d,d+32) {return 0;}
    sw_begin(c,data,512);
    sw_bytes(c,"openssh-key-v1",15);sw_text(c,"none");sw_text(c,"none");sw_word(c,0);
    sw_word(c,1);sw_word(c,104);
    let blob=data+sw_size(c);
    sw_text(c,"ecdsa-sha2-nistp256");sw_text(c,"nistp256");
    sw_word(c,65);sw_byte(c,4);sw_bytes(c,d+32,64);
    let len=sw_take(c,4);let first=sw_size(c);
    sw_word(c,42);sw_word(c,42);sw_bytes(c,blob,104);
    sw_string(c,d+31,1);sw_text(c,"ok");
    let i=1;
    while (sw_size(c)-first)&7 {sw_byte(c,i);i=i+1;}
    if !len || !sw_ok(c) {return 0;}
    cr_store32be(len,sw_size(c)-first);
    return sw_size(c);
}
fn sit_ec(w) {
    let n=sit_record(w);if !n {return 1;}
    let i=0;
    while i<n {
        if si_envelope(w,i) {return 2;}
        i=i+1;
    }
    if si_envelope(w,n+1) || si_envelope(w,n)!=8 || !si_unlock(w,0,0) {return 3;}
    let sn=si_candidate(w,6,"abc",3);
    if !sn || !si_verified(w,6,sn,"abc",3) || !si_verified(w,2,sn,"abc",3)
        || si_verified(w,1,sn,"abc",3) || si_verified(w,6,sn,"abd",3)
        || si_verified(w,6,sn-1,"abc",3) || si_candidate(w,7,"abc",3) {return 4;}
    let sig=si_signature(w)+32;
    store8(sig+sn-1,load8(sig+sn-1)^1);
    if si_verified(w,6,sn,"abc",3) {return 5;}
    // Every duplicated public byte, each checkint, all lengths, the
    // scalar and every padding byte must affect acceptance.
    let priv=load64(w+32);let size=load64(w+40);
    i=0;
    while i<size {
        let b=load8(priv+i);
        if i==121 || i==122 {store8(priv+i,0);}else {store8(priv+i,b^1);}
        if si_unlock(w,0,0) {return 6;}
        store8(priv+i,b);i=i+1;
    }
    // A different, well-formed scalar still has to reproduce the point.
    store8(priv+116,2);
    if si_unlock(w,0,0) {return 7;}
    store8(priv+116,1);
    cr_fill(si_pass(w),42,4096);
    if !si_load(w,si_pass(w),32) || load8(si_secret(w)+31)!=1 {return 36;}
    i=priv;
    while i<si_secret(w) {
        if load8(i) {return 37;}
        i=i+1;
    }
    return 0;
}
fn sit_rsa(w) {
    let d=si_pass(w);let em=si_raw(w);
    let id=3;
    while id<=4 {
        if id==3 {if !crypto_sha512("abc",3,d) {return 8;}}
        else if !crypto_sha256("abc",3,d) {return 9;}
        let k=256;
        while k<=1024 {
            store8(em+k,173);
            if !sir_em(em,k,id,"abc",3) || !shk_rsa_encoded(em,k,d,id) || load8(em+k)!=173 {return 10;}
            let b=sir_width(k);
            sir_unpack(em+2048,2*b,em,k);sir_pack(em+1024,k,em+2048);
            if !crypto_equal(em+1024,em,k) {return 11;}
            if k==256 {k=257;}else if k==257 {k=384;}else if k==384 {k=512;}else {k=k*2;}
        }
        id=id+1;
    }
    if sir_width(255) || sir_width(1025) || sir_em(em,256,1,"abc",3)
        || sir_em(em,256,7,"abc",3) {return 12;}
    // Exercise carry propagation and a low addend in the full product.
    let x=em;let y=x+16;let acc=y+16;
    store64(x,0xffffffff);store64(x+8,0xffffffff);
    store64(y,0xffffffff);store64(y+8,0xffffffff);
    cr_copy(acc,x,16);sir_product(acc,x,16,y,16);
    if load64(acc) || load64(acc+8) || load64(acc+16)!=0xffffffff || load64(acc+24)!=0xffffffff {return 13;}
    let table=acc+32;let i=0;
    while i<16 {cr_fill(table+i*256,i+1,256);i=i+1;}
    i=0;
    while i<16 {
        sir_gather(d,table,i,256);
        if !crypto_equal(d,table+i*256,256) {return 14;}
        i=i+1;
    }
    return 0;
}
fn sit_agent(w) {
    let c=w;let p=si_raw(w);let views=si_pass(w);
    sw_begin(c,p,8192);sw_byte(c,12);sw_word(c,18);
    sw_word(c,11);sw_text(c,"unknown");sw_text(c,"skip");
    let first=sw_size(c)+4;let i=0;
    while i<17 {sw_ed_put(c,views,32);sw_word(c,0);i=i+1;}
    let n=sw_size(c);
    if sia_parse(c,p,n,views)!=16 || load64(views)!=p+first || load64(views+8)!=51 {return 15;}
    i=0;
    while i<n {
        if sia_parse(c,p,i,views) {return 16;}
        i=i+1;
    }
    if sia_parse(c,p,n+1,views) {return 17;}
    cr_store32be(p+n-4,0xffffffff);
    if sia_parse(c,p,n,views) {return 18;}
    store8(p,14);cr_store32be(p+1,2048);
    if sia_response(p,2053)!=2048 || sia_response(p,2052) || sia_response(p,2054)
        || sia_response(0,1) || sia_response(0,0) {return 19;}
    return 0;
}
fn sit_echo(s) {
    let p=st_in(s);let expected=st_out(s);
    store8(p,60);
    let n=32840;let i=0;
    while i<n {
        store8(p+1+i,i);store8(expected+i,i);i=i+1;
    }
    if si_reply(s,n+1,expected,n,1)!=1 || si_reply(s,n,expected,n,0)!= -1
        || si_reply(s,n+2,expected,n,0)!= -1 {return 20;}
    i=0;
    while i<n {
        store8(p+1+i,i^1);
        if si_reply(s,n+1,expected,n,1)!= -1 {return 21;}
        store8(p+1+i,i);i=i+131;
    }
    store8(p+n,n);
    if si_reply(s,n+1,expected,n,1)!= -1 {return 22;}
    store64(s+32,1);
    if ssh_auth_config(s,1) || ssh_auth_config_agent(s,1,1) {return 23;}
    store64(s+8,1);store64(s+32,2);
    if ssh_auth_config(s,1) || ssh_auth_config_agent(s,1,1) {return 24;}
    return 0;
}
// Every truncated file, public line and agent list ends immediately
// before an inaccessible page. A valid final line needs no terminator.
fn sit_boundaries(w,end) {
    let n=sit_record(w);let i=0;
    if !n || !si_envelope(w,n) {return 38;}
    while i<=n {
        cr_copy(end-i,si_raw(w),i);
        if (si_envelope(end-i-si_raw(0),i)!=0)!=(i==n) {return 39;}
        i=i+1;
    }
    let blob=load64(w+16);let text=si_subject(w);let out=si_certificate(w);
    cr_copy(text,"ecdsa-sha2-nistp256 ",20);
    if crypto_base64(blob,104,text+20,256)!=140 {return 40;}
    i=0;
    while i<=160 {
        cr_copy(end-i,text,i);
        let bn=si_public_line(end-i,i,out);
        if (shk_plain_id(out,bn)==2)!=(i==160) {return 41;}
        i=i+1;
    }
    if !shost_same(out,104,blob,104) {return 42;}
    let c=sw_begin(w,text,256);
    sw_byte(c,12);sw_word(c,1);sw_string(c,blob,104);sw_text(c,"fixture");
    n=sw_size(c);i=0;
    while i<=n {
        cr_copy(end-i,text,i);
        if sia_parse(c,end-i,i,out)!=(i==n) {return 43;}
        i=i+1;
    }
    return 0;
}
fn sit_guard(w) {
    let page=cr_alloc(8192);if !page {return 44;}
    let end=page+4096;
    if syscall(10,end,4096,0,0,0,0) {cr_free(page,8192);return 45;}
    let code=sit_boundaries(w,end);
    if syscall(10,end,4096,3,0,0,0) {return 46;}
    cr_free(page,8192);return code;
}
fn sit_native(w) {
    let code=sit_ec(w);
    if !code {code=sit_rsa(w);}
    if !code {code=sit_agent(w);}
    if !code {code=sit_guard(w);}
    let s=cr_alloc(st_size());if !s {return 25;}
    if !code {code=sit_echo(s);}
    cr_free(s,st_size());return code;
}

// Sign only this fixed test message. An invalid test file or password
// emits no bytes. A signature is returned only after public verification.
fn sit_file(w,id,path) {
    let pass=si_pass(w);let pn=0;let got=1;
    while got {
        got=syscall(0,0,pass+pn,4096-pn,0,0,0);
        if got>0 {pn=pn+got;if pn>=4096 {return 26;}}
        else if got<0 && got!= -4 {return 27;}
    }
    if !si_envelope(w,scl_identity_read(path,w)) || !si_unlock(w,pass,pn) {return 0;}
    let msg="OpenSSH identity interop";let n=sw_len(msg);
    let sn=si_candidate(w,id,msg,n);
    if !sn || !si_verified(w,id,sn,msg,n) {return 0;}
    let sig=si_signature(w)+32;
    let b=load8(sig+sn-1);store8(sig+sn-1,b^1);
    if si_verified(w,id,sn,msg,n) {return 28;}
    store8(sig+sn-1,b);
    if syscall(1,1,sig,sn,0,0,0)!=sn {return 29;}
    return 0;
}
// A rejected local passphrase must leave the session ready to retry.
// The supplied passphrase is borrowed, including on the MFA paths.
fn sit_explicit(s,mode,path,pass) {
    let user="fixture";
    if ssh_auth_key(s,user,path,0,1) || ssh_auth_key(s,user,path,1,1048577)
        || ssh_auth_key(s,user,path,"wrong",5) || ssh_auth_key_mfa(s,user,path,"wrong",5)
        || !scl_trusted(s) || load64(s+56) {return -1;}
    let phrase="fixture passphrase";let n=sw_len(phrase);
    cr_copy(pass,phrase,n);
    let ok=0;
    if mode==2 {ok=ssh_auth_key(s,user,path,pass,n);}
    else if mode==3 {ok=ssh_auth_key_mfa(s,user,path,pass,n);}
    else if mode==4 {ok=ssh_auth_key_mfa_fd(s,user,path,pass,n,0,1);}
    if !crypto_equal(pass,phrase,n) {return -1;}
    return ok;
}
// Match the fixed host of tests/mfa.flex. Python supplies the server's
// userauth decisions over an encrypted socketpair for the MFA checks.
fn sit_login(w,fd,mode,path,agent) {
    cr_fill(w,42,32);if !crypto_ed25519_public(w,w+32) {return 30;}
    let c=ssh_config_new("/tmp","fixture");
    if !c || !ssh_config_set(c,"IdentityFile",path) || !ssh_config_resolve(c,"fixture","none") {return 31;}
    let s=ssh_client_fd(fd,"fixture",22,5000);
    if !s || !ssh_verify_key(s,w+32) {return 32;}
    let ok=0;
    if mode==5 {ok=ssh_auth_config_agent(s,c,agent);}
    else if mode>=2 {ok=sit_explicit(s,mode,path,w+64);}
    else if mode==1 {ok=scl_identities(s,c,1);}
    else {ok=ssh_auth_config(s,c);}
    if ok!=ssh_authenticated(s) || load64(s+56) || (!ok && ssh_authenticated_user(s)) {return 33;}
    ssh_config_free(c);ssh_close(s);
    return 1-ok;
}
fn main(argc,argv) {
    let w=cr_alloc(si_size());if !w {return 34;}
    let code=35;
    if argc==1 {code=sit_native(w);}
    else if argc==3 {code=sit_file(w,load8(load64(argv+8))-48,load64(argv+16));}
    else if argc==4 || argc==5 {
        let p=load64(argv+8);let fd=scfg_uint(p,sw_len(p),2147483647);
        let agent=0;if argc==5 {agent=load64(argv+32);}
        code=sit_login(w,fd,load8(load64(argv+16))-48,load64(argv+24),agent);
    }
    cr_free(w,si_size());
    return code;
}
