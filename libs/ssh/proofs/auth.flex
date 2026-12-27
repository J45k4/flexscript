import "../auth.flex";

// The concrete trust and authentication transitions. Quantify over every
// initial role, phase, failure state, and caller-supplied result word.
requires s>0 && s<=0x7fffffffffffffff-40 && writable_bytes(s,40);
reads bytes(s,40);
modifies bytes(s+32,8);
ensures result==(old(load64(s+32))==1 && load64(s+8)==0 && load64(s+24)==0 && match==1);
ensures result || load64(s+32)==old(load64(s+32));
ensures !result || load64(s+32)==2;
fn su_prove_trust(s,match) {return st_mark_trusted(s,match);}

ensures result==((!accepting && server==0 && phase==2) || (accepting && server==1 && phase==1));
fn su_prove_auth_role(phase,server,accepting) {return su_allowed(phase,server,accepting);}

// Model the live client state returned by ssh_connect before host trust.
// Only the header has memory permissions. None of the three public calls
// can require access to a username, seed, path, passphrase or agent key.
requires writable_bytes(4096,40);
reads bytes(4096,40);
modifies bytes(4104,8),bytes(4120,16);
ensures result==0 && load64(4128)==1 && !load64(4104) && !load64(4120);
fn su_prove_no_credentials(user,key,path,pass,n) {
    store64(4104,0);store64(4120,0);store64(4128,1);
    let seed=ssh_auth_seed(4096,user,key);
    let file=ssh_auth_key(4096,user,path,pass,n);
    let agent=ssh_auth_agent(4096,user,path,key);
    return seed|file|agent;
}

// For every client phase, the server login entry point rejects the call.
requires writable_bytes(4096,40);
reads bytes(4096,40);
modifies bytes(4104,8);
ensures result==0 && !load64(4104);
fn su_prove_server_gate(user,pub) {
    store64(4104,0);
    return ssh_server_auth(4096,user,pub);
}

requires s>0 && s<=0x7fffffffffffffff-40 && writable_bytes(s,40);
reads bytes(s,40);
modifies bytes(s+32,8);
ensures result==(load64(s+24)==0 && ok==1 &&
    ((load64(s+8)==0 && old(load64(s+32))==2) || (load64(s+8)==1 && old(load64(s+32))==1)));
ensures result || load64(s+32)==old(load64(s+32));
ensures !result || load64(s+32)==3;
fn su_prove_complete(s,ok) {return su_complete(s,ok);}

// A success from the verifier is necessary but on its own insufficient.
// Unsigned queries can never authenticate. Invalid flags are rejected.
ensures (result==2)==(user && method && key && signed==1 && verified==1);
ensures (result==1)==(user && method && key && signed==0);
ensures result>=0 && result<=2;
fn su_prove_authorize(user,method,key,signed,verified) {
    return su_authorize(user,method,key,signed,verified);
}

requires writable_bytes(4096,36) && readable_bytes(8192,32);
reads bytes(4096,36),bytes(8192,32);
modifies bytes(4096,36);
ensures result==4096 && load8(4096)==0 && load8(4097)==0 && load8(4098)==0 && load8(4099)==32;
ensures forall k in 0..32: load8(4100+k)==old(load8(8192+k));
fn su_prove_prefix() {return su_prefix(4132,8192);}
