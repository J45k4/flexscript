// Test-only pipe adapter for server13.py. One config can accept several
// connections, which lets the independent peer retain an SSLSession.
import "../../libs/tls/server-hello.flex";
import "../../libs/tls/server13.flex";

fn s13p_io(fd,p,n) {
    while n>0 {
        let k=syscall(fd,fd,p,n,0,0,0);
        if k>0 {p=p+k;n=n-k;}
        else if k!= -4 {return 0;}
    }
    return 1;
}
fn s13p_receive(p,limit) {
    if !s13p_io(0,p,4) {return 0;}
    let n=cr_load32be(p);
    if n>limit || !s13p_io(0,p,n) {return 0;}
    return n;
}
fn s13p_send(q,p,n) {
    cr_store32be(q,n);
    return s13p_io(1,q,4) && s13p_io(1,p,n);
}
fn s13p_flush(s,q) {
    let n=nts13_output_size(s);
    return s13p_send(q,nts13_output(s),n) && nts13_drain(s,n);
}
fn s13p_input(s,p) {
    let n=s13p_receive(p,524288);
    return n && nts13_feed(s,p,n)==n;
}
fn s13p_result(s,h,p) {
    ct13_put16(p,nts_suite(h));ct13_put16(p+2,nts_group(h));ct13_put16(p+4,nts_scheme(h));
    store8(p+6,nts_alpn(h));store8(p+7,nts13_resumed(s));store8(p+8,nts_sid_size(h));
    let leaf=nts13_fingerprint(s);
    if !leaf {return 9;}
    cr_copy(p+9,leaf,32);
    return 41;
}
fn s13p_exchange(s,h,p,used,n) {
    let q=p+524288;
    if !s || nts13_resumed(s) || nts13_ready(s) || nts13_fingerprint(s) {return 5;}
    if !s13p_flush(s,q) || nts13_feed(s,p+used,n-used)!=n-used {return 6;}
    if !s13p_input(s,p) {
        // Only a terminal protocol rejection has this exit status.
        if nts13_failed(s) && !nts13_ready(s) && !nts13_fingerprint(s)
            && !nts13_output(s) && !nts13_data(s) {return 17;}
        return 7;
    }
    if !nts13_ready(s) || !s13p_send(q,p,s13p_result(s,h,p)) || !s13p_flush(s,q) {return 8;}
    let oldkey=q+8;
    let d=nt13_width(s);
    cr_copy(oldkey,nt13_secret(ct13_rx(s)),d);
    if !nts13_key_update(s,1) || !s13p_flush(s,q) || !nts13_write(s,"hello",5) ||
        !s13p_flush(s,q) || !s13p_input(s,p) {return 9;}
    if crypto_equal(oldkey,nt13_secret(ct13_rx(s)),d) {return 10;}
    crypto_wipe(oldkey,d);
    let len=nts13_data_size(s);
    if !len || !nts13_write(s,nts13_data(s),len) || !nts13_consume(s,len) ||
        !s13p_flush(s,q) {return 11;}
    if !s13p_input(s,p) || !nts13_peer_closed(s) || !nts13_eof(s) ||
        !nts13_close(s) || !s13p_flush(s,q) {return 12;}
    return 0;
}
fn s13p_connection(c,now,p) {
    let h=nts_hello_new(c,now);
    if !h {return 3;}
    let n=s13p_receive(p,524288);
    let used=nts_collect(h,p,n);
    let code=4;
    if used>0 && nts_complete(h) && nts_negotiate(h) {
        let s=nts13_new(h);
        code=s13p_exchange(s,h,p,used,n);
        nts13_free(s);
    }
    nts_hello_free(h);
    return code;
}
fn s13p_run(p) {
    if !s13p_io(0,p,10) {return 1;}
    let now=cr_load64be(p);
    let mode=load8(p+8);
    let count=load8(p+9);
    let cn=s13p_receive(p,524288);
    let kn=s13p_receive(p+524288,65536);
    let id=tls_identity_memory(p,cn,p+524288,kn);
    crypto_wipe(p+524288,kn);
    let c=tls_server_config(id);
    let t=0;
    let code=2;
    if mode==2 {t=tls_trust_der(p,s13p_receive(p,524288));}
    if count && tls_server_versions(c,0x0304,0x0304) && (!mode ||
        (mode==1 && tls_server_resumption(c,4,3600)) || (mode==2 && tls_server_client_auth(c,t))) {
        code=0;
        while count && !code {
            code=s13p_connection(c,now,p);
            count=count-1;
        }
    }
    tls_server_config_free(c);
    tls_trust_free(t);
    tls_identity_free(id);
    return code;
}
fn main() {
    let p=cr_alloc(589824);
    if !p {return 1;}
    let code=s13p_run(p);
    cr_free(p,589824);
    return code;
}
