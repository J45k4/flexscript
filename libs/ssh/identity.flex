// Native file identities for a resolved SSH configuration. This module
// is independent of argv and the environment. The caller verifies the
// signed host first. Only the CLI's agent path consults an agent.
import "config.flex";
import "mfa.flex";

fn scl_trusted(s) {return st_live(s) && su_allowed(load64(s+32),st_server(s),0);}
fn scl_identity_pass(s,block,pass,batch) {
    if block==8 {return 0;}
    if block!=16 || batch {return -1;}
    let n=smp_secret("Identity passphrase: ",pass,4096,st_deadline(s));
    if n<=0 {return -1;}
    return n;
}

// A .pub file contains one named key, optionally surrounded by comments
// or empty lines. Require matching text and wire names, then let the
// caller validate a user key or certificate. The per-line cap bounds
// the decoded key to 12288 bytes.
fn si_public_decode(p,end,out) {
    let q=shost_field_end(p,end);let alg=q-p;
    if alg<1 || alg>64 || !shk_key_id(p,alg) {return 0;}
    let base=shost_skip(q,end);
    let size=shost_field_end(base,end)-base;
    let n=crypto_unbase64(base,size,out,12288);
    if n<=4+alg || cr_load32be(out)!=alg || !crypto_equal(p,out+4,alg) {return 0;}
    return n;
}
fn si_public_line(data,n,out) {
    if !skey_size(n) {return 0;}
    let p=data;let end=p+n;let size=0;
    while p<end {
        let length=shost_line_size(p,end-p);if length<0 {return 0;}
        let q=p+length;
        p=shost_skip(p,q);
        if p<q && load8(p)!=35 {
            if size {return 0;}
            size=si_public_decode(p,q,out);
            if size<=0 {return 0;}
        }
        p=q;
        if p<end && load8(p)==13 {p=p+1;}
        if p<end {p=p+1;}
    }
    return size;
}
fn si_public_read(fd,w,out) {
    let uid=syscall(107,0,0,0,0,0,0);
    if syscall(5,fd,w,0,0,0,0) || !scfg_file_meta(w,uid) {return 0;}
    let n=load64(w+48);
    if !skey_size(n) || !shost_read(fd,w+288,n) || syscall(5,fd,w+144,0,0,0,0)
        || !scfg_file_meta(w+144,uid) || !shost_file_stable(w,n) {return 0;}
    return si_public_line(w+288,n,out);
}
fn si_public_file(path,out) {
    if !path {return 0;}
    let w=cr_alloc(288+65537);if !w {return 0;}
    let fd=syscall(2,path,0xa0900,0,0,0,0);
    let n=0;
    if fd>=0 {
        n=si_public_read(fd,w,out);
        if syscall(3,fd,0,0,0,0,0) {n=0;}
    }
    cr_free(w,288+65537);
    return n;
}
// Agent allowlists may name a .pub line. The default certificate is
// beside the corresponding private key, even for an explicit .pub path.
fn si_sibling(path,out,public) {
    let n=scfg_len(path,4096);if n<=0 {return 0;}
    if public && n>4 && crypto_equal(path+n-4,".pub",4) {n=n-4;}
    if n>4086 {return 0;}
    cr_copy(out,path,n);cr_copy(out+n,"-cert.pub",10);
    return out;
}

fn si_cert_matches(w,cert,n) {
    if !n || shk_user_cert_id(cert,n)!=load64(w+8)+4 {return 0;}
    let subject=si_subject(w);let size=shk_subject(cert,n,subject,2048);
    return shost_same(subject,size,load64(w+16),load64(w+24));
}
// Preserve IdentityFile order. For each file, try matching configured
// certificates in order, or one automatic sibling when none were set.
// The same validated ordinary key must verify the eventual signature.
fn si_select(s,c,path,public,w) {
    let user=ssh_config_user(c);let id=load64(w+8);
    let cert=si_certificate(w);
    let explicit=ssh_config_explicit_certificates(c);
    let file=0;
    if explicit {file=ssh_config_certificate(c,0);}
    else if path {file=si_sibling(path,si_pass(w),public);}
    let i=0;
    while file {
        if !sn_left(sn_now(),st_deadline(s)) {return -1;}
        let n=si_public_file(file,cert);
        if si_cert_matches(w,cert,n) {
            let selected=si_offer(s,user,id+4,cert,n,w);
            if selected {return selected;}
        }
        i=i+1;file=ssh_config_certificate(c,i);
    }
    return si_offer(s,user,id,load64(w+16),load64(w+24),w);
}
fn si_try(s,c,path,w) {
    let block=si_envelope(w,scl_identity_read(path,w));
    let batch=ssh_config_batch(c);
    if !block || (batch && block==16) {return 0;}
    let id=si_select(s,c,path,0,w);
    if id<=0 {return id;}
    let pass=si_pass(w);
    let length=scl_identity_pass(s,block,pass,batch);
    if length<0 || !si_load(w,pass,length) {return -1;}
    if !si_submit(s,ssh_config_user(c),w,id) {return -1;}
    return 1;
}
fn scl_identities(s,c,mfa) {
    if !scl_trusted(s) {return 0;}
    let user=ssh_config_user(c);
    if !su_ready(s,user,0) || !ssh_config_identity(c,0) || (mfa && ssh_config_batch(c)) {return 0;}
    store64(s+56,st_deadline(s));
    if !su_start(s) {return sm_finish(s,0);}
    let i=0;let sent=0;
    while !sent && ssh_config_identity(c,i) && sn_left(sn_now(),st_deadline(s)) {
        let w=cr_alloc(si_size());if !w {return sm_finish(s,0);}
        sent=si_try(s,c,ssh_config_identity(c,i),w);
        cr_free(w,si_size());
        i=i+1;
    }
    if sent!=1 {return sm_finish(s,0);}
    return sm_continue(s,user,su_login_reply(s),mfa,-1,-1);
}
fn ssh_auth_config(s,c) {return scl_identities(s,c,0);}
