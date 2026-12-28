// Command-line policy boundaries. Check the same helpers used by flexssh.
import "../cli.flex";

// Check every phase, role and failure state at the entrance to login.
requires readable_bytes(4096,40);
reads bytes(4096,40);
modifies nothing;
ensures result==(!load64(4120) && !load64(4104) && load64(4128)==2);
fn scl_prove_trust() {return scl_trusted(4096);}

// Neither the signed yet untrusted client nor a server can access CLI
// arguments, configuration, files, prompts or descriptors through login.
requires writable_bytes(4096,40);
reads bytes(4096,40);
modifies bytes(4104,8),bytes(4120,16);
ensures result==0;
fn scl_prove_login(w,c,jump) {
    store64(4104,0);store64(4120,0);store64(4128,1);
    let rejected=scl_login(w,4096,c,jump);
    store64(4104,1);store64(4128,2);
    return rejected|scl_login(w,4096,c,jump);
}

// Batch mode excludes password, keyboard-interactive, MFA and PIN input.
// A key-only caller can still decline an encrypted identity without a read.
ensures !result || (mode>=0 && mode<=7);
ensures !result || !batch || (!pin && (mode==0 || mode==5 || mode==7));
ensures !result || !pin || mode==5 || mode==6;
ensures batch || pin || result==(mode>=0 && mode<=7);
fn scl_prove_batch(mode,batch,pin) {return scl_auth_permitted(mode,batch,pin);}

requires block!=8;
reads nothing;
modifies nothing;
ensures result== -1;
fn scl_prove_batch_secret(s,block,pass) {return scl_identity_pass(s,block,pass,1);}

// Only a full, correctly echoed PK_OK authorizes a signature. A partial
// success, malformed reply or unexpected success cannot advance the loop.
ensures result>= -1 && result<=1;
ensures (result==1)==(kind==60 && match==1 && left==0);
ensures (result==0)==(kind==51 && !partial && offer>0 && left==0);
fn scl_prove_offer(kind,match,partial,offer,left) {
    return scl_offer_decision(kind,match,partial,offer,left);
}

// Check the complete packet length before comparing any echoed key.
// The type byte is separate from the two length-prefixed fields.
ensures result==((size==70 || (size>=108 && size<=420)) && n==size+1);
ensures !result || (n>=71 && n<=421);
fn scl_prove_echo_length(n,size) {return scl_echo_size(n,size);}

// A 71-byte PK_OK response echoes both length-prefixed fields. All
// possible response and offered bytes are independent in this model.
requires writable_bytes(4096,1100) && readable_bytes(8192,70);
reads bytes(4096,1100),bytes(8192,70);
modifies bytes(5024,32),bytes(5125,1);
ensures result==1 || result== -1;
ensures (result==1)==((forall i in 0..64: load8(5126+i)==load8(8192+i))
    && (forall i in 64..70: load8(5126+i)==load8(8192+i)));
fn scl_prove_ed_echo() {
    store8(st_in(4096),60);
    return scl_offer_reply(4096,71,8192,70);
}

requires writable_bytes(4096,1064);
reads bytes(4096,1064);
modifies bytes(5024,32),bytes(5125,1);
ensures result== -1;
fn scl_prove_bad_echo(key) {
    store8(st_in(4096),60);
    // The full decoder must reject both a missing and a trailing byte
    // without accessing the key or the rest of the reported message.
    let short=scl_offer_reply(4096,70,key,70);
    let long=scl_offer_reply(4096,72,key,70);
    assert short== -1 && long== -1;
    return scl_offer_reply(4096,108,key,108);
}

requires n<=0 || n>262144;
reads nothing;
modifies nothing;
ensures result== -1;
fn scl_prove_reply_length(s,n,key) {return scl_offer_reply(s,n,key,70);}

// An unsolicited USERAUTH_SUCCESS cannot stand in for an unsigned
// public-key response, even if it has exactly the right length for login.
requires writable_bytes(4096,1064);
reads bytes(4096,1064);
modifies bytes(5024,32),bytes(5125,1);
ensures result== -1;
fn scl_prove_early_success(pub) {
    store8(st_in(4096),52);
    return scl_offer_reply(4096,1,pub,70);
}

// A command contains at most 32768 bytes plus one terminator, including
// the separator before every argument except the first. Check arbitrary
// signed words, so wrapped sizes or a missing terminator cannot fit.
ensures result== -1 || (used>=0 && n>=0 && (more==0 || more==1));
ensures result== -1 || (result>=used && result>=n && result<=32768);
ensures result== -1 || (result==used+n+more && 5952+result<38736);
ensures used<0 || used>32768 || n<0 || n>32768 || more<0 || more>1
    || (result>=0)==(used+n+more<=32768);
fn scl_prove_join(used,n,more) {return scl_join_size(used,n,more);}

requires i>=0 && i<16;
ensures result>=1344 && result+32+256<=5952;
ensures result+288==1344+288*(i+1);
fn scl_prove_rule(i) {return scl_rule(0,i);}

requires mode>=0 && mode<=2;
ensures result==(mode==2 || (mode==0 && !command && tty));
ensures mode!=1 || !result;
fn scl_prove_pty(mode,command,tty) {return scl_pty(mode,command,tty);}

ensures result>=0 && result<=255;
ensures (status<0 || status>255) || result==status;
ensures (status>=0 && status<=255) || result==255;
fn scl_prove_status(status) {return scl_status(status);}

// A query, an existing socket, or a failed absence check can never cause
// a new login. Only an explicit nonpersistent master runs in foreground.
requires action>=0 && action<=6 && mode>=0 && mode<=2;
ensures result>=0 && result<=3;
ensures action<5 || result==1;
ensures mode!=0 || result==1;
ensures (result>=2)==(action<5 && mode!=0 && absent==1);
ensures (result==2)==(action==4 && mode!=0 && absent==1 && !persist);
ensures action>=5 || mode!=1 || absent==1 || !result;
ensures mode!=2 || action>=4 || absent==1 || result==1;
fn scl_prove_master(action,mode,persist,absent) {return scl_control_plan(action,mode,persist,absent);}
