// Test-only adapter for server12.py. The independent peer supplies a
// configuration and one or more connections over private framed pipes.
import "../../libs/tls/server-hello.flex";
import "../../libs/tls/server12.flex";

fn s12p_io(fd,p,n) {
    while n>0 {
        let k=syscall(fd,fd,p,n,0,0,0);
        if k>0 {p=p+k;n=n-k;}
        else if k!= -4 {return 0;}
    }
    return 1;
}
fn s12p_read(p,limit) {
    if !s12p_io(0,p,4) {return -1;}
    let n=cr_load32be(p);
    if n>limit || !s12p_io(0,p,n) {return -1;}
    return n;
}
fn s12p_send(p,n) {
    cr_store32be(p-4,n);
    return s12p_io(1,p-4,n+4);
}
fn s12p_zero(p,n) {
    let i=0;
    while i<n {
        if load64(p+i) {return 0;}
        i=i+8;
    }
    return 1;
}
fn s12p_drain(s,out,used) {
    let n=nts12_output_size(s);
    if !n {return used;}
    if used<0 || n>540672-used {return -1;}
    cr_copy(out+used,nts12_output(s),n);
    if !nts12_drain(s,n) {return -1;}
    return used+n;
}
fn s12p_reply(s,out,n) {
    if n<0 {return 0;}
    let p=out-1;
    let leaf=nts12_fingerprint(s);
    let flags=nts12_ready(s)+2*nts12_resumed(s)+4*nts12_peer_closed(s);
    if !nts12_ready(s) && (flags || leaf || nts12_data(s)) {return 0;}
    if leaf {
        p=p-32;n=n+32;
        flags=flags+8;
        cr_copy(p+1,leaf,32);
    }
    store8(p,flags);
    return s12p_send(p,n+1);
}
fn s12p_failure(s,out) {
    if !nts12_failed(s) || nts12_ready(s) || nts12_fingerprint(s) || nts12_resumed(s)
        || nts12_output(s) || nts12_data(s) || !s12p_zero(s+8,nt12_size()-8) {return 11;}
    store8(out,255);
    if !s12p_send(out,1) {return 12;}
    return 0;
}
fn s12p_exchange(s,p) {
    let out=p+524352;
    if !s || !nts12_output_size(s) || nts12_ready(s) || nts12_resumed(s)
        || nts12_fingerprint(s) || !s12p_reply(s,out,s12p_drain(s,out,0)) {return 5;}
    while !nts12_peer_closed(s) {
        let n=s12p_read(p,524288);
        if n<0 {return 6;}
        if !n {
            if nts12_eof(s) {return 7;}
            return s12p_failure(s,out);
        }
        let at=0;let sent=0;
        while at<n {
            let take=n-at;
            if at<128 {take=1;}
            let got=nts12_feed(s,p+at,take);
            if got<0 {return s12p_failure(s,out);}
            if !got || got>take {return 8;}
            at=at+got;
            let size=nts12_data_size(s);
            if size && (!nts12_write(s,nts12_data(s),size) || !nts12_consume(s,size)) {return 9;}
            if nts12_peer_closed(s) && (at!=n || !nts12_eof(s) || !nts12_close(s)
                || !s12p_zero(nt12_tx(s),128)) {return 10;}
            sent=s12p_drain(s,out,sent);
            if sent<0 {return 13;}
        }
        if !s12p_reply(s,out,sent) {return 14;}
    }
    return 0;
}
fn s12p_connection(c,now,p) {
    let h=nts_hello_new(c,now);
    if !h {return 3;}
    let n=s12p_read(p,65536);
    let code=4;
    if n>0 && nts_parse(h,p,n) && nts_version(h)==0x0303 {
        let s=nts12_new(h);
        code=s12p_exchange(s,p);
        nts12_free(s);
    }
    nts_hello_free(h);
    return code;
}
fn s12p_run(p) {
    if !s12p_io(0,p,11) {return 1;}
    let now=cr_load64be(p);
    let mode=load8(p+8);let count=load8(p+9);let high=load8(p+10);
    let cn=s12p_read(p,524288);
    let kn=s12p_read(p+524288,65536);
    let id=tls_identity_memory(p,cn,p+524288,kn);
    crypto_wipe(p+524288,kn);
    let cfg=tls_server_config(id);
    let trust=0;let code=2;
    if mode==2 {trust=tls_trust_der(p,s12p_read(p,524288));}
    if cfg && count && tls_server_versions(cfg,0x0303,0x0303+high)
        && (!mode || (mode==1 && tls_server_resumption(cfg,8,90))
            || (mode==2 && tls_server_client_auth(cfg,trust))) {
        code=0;
        while count && !code {
            code=s12p_connection(cfg,now,p);
            count=count-1;
        }
    }
    tls_server_config_free(cfg);tls_trust_free(trust);tls_identity_free(id);
    return code;
}
fn main() {
    let p=cr_alloc(524352+540672);
    if !p {return 1;}
    let code=s12p_run(p);
    cr_free(p,524352+540672);
    return code;
}
