// RFC 4252 password and RFC 4256 keyboard-interactive client. Every path
// starts in the trusted client phase and shares one authentication deadline.
import "auth.flex";
import "prompt.flex";

fn sm_ready(s,user,input,output) {
    if !su_ready(s,user,0) {return 0;}
    if input== -1 && output== -1 {return 1;}
    return input!=ssh_fd(s) && output!=ssh_fd(s) && smp_valid_fds(input,output);
}
fn sm_round(round,count) {return round>=0 && round<16 && count>=0 && count<=8;}
fn sm_field(c,d,limit) {
    let p=sw_field(c);
    if !p || sw_length(c)>limit {return 0;}
    store64(d,p);store64(d+8,sw_length(c));
    return 1;
}
fn sm_prompt(c,d) {
    if !sm_field(c,d,1024) {return 0;}
    let echo=sw_get8(c);
    if !sw_ok(c) || echo>1 {return 0;}
    store64(d+16,echo);return 1;
}
// A push without prompts ends at the count. In particular a missing
// count is an error, even though a failed sw_get32 returns zero.
fn sm_prompt_count(c,round) {
    let count=sw_get32(c);
    if !sm_round(round,count) || (!count && sw_left(c)!=0) {return -1;}
    return count;
}
fn sm_header(c,round,fields) {
    if !sm_field(c,fields,256) || !sm_field(c,fields+16,4096)
        || !sw_field(c) || sw_length(c)>64 {return -1;}
    return sm_prompt_count(c,round);
}
// Validate the whole info-request before displaying any text or consuming
// any credentials. Views borrow the current authenticated input packet.
// Two (p,n) fields followed by at most eight (p,n,echo) triples.
fn sm_info(c,round,fields) {
    let count=sm_header(c,round,fields);
    if count<=0 {return count;}
    let i=0;
    while i<count {
        if !sm_prompt(c,fields+32+i*24) {return -1;}
        i=i+1;
    }
    if sw_left(c)!=0 {return -1;}
    return count;
}
fn sm_show(g,fields,count) {
    let name="name ";let instruction="instruction ";
    let tty=load64(g+32);
    if tty {name="SSH name: ";instruction="SSH instruction: ";}
    if load64(fields+8) && !smp_display(g,name,load64(fields),load64(fields+8),0) {return 0;}
    if load64(fields+24) && !smp_display(g,instruction,load64(fields+16),load64(fields+24),0) {return 0;}
    if tty {return 1;}
    // App records include zero-prompt push challenges. The decimal count
    // fits in a single byte under sm_round's limit.
    store8(g+288,48+count);
    return smp_display(g,"prompts ",g+288,1,0);
}
fn sm_collect(g,c,fields,count,answer) {
    if !sm_show(g,fields,count) {return 0;}
    let i=0;
    while i<count {
        let d=fields+32+i*24;
        let label="prompt 0 ";
        if load64(d+16) {label="prompt 1 ";}
        // A remote echo request never overrides local secret handling.
        if load64(g+32) {label="SSH prompt: ";}
        let n=smp_ask(g,label,load64(d),load64(d+8),answer,smp_limit());
        let ok=n>=0 && sw_string(c,answer,n);
        crypto_wipe(answer,smp_limit());
        if !ok {return 0;}
        i=i+1;
    }
    return 1;
}
// st_out is the plaintext staging buffer. On a sealing failure st_wire
// may also contain plaintext. Wipe both on *every* exit, including when
// one answer was already encoded and the next prompt was cancelled.
fn sm_send(s,c,ready) {
    let ok=ready && st_message(s,c);
    crypto_wipe(st_out(s),65536);
    crypto_wipe(st_wire(s),65536+40);
    return ok;
}
fn sm_respond(s,size,round,input,output,w) {
    let count=sm_info(st_reader(s,size),round,w);
    if count<0 {return 0;}
    let c=st_writer(s,61);
    let ok=sw_word(c,count);
    // A completely empty challenge needs no controlling terminal.
    if count || load64(w+8) || load64(w+24) || input>=0 {
        let g=smp_open(input,output,load64(s+56));
        if !g {return sm_send(s,c,0);}
        ok=ok && sm_collect(g,c,w,count,w+224);
        if !smp_close(g) {ok=0;}
    }
    return sm_send(s,c,ok);
}
fn sm_exchange(s,user,input,output,w) {
    let c=su_userauth(s,user,"keyboard-interactive");
    // Empty language tag and submethods permit any server-selected flow.
    if !sw_word(c,0) || !sw_word(c,0) || !st_message(s,c) {return 0;}
    let round=0;
    while 1 {
        let n=su_login_next(s);if !n {return 0;}
        let type=load8(st_in(s));
        if type!=60 {return su_login_decision(type,n,0,0,0)==1;}
        if !sm_respond(s,n,round,input,output,w) {return 0;}
        round=round+1;
    }
    return 0;
}
fn sm_interactive(s,user,input,output) {
    let size=224+smp_limit();
    let w=cr_alloc(size);if !w {return 0;}
    let ok=sm_exchange(s,user,input,output,w);
    cr_free(w,size);return ok;
}
fn sm_final(reply,now,deadline) {return reply==1 && sn_left(now,deadline)>0;}
// Internal continuation for a signed security-key request after a partial
// success. The caller owns the service, deadline and final su_result call.
fn su_interactive_tty(s,user) {
    if !su_ready(s,user,0) || !load64(s+56) {return 0;}
    return sm_final(sm_interactive(s,user,-1,-1),sn_now(),load64(s+56));
}
fn sm_finish(s,ok) {
    return su_finish(s,sm_final(ok,sn_now(),load64(s+56)),"SSH authentication failed");
}
fn sm_begin_interactive(s,user,input,output) {
    if !sm_ready(s,user,input,output) {return 0;}
    store64(s+56,st_deadline(s));
    return sm_finish(s,su_start(s) && sm_interactive(s,user,input,output));
}
fn ssh_auth_interactive(s,user) {return sm_begin_interactive(s,user,-1,-1);}
fn ssh_auth_interactive_fd(s,user,input,output) {
    return sn_fd(input) && sn_fd(output) && sm_begin_interactive(s,user,input,output);
}

