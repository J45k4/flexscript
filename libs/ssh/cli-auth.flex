// Login policy for flexssh. Verify the signed host before opening any
// identity, talking to an agent or authenticator, or reading a secret.
import "cli-arguments.flex";
import "sk.flex";
import "../fido/device.flex";

// The unsigned offer is never a successful login. Only an exact PK_OK
// permits signing. Only a complete ordinary failure advertising publickey
// permits another identity. All other replies abort this authentication.
fn scl_offer_decision(kind,match,partial,offer,left) {
    if left!=0 {return -1;}
    if kind==60 && match==1 {return 1;}
    if kind==51 && !partial && offer>0 {return 0;}
    return -1;
}
// Compare the entire encoded algorithm and public blob, including both
// lengths. Ed25519 takes 70 bytes and the two SK formats take 108..420.
fn scl_offer_size(size) {return size==70 || (size>=108 && size<=420);}
fn scl_echo_size(n,size) {return scl_offer_size(size) && n==size+1;}
// For the fixed Ed25519 encoding, cover the 70 bytes with the verified
// 64-byte comparison and one final word. The two-byte overlap keeps both
// reads inside the fields and permits a byte-for-byte proof of PK_OK.
fn scl_echo_equal(a,b,n) {
    if n==70 {return crypto_equal(a,b,64) & (load64(a+62)==load64(b+62));}
    return crypto_equal(a,b,n);
}
fn scl_offer_reply(s,n,expected,size) {
    if n<1 || n>262144 {return -1;}
    let kind=load8(st_in(s));let c=st_reader(s,n);
    let match=0;let partial=0;let offer=0;
    if kind==60 {
        if !scl_echo_size(n,size) {return -1;}
        let fields=sw_take(c,size);
        match=fields && scl_echo_equal(fields,expected,size);
    }else if kind==51 {
        offer=kx_choice(c,"publickey");partial=sw_get8(c);
    }
    return scl_offer_decision(kind,match,partial,offer,sw_left(c));
}
fn scl_offer_send(s,c,at) {
    let size=sw_size(c)-at;
    if at<1 || !scl_offer_size(size) || !st_message(s,c) {return -1;}
    // Transport events and banners use their own buffers, leaving the
    // exact bytes of this offer in st_out until the next userauth write.
    return scl_offer_reply(s,su_login_next(s),st_out(s)+at,size);
}
fn scl_offer(s,user,pub) {
    let c=su_userauth(s,user,"publickey");
    if !sw_byte(c,0) {return -1;}
    let at=sw_size(c);
    if !sw_text(c,"ssh-ed25519") || !sw_ed_put(c,pub,32) {return -1;}
    return scl_offer_send(s,c,at);
}

// The file descriptor is checked before and after the read. Keep one
// copy for both the public offer and decryption, so the selected key
// cannot change between a positive reply and the signature.
fn scl_identity_size() {return 288+65544+4096+96;}
fn scl_identity_read(path,w) {
    if !path {return 0;}
    let fd=syscall(2,path,0xa0900,0,0,0,0);
    if fd<0 {return 0;}
    let n=skey_read(fd,w,w+288);
    if syscall(3,fd,0,0,0,0,0) || !n {return 0;}
    return skey_unarmor(w+288,n,w+288);
}
fn scl_identity_pass(s,block,pass,batch) {
    if block==8 {return 0;}
    if block!=16 || batch {return -1;}
    let n=smp_secret("Identity passphrase: ",pass,4096,st_deadline(s));
    if n<=0 {return -1;}
    return n;
}
fn scl_identity_try(s,user,path,batch,w) {
    let p=w+288;let pass=p+65544;let seed=pass+4096;
    let n=scl_identity_read(path,w);
    let block=skey_profile(p,n);
    if !block || (batch && block==16) {return 0;}
    let list=p+35;if block==16 {list=p+67;}
    let pub=list+27;
    if !skey_public(list) || !skey_private_size(cr_load32be(list+59),n-(list+63-p),block)
        || !crypto_ed25519_validate(pub) {return 0;}
    let offered=scl_offer(s,user,pub);
    if offered!=1 {return offered;}
    let length=scl_identity_pass(s,block,pass,batch);
    if length<0 || !skey_binary(p,n,pass,length,seed) {return -1;}
    crypto_wipe(pass,4096);
    if !su_key_submit(s,user,seed,0,pub,seed+32) {return -1;}
    return 1;
}
fn scl_identities(s,c,mfa) {
    let user=ssh_config_user(c);
    if !su_ready(s,user,0) || !ssh_config_identity(c,0) {return 0;}
    store64(s+56,st_deadline(s));
    if !su_start(s) {return sm_finish(s,0);}
    let i=0;let sent=0;
    while !sent && ssh_config_identity(c,i) && sn_left(sn_now(),st_deadline(s)) {
        let w=cr_alloc(scl_identity_size());
        if !w {return sm_finish(s,0);}
        sent=scl_identity_try(s,user,ssh_config_identity(c,i),ssh_config_batch(c),w);
        cr_free(w,scl_identity_size());
        i=i+1;
    }
    if sent!=1 {return sm_finish(s,0);}
    return sm_continue(s,user,su_login_reply(s),mfa,-1,-1);
}

