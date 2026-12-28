// Standalone native peers. The disposable server.test fixtures have a
// deliberately public P-256 signing scalar, bytes 1..32. Never deploy them.
import "../server12.flex";
import "../server-hello.flex";
import "../../crypto/tests/fixtures/tls13.flex";

fn ts12_identity(p) {
    let cn=trace_ec(p);
    let key=p+1024;
    if crypto_unhex("30310201010420",14,key,7)!=7 {return 0;}
    trace_private(key+7);
    if crypto_unhex("a00a06082a8648ce3d030107",24,key+39,12)!=12 {return 0;}
    return tls_identity_memory(p,cn,key,51);
}
fn ts12_zero(p,n) {
    while n>=8 {
        if load64(p) {return 0;}
        p=p+8;n=n-8;
    }
    while n>0 {
        if load8(p) {return 0;}
        p=p+1;n=n-1;
    }
    return 1;
}
fn ts12_dead(s) {
    return nts12_failed(s) && !nts12_ready(s) && !nts12_resumed(s) && !nts12_fingerprint(s)
        && !nts12_output(s) && !nts12_data(s) && !nts12_eof(s) && !nts12_peer_closed(s)
        && !nts12_write(s,"x",1) && !nts12_close(s) && !nts12_drain(s,0)
        && nts12_feed(s,0,0)== -1 && ts12_zero(s+8,nt12_size()-8);
}

// Stress the shared reassembly/output region with the largest allowed
// Certificate. The synthetic bytes exercise vector framing only.
fn ts12_large(s,p) {
    let bytes=nts12_archive(s)+262144;
    let m=nts12_archive(s);
    let i=0;
    while i<262134 {store8(bytes+i,i);i=i+1;}
    store64(p,bytes);store64(p+8,262135);
    if nts12_certificate(m,p,1) || nts12_certificate(m,p,0) || nts12_certificate(m,p,17) {return 1;}
    store64(p+8,262134);
    if nts12_certificate(m,p,1)!=262144 || nt12_u24(m+1)!=262140 || nt12_u24(m+4)!=262137
        || nt12_u24(m+7)!=262134 || !crypto_equal(bytes,m+10,262134) {return 2;}
    if !nts12_queue(s,m,262144) || nts12_queue(s,m,1) || nts12_output_size(s)!=262224 {return 3;}
    i=0;
    while i<16 {
        let q=nts12_output(s);
        if load8(q)!=22 || nt12_u16(q+1)!=0x0303 || nt12_u16(q+3)!=16384
            || !crypto_equal(q+5,m+i*16384,16384) || !nts12_drain(s,5)
            || nts12_output(s)!=q+5 || !nts12_drain(s,16384) {return 4;}
        i=i+1;
    }
    if nts12_output(s) || nts12_queue(s,m,270337) || !nts12_queue(s,m,270336)
        || nts12_output_size(s)!=270421 || !nts12_drain(s,270421) {return 5;}
    return 0;
}
// Force P-256 by replacing the first advertised group in the single-suite
// client's offer. Keep the client's own transcript identical to the wire.
fn ts12_p256(cl) {
    let p=nt_hello_bytes(cl)+79;
    let end=nt_hello_bytes(cl)+nt_hello_size(cl);
    while p+4<=end {
        if nt12_u16(p)==10 {
            if p+10>end || nt12_u16(p+6)!=29 || nt12_u16(p+8)!=23 {return 0;}
            nt12_put16(p+6,24);
            return 1;
        }
        p=p+4+nt12_u16(p+2);
    }
    return 0;
}
fn ts12_send(s,c) {
    let n=nts12_output_size(s);
    if n<6 || nts12_drain(s,-1) || nts12_drain(s,n+1) || nts12_feed(s,"x",1) {return 0;}
    let p=nts12_output(s);
    if nt12_feed(c,p,3)!=3 || !nts12_drain(s,3) || nts12_output(s)!=p+3
        || nts12_output_size(s)!=n-3 || nt12_feed(c,p+3,n-3)!=n-3
        || !nts12_drain(s,n-3) || nts12_output(s) {return 0;}
    return 1;
}

