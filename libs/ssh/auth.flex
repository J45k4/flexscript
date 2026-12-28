// RFC 4252 authentication. No credentials or agent requests
// until the client has matched a host pin or known_hosts record.
import "transport.flex";
import "identity-key.flex";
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
fn su_start(s) {return su_service(s,5) && su_expect(s,6);}
// Keep the exact client username carried on the wire. The connection
// owner may use it to bind shared sessions only after final success.
fn su_record_user(s,user,n) {
    if st_size()<597248 || n<1 || n>255 {return 0;}
    cr_copy(s+596992,user,n);store8(s+596992+n,0);
    return 1;
}
fn ssh_authenticated_user(s) {
    if !ssh_authenticated(s) || st_server(s) || st_size()<597248 || !load8(s+596992) {return 0;}
    return s+596992;
}
fn su_userauth(s,user,method) {
    let c=st_writer(s,50);
    let n=sw_len(user);
    if !su_record_user(s,user,n) {sw_error(c);return c;}
    sw_string(c,s+596992,n);sw_text(c,"ssh-connection");sw_text(c,method);
    return c;
}
// A banner may precede any authentication reply. Bound the number and
// parse both strings, but never render untrusted banner bytes locally.
fn su_login_next(s) {
    let count=0;
    while count<16 {
        let n=st_receive(s);if !n {return 0;}
        if load8(st_in(s))!=53 {return n;}
        let c=st_reader(s,n);
        sw_field(c);sw_field(c);
        if sw_left(c)!=0 {return 0;}
        count=count+1;
    }
    return 0;
}
// Only an exact SSH_MSG_USERAUTH_SUCCESS authenticates. Partial success
// is a distinct instruction to an opt-in caller, never a truthy login.
fn su_login_decision(type,n,partial,offer,left) {
    if type==52 {return n==1;}
    if type==51 && partial==1 && offer>0 && left==0 {return 2;}
    return 0;
}
fn su_login_reply(s) {
    let n=su_login_next(s);if !n {return 0;}
    let type=load8(st_in(s));
    if type!=51 {return su_login_decision(type,n,0,0,0);}
    let c=st_reader(s,n);
    let offer=kx_choice(c,"keyboard-interactive");
    let partial=sw_get8(c);
    return su_login_decision(type,n,partial,offer,sw_left(c));
}
// The 36 bytes before each payload are reserved for the signature input:
// string(session_id) followed by the exact unmodified userauth request.
fn su_prefix(p,sid) {
    cr_store32be(p-36,32);cr_copy(p-32,sid,32);
    return p-36;
}
fn su_key_send(s,user,seed,agent,pub,sig) {
    return su_start(s) && su_key_submit(s,user,seed,agent,pub,sig);
}
// For callers that already negotiated the service and received PK_OK.
fn su_key_submit(s,user,seed,agent,pub,sig) {
    let c=su_userauth(s,user,"publickey");
    sw_byte(c,1);sw_text(c,"ssh-ed25519");sw_ed_put(c,pub,32);
    if !sw_ok(c) {return 0;}
    let msg=su_prefix(st_out(s),st_sid(s));let n=36+sw_size(c);
    let ok=0;
    if agent {
        let left=sn_left(sn_now(),st_deadline(s));
        ok=left && ssh_agent_sign(agent,pub,msg,n,sig,left);
    }else {ok=crypto_ed25519_sign(seed,msg,n,sig);}
    return ok && sw_ed_put(c,sig,64) && st_message(s,c);
}
// Ordinary key and agent callers do not opt in to an interactive prompt.
fn su_request(s,user,seed,agent,pub,sig) {
    return su_key_send(s,user,seed,agent,pub,sig) && su_login_reply(s)==1;
}
fn su_complete(s,ok) {
    if !st_live(s) || ok!=1 || !su_allowed(load64(s+32),st_server(s),st_server(s)) {return 0;}
    store64(s+32,3);return 1;
}
fn su_finish(s,ok,why) {
    store64(s+56,0);
    if su_complete(s,ok) {return 1;}
    return st_fail(s,why);
}
fn su_result(s,ok) {return su_finish(s,ok,"SSH public-key authentication failed");}
fn ssh_auth_seed(s,user,seed) {
    if !su_ready(s,user,0) {return 0;}
    let w=cr_alloc(96);if !w {return 0;}
    store64(s+56,st_deadline(s));
    let ok=crypto_ed25519_public(seed,w) && su_request(s,user,seed,0,w,w+32);
    cr_free(w,96);
    return su_result(s,ok);
}

