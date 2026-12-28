// Optional, explicitly selected local agent. No environment lookup and
// no private-key decryption. Keep the requested agent key separate from
// a configured certificate that may wrap it on the SSH connection.
import "identity.flex";

fn sia_flags(id) {
    let sig=si_sig_id(id);
    if sig==3 {return 4;} // SSH_AGENT_RSA_SHA2_512
    if sig==4 {return 2;} // SSH_AGENT_RSA_SHA2_256
    if sig {return 0;}
    return -1;
}
fn sia_request_size(bn,n) {
    if bn<1 || bn>32768 || n<1 || n>65572 {return 0;}
    return 17+bn+n;
}
fn sia_response(p,n) {
    if !sa_reply_bound(13,n,1) || n==1 || load8(p)!=14 || cr_load32be(p+1)!=n-5 {return 0;}
    return n-5;
}
fn sia_request(path,m,buf,size,deadline,w,id,msg,n) {
    let p=buf+128;let c=sw_begin(buf,p,size);
    if !sw_word(c,size-4) || !sw_byte(c,13) || !sw_string(c,load64(w+96),load64(w+104))
        || !sw_string(c,msg,n) || !sw_word(c,sia_flags(id)) || sw_left(c)!=0 {return 0;}
    let length=sa_exchange_bound(path,m,buf,size,deadline,1);
    let sn=sia_response(p,length);
    if !sn || !sa_remaining(deadline,sa_now(buf)) {return 0;}
    cr_copy(si_signature(w)+32,p+5,sn);
    return sn;
}
fn sia_submit(s,user,path,m,w,id) {
    let req=si_signed_request(s,user,w,id);if !req {return 0;}
    let n=sw_size(req)+36;let msg=st_out(s)-36;
    let size=sia_request_size(load64(w+104),n);if !size {return 0;}
    let cap=size;if cap<2053 {cap=2053;}
    let buf=cr_alloc(128+cap);if !buf {return 0;}
    let left=sn_left(sn_now(),st_deadline(s));
    let deadline=sa_deadline(sa_now(buf),left);
    let sn=0;
    if deadline {sn=sia_request(path,m,buf,size,deadline,w,id,msg,n);}
    cr_free(buf,128+cap);
    // The local agent cannot substitute a key or a signature algorithm.
    return sn && si_send(s,req,w,id,sn);
}

// Validate the full agent response before offering even its first key.
// Borrow at most 16 supported key blobs. Unknown algorithms stay opaque
// after their name. Each selected key is validated before its offer.
fn sia_parse(c,p,n,views) {
    let count=sa_identity_count(p,n,0);if !count {return 0;}
    sw_begin(c,p+5,n-5);let kept=0;
    while count {
        let blob=sw_field(c);let bn=sw_length(c);
        if !blob || sa_key_kind(blob,bn)<0 || !sw_field(c) {return 0;}
        if kept<16 && bn<=32768 && shk_key_id(blob+4,cr_load32be(blob)) {
            store64(views+16*kept,blob);store64(views+16*kept+8,bn);
            kept=kept+1;
        }
        count=count-1;
    }
    if sw_left(c)!=0 {return 0;}
    return kept;
}
fn sia_list(path,m,buf,views,left) {
    let deadline=sa_deadline(sa_now(buf),left);if !deadline {return 0;}
    let p=buf+128;
    cr_store32be(p,1);store8(p+4,11);
    let n=sa_exchange(path,m,buf,5,deadline);
    return sia_parse(buf,p,n,views);
}
// An agent can hold a certificate without a separate ordinary key entry.
// In that case a configured CertificateFile must name this exact signed
// certificate. A different certificate for the same key is insufficient.
fn sia_cert_allowed(s,c,w,key,bn) {
    let file=ssh_config_certificate(c,0);
    if !file {return !ssh_config_explicit_certificates(c);}
    let cert=si_certificate(w);let i=0;
    while file {
        if !sn_left(sn_now(),st_deadline(s)) {return 0;}
        let n=si_public_file(file,cert);
        if shost_same(cert,n,key,bn) {return 1;}
        i=i+1;file=ssh_config_certificate(c,i);
    }
    return 0;
}
fn sia_choose(s,c,file,w,key,bn) {
    store64(w+96,key);store64(w+104,bn);
    let id=shk_plain_id(key,bn);
    if id {
        store64(w+8,id);store64(w+16,key);store64(w+24,bn);
        return si_select(s,c,file,1,w);
    }
    let cert=shk_user_cert_id(key,bn);if !cert {return 0;}
    // A directly listed certificate is already explicit.
    if !file && !sia_cert_allowed(s,c,w,key,bn) {return 0;}
    let subject=si_subject(w);let size=shk_subject(key,bn,subject,2048);
    if !size {return 0;}
    store64(w+8,cert-4);store64(w+16,subject);store64(w+24,size);
    return si_offer(s,ssh_config_user(c),cert,key,bn,w);
}
fn sia_discover(s,c,path,m,w) {
    let size=128+262144+256;
    let buf=cr_alloc(size);if !buf {return 0;}
    let views=buf+128+262144;
    let count=sia_list(path,m,buf,views,sn_left(sn_now(),st_deadline(s)));
    let i=0;let id=0;
    while !id && i<count && sn_left(sn_now(),st_deadline(s)) {
        id=sia_choose(s,c,0,w,load64(views+16*i),load64(views+16*i+8));
        i=i+1;
    }
    let sent=id>0 && sia_submit(s,ssh_config_user(c),path,m,w,id);
    cr_free(buf,size);
    return sent;
}
fn sia_restricted(explicit,only) {return explicit || only;}
// Explicit IdentityFile values are public-key files in agent mode.
// IdentitiesOnly without a list uses the .pub siblings of the discovered
// default identities. Never enumerate the agent in either case.
fn sia_allowlist(s,c,path,m,w) {
    let i=0;let id=0;let key=si_raw(w);
    while !id && ssh_config_identity(c,i) && sn_left(sn_now(),st_deadline(s)) {
        let file=ssh_config_identity(c,i);
        if !ssh_config_explicit_identities(c) {
            let tmp=si_pass(w);
            let n=scfg_append(tmp,4096,0,file);
            if scfg_append(tmp,4096,n,".pub")<0 {return 0;}
            file=tmp;
        }
        let bn=si_public_file(file,key);
        if bn {id=sia_choose(s,c,file,w,key,bn);}
        i=i+1;
    }
    return id>0 && sia_submit(s,ssh_config_user(c),path,m,w,id);
}
fn ssh_auth_config_agent(s,c,path) {
    if !scl_trusted(s) || !su_ready(s,ssh_config_user(c),0) {return 0;}
    let m=sa_path_size(path);if !m {return 0;}
    let restricted=sia_restricted(ssh_config_explicit_identities(c),ssh_config_identities_only(c));
    if restricted && !ssh_config_identity(c,0) {return 0;}
    let w=cr_alloc(si_size());if !w {return 0;}
    store64(s+56,st_deadline(s));
    let sent=0;
    if su_start(s) {
        if restricted {sent=sia_allowlist(s,c,path,m,w);}
        else {sent=sia_discover(s,c,path,m,w);}
    }
    cr_free(w,si_size());
    return sm_finish(s,sent && su_login_reply(s)==1);
}