// Clone just the live header, traffic and transcript before CCS. Alter the
// two Finished inputs independently, including a valid tag with a wrong
// expected last octet, and check erasure through the end of the allocation.
fn ts12_reject(tmp,s,wire,n) {
    let mode=0;
    while mode<8 {
        cr_copy(tmp,s,4096);
        store64(tmp+nt12_size()-8,0x76543210);
        let pos= -1;
        if mode==0 {pos=5;}                  // CCS != 1
        if mode==1 {pos=1;}                  // wrong record version
        if mode==2 {pos=n-1;}                // tag
        if mode==3 {pos=6;}                  // wrong protected content type
        if mode==4 {store8(nt12_expected(tmp)+11,load8(nt12_expected(tmp)+11)^1);}
        if mode==5 {store64(tmp+56,1);}       // CCS interrupts a handshake
        if pos>=0 {store8(wire+pos,load8(wire+pos)^1);}
        let ok=0;
        if mode==6 {ok=nts12_feed(tmp,wire,n-1)==n-1 && !nts12_eof(tmp);}
        else if mode==7 {ok=nts12_feed(tmp,nt12_clear(tmp),1)== -1;}
        else {ok=nts12_feed(tmp,wire,n)== -1;}
        if pos>=0 {store8(wire+pos,load8(wire+pos)^1);}
        if !ok || !ts12_dead(tmp) {return 0;}
        mode=mode+1;
    }
    return 1;
}
fn ts12_client_flight(s,c,tmp,p) {
    if nts12_ready(s) || nts12_close(s) || nts12_write(s,p,1) || nts12_resumed(s)
        || nts12_fingerprint(s) || !ts12_send(s,c) {return 10;}
    let wire=nt12_output(c);
    let total=nt12_output_size(c);
    if !wire || total<80 {return 11;}
    let size=nt12_u16(wire+3);
    // Fragment the CKE header, then deliver every transport byte alone.
    nt12_record_header(p,22,2);cr_copy(p+5,wire+5,2);
    nt12_record_header(p+7,22,size-2);cr_copy(p+12,wire+7,size-2);
    let i=0;
    while i<10+size {
        if nts12_feed(s,p+i,1)!=1 || nts12_ready(s) || nts12_output(s) {return 12;}
        i=i+1;
    }
    wire=wire+5+size;
    let n=total-5-size;
    if load64(s)!=6 || !ts12_zero(nts12_secret(s),32) || !ts12_zero(nt12_work(s),32)
        || !ts12_zero(nt12_schedule(s),256) || !ts12_reject(tmp,s,wire,n) {return 13;}
    i=0;
    while i<n {
        if nts12_ready(s) || nts12_fingerprint(s) || nts12_feed(s,wire+i,1)!=1 {return 14;}
        i=i+1;
    }
    if !nt12_drain(c,total) || !nts12_ready(s) || nts12_resumed(s) || nts12_fingerprint(s)
        || !ts12_zero(nt12_work(s),2560) || !ts12_zero(nt12_expected(s),16)
        || !ts12_zero(nt12_clear(s),16) || !ts12_zero(nt12_msg(s),16)
        || nts12_write(s,p,1) || !ts12_send(s,c) || !nt12_ready(c) {return 15;}
    return 0;
}
fn ts12_data(s,c,tmp,p) {
    cr_fill(p,0xab,16384);
    if !nt12_write(c,p,16384) {return 16;}
    let wire=nt12_output(c);let n=nt12_output_size(c);
    if nts12_feed(s,wire,n)!=n || nts12_data_size(s)!=16384
        || !crypto_equal(nts12_data(s),p,16384) || nts12_feed(s,wire,n)
        || nts12_consume(s,-1) || nts12_consume(s,16385) {return 17;}
    let data=nts12_data(s);
    if nts12_write(s,data+1,1) || nts12_write(s,p,16385) || nts12_write(s,p,0)
        || !nts12_consume(s,7) || !ts12_zero(data,7) || nts12_data(s)!=data+7 {return 18;}
    // Replayed application record and abrupt transport EOF are terminal.
    cr_copy(tmp,s,4096);
    if !nts12_consume(tmp,16377) || nts12_feed(tmp,wire,n)!= -1 || !ts12_dead(tmp)
        || !nt12_drain(c,n) {return 19;}
    if !nts12_write(s,nts12_data(s),16377) || !nts12_consume(s,16377)
        || !ts12_zero(data,16384) || !ts12_send(s,c) || nt12_data_size(c)!=16377
        || !crypto_equal(nt12_data(c),p,16377) || !nt12_consume(c,16377) {return 25;}
    cr_copy(tmp,s,4096);
    if nts12_eof(tmp) || !ts12_dead(tmp) {return 20;}
    // At the per-key ceiling only the final close slot remains.
    store64(nt12_tx(s),16777215);store64(nt12_rx(c),16777215);
    if nts12_write(s,p,1) || !nt12_close(c) {return 21;}
    n=nt12_output_size(c);
    if nts12_feed(s,nt12_output(c),n)!=n || !nt12_drain(c,n) || !nts12_peer_closed(s)
        || !nts12_eof(s) || !ts12_zero(nt12_rx(s),64) || nts12_feed(s,p,1)
        || !nts12_close(s) || !ts12_zero(nt12_tx(s),64) || !ts12_send(s,c)
        || !nt12_peer_closed(c) || !nt12_eof(c) || nts12_close(s) {return 22;}
    return 0;
}

fn ts12_pair(cfg,t,suite,group,tmp,p) {
    let cl=nt_hello_new("server.test",11,t,1800000000,3,771,771,suite,group);
    let h=nts_hello_new(cfg,1800000000);
    if !cl || !h || (group==23 && !ts12_p256(cl)) || !nts_parse(h,nt_hello_bytes(cl),nt_hello_size(cl))
        || nts_group(h)!=group || nts_scheme(h)!=0x0403 || nts_suite(h)!=suite {return 23;}
    let s=nts12_new(h);
    let c=nt12_new(cl);
    if !s || !c || cr_load64be(nt12_random(s)+24)!=0x444f574e47524401 {return 24;}
    let code=ts12_client_flight(s,c,tmp,p);
    if !code {code=ts12_data(s,c,tmp,p);}
    nt12_free(c);nts12_free(s);nt_hello_free(cl);nts_hello_free(h);
    return code;
}

fn main() {
    let p=cr_alloc(16384);
    let tmp=cr_alloc(nt12_size());
    if !p || !tmp {return 30;}
    let id=ts12_identity(p);
    let t=tls_trust_der(p,trace_root(p));
    let cfg=tls_server_config(id);
    if !id || !cfg || !t || nts12_new(0) || !nts12_failed(0) || !tls_server_resumption(cfg,8,90) {return 31;}
    let code=ts12_large(tmp,p);
    if !code {code=ts12_pair(cfg,t,0xc02b,29,tmp,p);}
    if !code {code=ts12_pair(cfg,t,0xc02c,23,tmp,p);}
    if !code {code=ts12_pair(cfg,t,0xcca9,29,tmp,p);}
    tls_server_config_free(cfg);tls_trust_free(t);tls_identity_free(id);
    nts12_free(tmp);cr_free(p,16384);
    return code;
}