// An unsigned offer cannot log in. An exact PK_OK allows one signature.
// Only an ordinary, complete failure still advertising publickey permits
// another offer. Reject partial success and unsolicited USERAUTH_SUCCESS.
fn scl_offer_decision(kind,match,partial,offer,left) {
    if left!=0 {return -1;}
    if kind==60 && match==1 {return 1;}
    if kind==51 && !partial && offer>0 {return 0;}
    return -1;
}
fn scl_echo_equal(a,b,n) {
    // Two overlapping loads keep the fixed Ed25519 comparison provable.
    if n==70 {return crypto_equal(a,b,64) & (load64(a+62)==load64(b+62));}
    return crypto_equal(a,b,n);
}
fn si_reply(s,n,expected,size,exact) {
    if n<1 || n>262144 {return -1;}
    let kind=load8(st_in(s));let c=st_reader(s,n);
    let match=0;let partial=0;let offer=0;
    if kind==60 {
        if !exact {return -1;}
        let fields=sw_take(c,size);
        match=fields && scl_echo_equal(fields,expected,size);
    }else if kind==51 {
        offer=kx_choice(c,"publickey");partial=sw_get8(c);
    }
    return scl_offer_decision(kind,match,partial,offer,sw_left(c));
}
fn si_offer_size(id,bn) {
    if id==1 {return bn==51;}
    if id==2 {return bn==104;}
    if id==3 || id==4 {return bn>=277 && bn<=1049;}
    return id>=5 && id<=8 && bn>0 && bn<=32768;
}
fn si_fields(c,id,blob,bn) {
    return si_offer_size(id,bn) && sw_text(c,shk_name(id)) && sw_string(c,blob,bn);
}
fn si_offer_once(s,user,id,blob,bn) {
    let c=su_userauth(s,user,"publickey");
    if !sw_byte(c,0) {return -1;}
    let at=sw_size(c);
    if !si_fields(c,id,blob,bn) {return -1;}
    let size=sw_size(c)-at;
    if !st_message(s,c) {return -1;}
    // Transport events and banners use their own buffers, preserving
    // the serialized algorithm and key, including both length fields.
    let n=su_login_next(s);
    return si_reply(s,n,st_out(s)+at,size,n==size+1);
}
fn si_retry(id,reply) {return !reply && (id==3 || id==7);}
// Return the exact accepted algorithm, 0 to continue or -1 to abort.
// A plain RSA key and an RSA certificate each have two SHA-2 choices.
fn si_offer(s,user,id,blob,bn,w) {
    let reply=si_offer_once(s,user,id,blob,bn);
    if si_retry(id,reply) {id=id+1;reply=si_offer_once(s,user,id,blob,bn);}
    if reply!=1 {return reply;}
    store64(w+80,blob);store64(w+88,bn);
    return id;
}
fn si_signed_request(s,user,w,id) {
    let c=su_userauth(s,user,"publickey");
    if !sw_byte(c,1) || !si_fields(c,id,load64(w+80),load64(w+88)) {return 0;}
    su_prefix(st_out(s),st_sid(s));
    return c;
}
// Never put candidate bytes in a transport packet. The public operation
// verifies the complete signature under the exact ordinary key selected
// for this offer, including the hash bound to the RSA algorithm.
fn si_verified(w,id,sn,msg,n) {
    let sig=si_algorithm(load64(w+8),id);
    return sig && shk_verify(sig,load64(w+16),load64(w+24),si_signature(w)+32,sn,msg,n);
}
fn si_send(s,c,w,id,sn) {
    if sn<=0 || sn>2048 || !si_verified(w,id,sn,st_out(s)-36,sw_size(c)+36)
        || !sn_left(sn_now(),st_deadline(s)) {return 0;}
    return sw_string(c,si_signature(w)+32,sn) && st_message(s,c);
}
fn si_submit(s,user,w,id) {
    let req=si_signed_request(s,user,w,id);if !req {return 0;}
    let sn=si_candidate(w,id,st_out(s)-36,sw_size(req)+36);
    crypto_wipe(si_secret(w),sir_size());
    return si_send(s,req,w,id,sn);
}

// The raw file APIs take one explicit path and a borrowed passphrase.
// Validate and unlock before starting ssh-userauth. A local load error
// (-1) leaves the trusted transport reusable. After starting the service
// the caller must finish the exchange, even when sending failed (0).
fn su_file_send(s,user,path,pass,pn) {
    if pn<0 || pn>1048576 || (!pass && pn>0) || !cr_span(pass,pn) {return -1;}
    let size=si_certificate(0);let w=cr_alloc(size);if !w {return -1;}
    store64(s+56,st_deadline(s));
    if !skey_path(path,si_secret(w)) || !si_envelope(w,scl_identity_read(path,w))
        || !si_load(w,pass,pn) {
        cr_free(w,size);store64(s+56,0);return -1;
    }
    let id=load64(w+8);let blob=load64(w+16);let bn=load64(w+24);
    let sent=0;
    if su_start(s) {
        // Preserve the single signed Ed25519 request of the raw APIs.
        // Query new key types first to negotiate RSA SHA-2 before signing.
        if id==1 {store64(w+80,blob);store64(w+88,bn);}
        else {id=si_offer(s,user,id,blob,bn,w);}
        sent=id>0 && si_submit(s,user,w,id);
    }
    cr_free(w,size);return sent;
}
fn ssh_auth_key(s,user,path,pass,pass_n) {
    if !su_ready(s,user,0) {return 0;}
    let sent=su_file_send(s,user,path,pass,pass_n);
    if sent<0 {return 0;}
    return su_result(s,sent && su_login_reply(s)==1);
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
