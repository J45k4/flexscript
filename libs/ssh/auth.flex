// RFC 4252 public-key authentication. No credentials or agent requests
// until the client has matched a host pin or known_hosts record.
import "transport.flex";
import "keys.flex";
import "agent.flex";

fn su_allowed(phase,server,accepting) {
    if accepting {return server==1 && phase==1;}
    return !server && phase==2;
}
fn su_ready(s,user,accepting) {
    if !st_live(s) || !su_allowed(load64(s+32),st_server(s),accepting) {return 0;}
    let n=sw_len(user);
    return n>=1 && n<=255;
}
fn su_service(s,type) {
    let c=st_writer(s,type);
    return sw_text(c,"ssh-userauth") && st_message(s,c);
}
fn su_expect(s,type) {
    let n=st_receive(s);
    if !n || load8(st_in(s))!=type {return 0;}
    let c=st_reader(s,n);
    return sw_match(c,"ssh-userauth") && sw_left(c)==0;
}
// The 36 bytes before each payload are reserved for the signature input:
// string(session_id) followed by the exact unmodified userauth request.
fn su_prefix(p,sid) {
    cr_store32be(p-36,32);cr_copy(p-32,sid,32);
    return p-36;
}
fn su_request(s,user,seed,agent,pub,sig) {
    if !su_service(s,5) || !su_expect(s,6) {return 0;}
    let c=st_writer(s,50);
    sw_text(c,user);sw_text(c,"ssh-connection");sw_text(c,"publickey");
    sw_byte(c,1);sw_text(c,"ssh-ed25519");sw_ed_put(c,pub,32);
    if !sw_ok(c) {return 0;}
    let msg=su_prefix(st_out(s),st_sid(s));let n=36+sw_size(c);
    let ok=0;
    if agent {
        let left=sn_left(sn_now(),st_deadline(s));
        ok=left && ssh_agent_sign(agent,pub,msg,n,sig,left);
    }else {ok=crypto_ed25519_sign(seed,msg,n,sig);}
    if !ok || !sw_ed_put(c,sig,64) || !st_message(s,c) {return 0;}
    let count=0;
    while count<16 {
        let size=st_receive(s);if !size {return 0;}
        let type=load8(st_in(s));
        if type==52 {return size==1;}
        // Do not display untrusted terminal control codes in banners.
        if type!=53 {return 0;}
        c=st_reader(s,size);
        sw_field(c);sw_field(c);
        if sw_left(c)!=0 {return 0;}
        count=count+1;
    }
    return 0;
}
fn su_complete(s,ok) {
    if !st_live(s) || ok!=1 || !su_allowed(load64(s+32),st_server(s),st_server(s)) {return 0;}
    store64(s+32,3);return 1;
}
fn su_result(s,ok) {
    store64(s+56,0);
    if su_complete(s,ok) {return 1;}
    return st_fail(s,"SSH public-key authentication failed");
}
fn ssh_auth_seed(s,user,seed) {
    if !su_ready(s,user,0) {return 0;}
    let w=cr_alloc(96);if !w {return 0;}
    store64(s+56,st_deadline(s));
    let ok=crypto_ed25519_public(seed,w) && su_request(s,user,seed,0,w,w+32);
    cr_free(w,96);
    return su_result(s,ok);
}
fn ssh_auth_key(s,user,path,pass,pass_n) {
    if !su_ready(s,user,0) {return 0;}
    let seed=cr_alloc(32);if !seed {return 0;}
    let ok=ssh_key_load(path,pass,pass_n,seed) && ssh_auth_seed(s,user,seed);
    cr_free(seed,32);return ok;
}
fn ssh_auth_agent(s,user,path,pub) {
    if !su_ready(s,user,0) || path<=0 || !cr_span(pub,32) {return 0;}
    let sig=cr_alloc(64);if !sig {return 0;}
    store64(s+56,st_deadline(s));
    let ok=su_request(s,user,0,path,pub,sig);
    cr_free(sig,64);
    return su_result(s,ok);
}

// Embedded server policy binds exactly one username and one Ed25519 key.
// The unsigned public-key query may elicit PK_OK but can never log in.
fn su_authorize(user_ok,method_ok,key_ok,signed,verified) {
    if !user_ok || !method_ok || !key_ok {return 0;}
    if !signed {return 1;}
    if signed==1 && verified==1 {return 2;}
    return 0;
}
fn su_check(s,n,user,pub) {
    let c=st_reader(s,n);
    let named=sw_match(c,user);
    let service=sw_match(c,"ssh-connection");
    if !sw_match(c,"publickey") {return 0;}
    let signed=sw_get8(c);
    let algorithm=sw_match(c,"ssh-ed25519");
    let offered=sw_ed_get(c,32);
    if !offered || !algorithm || !service || signed>1 {return 0;}
    let matches=crypto_equal(pub,offered,32);
    let verified=0;
    if signed {
        let prefix=1+sw_size(c);
        let sig=sw_ed_get(c,64);
        if !sig || sw_left(c)!=0 {return 0;}
        // Copy the transcript to the dedicated output staging space.
        // Incoming message storage has no writable prefix.
        if prefix>65536 {return 0;}
        cr_copy(st_out(s),st_in(s),prefix);
        let msg=su_prefix(st_out(s),st_sid(s));
        verified=crypto_ed25519_verify(pub,msg,prefix+36,sig);
    }
    if sw_left(c)!=0 {return 0;}
    return su_authorize(named,service && algorithm,matches,signed,verified);
}
fn su_accept(s,user,pub) {
    if !su_expect(s,5) || !su_service(s,6) {return 0;}
    let attempts=0;
    while attempts<12 {
        let n=st_receive(s);
        if !n || load8(st_in(s))!=50 {return 0;}
        let decision=su_check(s,n,user,pub);
        if decision==2 {return st_message(s,st_writer(s,52));}
        if decision==1 {
            let c=st_writer(s,60);
            if !sw_text(c,"ssh-ed25519") || !sw_ed_put(c,pub,32) || !st_message(s,c) {return 0;}
        }else {
            let c=st_writer(s,51);
            if !sw_text(c,"publickey") || !sw_byte(c,0) || !st_message(s,c) {return 0;}
        }
        attempts=attempts+1;
    }
    return 0;
}
fn ssh_server_auth(s,user,pub) {
    if !su_ready(s,user,1) || !crypto_ed25519_validate(pub) {return 0;}
    store64(s+56,st_deadline(s));
    return su_result(s,su_accept(s,user,pub));
}
