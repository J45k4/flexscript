// Login policy for flexssh. Verify the signed host before opening any
// identity, talking to an agent or authenticator, or reading a secret.
import "cli-arguments.flex";
import "sk.flex";
import "../fido/device.flex";
import "identity-agent.flex";

// The CLI security-key offer keeps its tighter historical bounds. Both
// this path and ordinary file/agent offers use the same exact decoder.
fn scl_offer_size(size) {return size==70 || (size>=108 && size<=420);}
fn scl_echo_size(n,size) {return scl_offer_size(size) && n==size+1;}
fn scl_offer_reply(s,n,expected,size) {
    return si_reply(s,n,expected,size,scl_echo_size(n,size));
}
fn scl_offer_send(s,c,at) {
    let size=sw_size(c)-at;
    if at<1 || !scl_offer_size(size) || !st_message(s,c) {return -1;}
    // Transport events and banners use their own buffers, leaving the
    // exact bytes of this offer in st_out until the next userauth write.
    return scl_offer_reply(s,su_login_next(s),st_out(s)+at,size);
}
fn scl_identity_size() {return si_pass(0)+4096;}
fn scl_agent(w,s,c) {return ssh_auth_config_agent(s,c,load64(w+64));}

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
        let pass=si_pass(w);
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