// No fallback after an ordinary rejection, password expiry or malformed
// reply. At most one new method follows the first factor, on this service.
fn sm_continue(s,user,reply,mfa,input,output) {
    if reply==2 && mfa {return sm_finish(s,sm_interactive(s,user,input,output));}
    return sm_finish(s,reply);
}
fn sm_key(s,user,path,pass,pass_n,input,output) {
    if !sm_ready(s,user,input,output) {return 0;}
    let w=cr_alloc(128);if !w {return 0;}
    store64(s+56,st_deadline(s));
    if !ssh_key_load(path,pass,pass_n,w) || !crypto_ed25519_public(w,w+32) {
        cr_free(w,128);store64(s+56,0);return 0;
    }
    let sent=su_key_send(s,user,w,0,w+32,w+64);
    // Drop the seed before waiting on a server or a second factor.
    cr_free(w,128);
    if !sent {return sm_finish(s,0);}
    return sm_continue(s,user,su_login_reply(s),1,input,output);
}
fn ssh_auth_key_mfa(s,user,key,pass,pass_n) {
    return sm_key(s,user,key,pass,pass_n,-1,-1);
}
fn ssh_auth_key_mfa_fd(s,user,key,pass,pass_n,input,output) {
    return sn_fd(input) && sn_fd(output) && sm_key(s,user,key,pass,pass_n,input,output);
}

// Passwords supplied as bytes are borrowed. A prompted password is held
// only until the request is sent. Never request a password change.
fn sm_password_send(s,user,password,n,ask) {
    let local=0;
    if ask {
        local=cr_alloc(smp_limit());if !local {return 0;}
        n=smp_secret("SSH password: ",local,smp_limit(),load64(s+56));
        password=local;
    }
    let c=su_userauth(s,user,"password");
    let ok=n>=0 && sw_byte(c,0) && sw_string(c,password,n);
    cr_free(local,smp_limit());
    return sm_send(s,c,ok);
}
fn sm_password(s,user,password,n,ask,mfa,input,output) {
    if !sm_ready(s,user,input,output) || n>smp_limit() || !cr_span(password,n) {return 0;}
    store64(s+56,st_deadline(s));
    if !su_start(s) || !sm_password_send(s,user,password,n,ask) {return sm_finish(s,0);}
    return sm_continue(s,user,su_login_reply(s),mfa,input,output);
}
fn ssh_auth_password(s,user,password,n) {
    return sm_password(s,user,password,n,0,0,-1,-1);
}
fn ssh_auth_password_tty(s,user) {
    return sm_password(s,user,0,0,1,0,-1,-1);
}
fn ssh_auth_password_mfa(s,user,password,n) {
    return sm_password(s,user,password,n,0,1,-1,-1);
}
fn ssh_auth_password_mfa_tty(s,user) {
    return sm_password(s,user,0,0,1,1,-1,-1);
}
fn ssh_auth_password_mfa_fd(s,user,password,n,input,output) {
    return sn_fd(input) && sn_fd(output) && sm_password(s,user,password,n,0,1,input,output);
}