// Only enumerate the agent in the absence of an explicit IdentityFile
// list. Missing files may be skipped, never replaced with other keys.
fn scl_agent(w,s,c) {
    let path=load64(w+64);
    let user=ssh_config_user(c);
    if !path || !su_ready(s,user,0) {return 0;}
    let explicit=ssh_config_explicit_identities(c);
    let p=cr_alloc(96);if !p {return 0;}
    store64(s+56,st_deadline(s));
    let i=0;let offered= -1;
    if su_start(s) {offered=0;}
    while !offered && i<16 && (!explicit || ssh_config_identity(c,i)) {
        let left=sn_left(sn_now(),st_deadline(s));
        if !left {offered= -1;}
        else if explicit {
            if ssh_public_key(ssh_config_identity(c,i),p) {offered=scl_offer(s,user,p);}
        }else if ssh_agent_identity(path,i,p,left) {offered=scl_offer(s,user,p);}
        else {offered= -1;}
        i=i+1;
    }
    let sent=offered==1 && su_key_submit(s,user,0,path,p,p+32);
    cr_free(p,96);
    return sm_finish(s,sent && su_login_reply(s)==1);
}

// Parse the public envelope first. A software private key uses the same
// encryption profile, but must never trigger a security-key prompt.
fn scl_sk_offer(s,user,c,p,n) {
    let block=ssk_profile(sw_begin(c,p,n));
    if !block || sw_get32(c)!=1 {return 0;}
    let blob=sw_field(c);let bn=sw_length(c);
    if !blob || !sw_field(c) || sw_left(c)!=0 || !ssk_private_size(sw_length(c),bn,block) {return 0;}
    let name=sw_field(sw_begin(c,blob,bn));let len=sw_length(c);
    if !name {return 0;}
    let alg= -8;
    if sw_eq(name,len,ssk_name(-7)) {alg= -7;}
    else if !sw_eq(name,len,ssk_name(-8)) {return 0;}
    if !su_start(s) {return 0;}
    let req=su_userauth(s,user,"publickey");
    if !sw_byte(req,0) {return 0;}
    let at=sw_size(req);
    if !sw_text(req,ssk_name(alg)) || !sw_string(req,blob,bn)
        || scl_offer_send(s,req,at)!=1 {return 0;}
    return block;
}
fn scl_security_key(s,c) {
    let w=cr_alloc(scl_identity_size());if !w {return 0;}
    let n=scl_identity_read(ssh_config_identity(c,0),w);let key=0;
    if n>0 {
        let block=scl_sk_offer(s,ssh_config_user(c),w,w+288,n);
        let pass=w+288+65544;
        let length=scl_identity_pass(s,block,pass,ssh_config_batch(c));
        if length>=0 {key=ssk_binary(w,w+288,n,pass,length);}
    }
    cr_free(w,scl_identity_size());
    return key;
}
fn scl_device(path,timeout) {
    if path {return fido_open(path,timeout);}
    let i=fido_find(0);if i<0 {return 0;}
    return fido_open_index(i,timeout);
}
fn scl_sk_submit(s,user,key,dev,pin,n) {
    if !dev || n<0 || !ssk_inputs(key,dev,pin,n) {return 0;}
    let sig=cr_alloc(128);if !sig {return 0;}
    let reply=ssk_submit(s,user,key,dev,pin,n,sig);
    cr_free(sig,128);return reply;
}
fn scl_sk(w,s,c,mfa) {
    store64(s+56,st_deadline(s));
    let key=scl_security_key(s,c);if !key {return sm_finish(s,0);}
    let timeout=sn_left(sn_now(),st_deadline(s));
    let dev=0;if timeout {dev=scl_device(load64(w+72),timeout);}
    let pin=0;let n=0;
    if dev && load64(w+80) {
        pin=cr_alloc(64);
        n= -1;
        if pin {n=smp_secret("Security key PIN: ",pin,63,st_deadline(s));}
        if !n {n= -1;}
    }
    let user=ssh_config_user(c);
    let reply=scl_sk_submit(s,user,key,dev,pin,n);
    cr_free(pin,64);fido_close(dev);ssh_sk_free(key);
    return sm_continue(s,user,reply,mfa,-1,-1);
}
fn scl_auth_permitted(mode,batch,pin) {
    if mode<0 || mode>7 || (pin && mode!=5 && mode!=6) {return 0;}
    return !batch || (!pin && (mode==0 || mode==5 || mode==7));
}
fn scl_trusted(s) {return st_live(s) && su_allowed(load64(s+32),st_server(s),0);}
fn scl_login(w,s,c,jump) {
    if !scl_trusted(s) {return 0;}
    let user=ssh_config_user(c);
    if !su_ready(s,user,0) {return 0;}
    let mode=0;let pin=0;
    if !jump {mode=load64(w+56);pin=load64(w+80);}
    if !scl_auth_permitted(mode,ssh_config_batch(c),pin) {return 0;}
    if mode<2 {return scl_identities(s,c,mode);}
    if mode==2 {return ssh_auth_password_tty(s,user);}
    if mode==3 {return ssh_auth_password_mfa_tty(s,user);}
    if mode==4 {return ssh_auth_interactive(s,user);}
    if mode==7 {return scl_agent(w,s,c);}
    return scl_sk(w,s,c,mode==6);
}
