// End-to-end dispatcher tests with the original native server profile.
// The peer gets only the exchanged bytes. No shared traffic secrets.
import "../../tls.flex";
import "../../crypto/tests/fixtures/tls13.flex";

fn client_test_out(s,peer) {
    let n=tls_client_output_size(s);
    if !n || tls_client_drain(s,n+1) || tls_client_drain(s,-1) {return 0;}
    let i=0;
    while i<n {
        let take=1+(i%17);if take>n-i {take=n-i;}
        if crypto_tls13_feed(peer,tls_client_output(s),take)!=take || !tls_client_drain(s,take) {return 0;}
        i=i+take;
    }
    return !tls_client_output(s);
}
fn client_test_in(s,peer) {
    let n=crypto_tls13_output_size(peer);
    if !n {return 0;}
    let i=0;
    while i<n {
        let take=1+(i%23);if take>n-i {take=n-i;}
        if tls_client_feed(s,crypto_tls13_output(peer),take)!=take || !crypto_tls13_drain(peer,take) {return 0;}
        i=i+take;
    }
    return !crypto_tls13_output(peer);
}
// Change only the outer record boundaries. Neither the dummy compatibility
// record nor the new headers belong in the authenticated transcript.
fn client_test_fragments(s,peer,tmp) {
    let wire=crypto_tls13_output(peer);
    let n=crypto_tls13_output_size(peer);
    if n<=127 || load8(wire)!=22 || ct13_u16(wire+3)!=122 {return 1;}
    store8(tmp,20);ct13_put16(tmp+1,771);ct13_put16(tmp+3,1);store8(tmp+5,1);
    if tls_client_feed(s,tmp,6)!=6 {return 2;}
    store8(tmp,22);
    let i=0;
    while i<122 {
        store8(tmp+5,load8(wire+5+i));
        let j=0;
        while j<6 {
            if tls_client_feed(s,tmp+j,1)!=1 || tls_client_version(s) || tls_client_suite(s)
                || tls_client_alpn(s) || tls_client_ready(s) || tls_client_data(s) {return 3;}
            j=j+1;
        }
        i=i+1;
    }
    if !crypto_tls13_drain(peer,127) || !client_test_in(s,peer) {return 4;}
    return 0;
}
fn client_test_exchange(s,peer,tmp,suite) {
    if !s || !peer || tls_client_ready(s) || tls_client_failed(s) || tls_client_write(s,"x",1)
        || tls_client_key_update(s,0) || tls_client_close(s) || tls_client_feed(s,tmp,1) {return 10;}
    let n=tls_client_output_size(s);
    let p=tls_client_output(s);
    if n<9 || load8(p)!=22 || ct13_u16(p+1)!=771 || ct13_u16(p+3)!=n-5 || load8(p+5)!=1
        || ct13_u24(p+6)!=n-9 || !client_test_out(s,peer) {return 11;}
    let error=client_test_fragments(s,peer,tmp);if error {return error;}
    if !tls_client_ready(s) || tls_client_version(s)!=772 || tls_client_suite(s)!=suite
        || tls_client_alpn(s) || tls_client_write(s,"x",1) || !client_test_out(s,peer)
        || !crypto_tls13_ready(peer) || crypto_tls13_suite(peer)!=suite {return 12;}
    if tls_client_write(s,s,1) || tls_client_write(s,load64(s),1)
        || tls_client_write(s,tmp,16385) || tls_client_write(s,0,1) {return 13;}
    // A client update that requests a response creates backpressure twice.
    if !tls_client_key_update(s,1) || tls_client_key_update(s,0) || !client_test_out(s,peer)
        || !client_test_in(s,peer) || tls_client_output_size(s) {return 14;}
    if !crypto_tls13_key_update(peer,1) || !client_test_in(s,peer)
        || !client_test_out(s,peer) || crypto_tls13_output_size(peer) {return 15;}
    let i=0;
    while i<16384 {store8(tmp+i,i);i=i+1;}
    if !tls_client_write(s,tmp,16384) || !client_test_out(s,peer) || crypto_tls13_data_size(peer)!=16384
        || !crypto_equal(crypto_tls13_data(peer),tmp,16384) || !crypto_tls13_consume(peer,16384) {return 16;}
    // A single input slice holds two records. Leave the second in caller
    // storage while a partial consume keeps the first visible.
    if !crypto_tls13_write(peer,tmp,120) {return 17;}
    let k=crypto_tls13_output_size(peer);
    cr_copy(tmp+256,crypto_tls13_output(peer),k);
    if !crypto_tls13_drain(peer,k) || !crypto_tls13_write(peer,tmp+120,59) {return 18;}
    let second=crypto_tls13_output_size(peer);
    cr_copy(tmp+256+k,crypto_tls13_output(peer),second);
    if !crypto_tls13_drain(peer,second) || tls_client_feed(s,tmp+256,k+second)!=k || tls_client_data_size(s)!=120
        || !crypto_equal(tls_client_data(s),tmp,120) || tls_client_consume(s,121)
        || !tls_client_consume(s,33) || tls_client_data_size(s)!=87 || !crypto_equal(tls_client_data(s),tmp+33,87)
        || tls_client_feed(s,tmp+256+k,second)!=0 {return 19;}
    if !tls_client_consume(s,87) || tls_client_feed(s,tmp+256+k,second)!=second
        || tls_client_data_size(s)!=59 || !crypto_equal(tls_client_data(s),tmp+120,59)
        || !tls_client_consume(s,59) || tls_client_data(s) {return 20;}
    if !crypto_tls13_close(peer) || !client_test_in(s,peer) || !tls_client_peer_closed(s)
        || !tls_client_eof(s) || tls_client_write(s,"x",1) || !tls_client_close(s)
        || !client_test_out(s,peer) || !crypto_tls13_eof(peer) {return 21;}
    return 0;
}
fn client_test_reject(s,p,n) {
    if !s || !tls_client_drain(s,tls_client_output_size(s)) {return 0;}
    let bad=tls_client_feed(s,p,n);
    let result=bad== -1 && tls_client_failed(s) && !tls_client_ready(s)
        && !tls_client_output_size(s) && !tls_client_data_size(s) && !tls_client_version(s)
        && tls_client_feed(s,p,n)== -1 && !tls_client_eof(s) && !tls_client_close(s);
    tls_client_free(s);
    return result;
}
fn client_test_bad(t,p) {
    let s=tls_client_new("server.test",11,t,1800000000,0);
    if !s || tls_client_eof(s) || !tls_client_failed(s) {return 31;}
    tls_client_free(s);
    if !client_test_reject(tls_client_new("server.test",11,t,1800000000,0),0,1) {return 32;}
    // A suite absent from the offer must stop before engine selection.
    cr_fill(p,0,128);
    store8(p,22);ct13_put16(p+1,771);ct13_put16(p+3,44);
    store8(p+5,2);ct13_put24(p+6,40);ct13_put16(p+9,771);ct13_put16(p+44,0x1302);
    if !client_test_reject(tls_client_config("server.test",11,t,1,1,771,771,0,29),p,46) {return 33;}
    ct13_put16(p+44,0xc02b);
    if !client_test_reject(tls_client_config("server.test",11,t,1,1,771,772,0x1301,29),p,46) {return 34;}
    ct13_put16(p+44,0x002f);
    if !client_test_reject(tls_client_new("server.test",11,t,1,3),p,46) {return 35;}
    ct13_put16(p+1,770);
    if !client_test_reject(tls_client_new("server.test",11,t,1,3),p,5) {return 36;}
    store8(p,20);ct13_put16(p+1,771);ct13_put16(p+3,1);store8(p+5,1);cr_copy(p+6,p,6);
    if !client_test_reject(tls_client_new("server.test",11,t,1,3),p,12) {return 37;}
    return 0;
}
fn main() {
    let p=cr_alloc(16384);if !p {return 41;}
    let t=tls_trust_der(p,trace_root(p));if !t {return 42;}
    let result=client_test_bad(t,p);
    let i=0;
    while i<2 && !result {
        let suite=0x1301;let scheme=0x0403;let pin=suite;
        if i {suite=0x1303;scheme=0x0807;pin=0;}
        let s=tls_client_config("server.test",11,t,1800000000,3,771,772,pin,29);
        let peer=trace_server(p,scheme);
        result=client_test_exchange(s,peer,p,suite);
        tls_client_free(s);crypto_tls13_free(peer);
        i=i+1;
    }
    tls_trust_free(t);cr_free(p,16384);
    return result;
}
