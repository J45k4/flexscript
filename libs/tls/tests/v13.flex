// Standalone native TLS 1.3 tests. The credentials in these tests are
// deliberately public fixtures. Never install the fixture CA.
import "../v13.flex";
import "../../crypto/tests/fixtures/tls13.flex";

// Begin offline vectors from tests/https/v13-reference.py
fn v13_kat_retry(p) {
    return crypto_unhex("160303005c020000580303cf21ad74e59a6111be1d8c021e65b891c2a211167abb8c5e079e09e2c8a8339c20202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f1302000010002b00020304002c000600040017ff90",194,p,97);
}
fn v13_kat_retry_hash(p) {
    return crypto_unhex("a9d92af4e83e7a723d3fb6e62ed3e16bd156913a47b92bf0ba70a77be6dffee5bae95dae57a007d6b09e5f274252805c",96,p,48);
}
fn v13_kat_hello(p) {
    return crypto_unhex("16030300020200160303009900970303606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f20202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f130200004f002b00020304003300450017004104261efbd3550cf068ef013ed7366ba32f5d6fe557b4b2abce8ade58cba168a55e1788a0b29a56a6abec4084c0c96bd3dcbca6b507f35dbea9e985708479d8bdc9140303000101",342,p,171);
}
fn v13_kat_handshake_keys(p) {
    return crypto_unhex("937852477bd5c64d49f199bd046fefe09b6fb889e6e0523f3ada961de666cf29e01dad3f167b7bcd2c4436f785c4fab4a909367174f161603c8c99543096e64005a0cad54ebe2f763e7b5fcb67fd136a1f88f268c733055e63071b034ca8373c",192,p,96);
}
fn v13_kat_certificates(p) {
    return crypto_unhex("170303001c828a2b00a69e29b48df693a1ea66a26b17fa62ae1db71797abdb991817030300434554f7386d58b8a18487bcceb1f42eaecb724330fbc4d0e135a053721899e9626a896eb02aa524f195b8f219fee5e5483fa9f280d766dd2000a2ef3e6304925dc54d2e17030301b3c7bd49bd98221fc04b2c43b5cd92efae1cf09fc197d6a87a7656485d08931e047c1f521219243a7e089c73b8a0a77f85749cd92af7563d78caa801059811bb69fdabce67878ae369b6fa85d192f340cd2bac4418c9a2f289b1de1076861ca1d9f53b3164e7a27f69a75ffe52176060bb76b592467246a85e4da7c96b2bdfaed874bd8b083878e70ba7ca9c97b82ba73f7019870283a93e4937fef296e1467ea9e58b2b56e8990260064286d203622df6065a3a8741608165b66fce012a0b807c3ba0e40bd5a19178fe719ac28b6bbb1790ef34b90ad2bbad3f6e20ed09a15808cd0a995fb3c60f4bc37cf5c0250cd6a5898ca173d5817f4d631d3933d86fbf47eeb86cd5d71c02ab28d0a936d7ac8ccd67aa8e4f39af4712887d33ad6c055daf4a5c748e489eb6fd0198f46f828b6cea3b1f68899b895d1a916781d59e4f68307e223759d062be082080c77fc138189f08a8b9ac69be06858580a75e82318c7167b0b5ff2dad67b2826bb06adfbe09c15473963345c36ba566904b0b20c3be6ef86e04261aba4867666341bb37a65eef7e0b1be0be954223837070dfde71d1462eb61b01e13a503937f70169907690ed0c8f76",1090,p,545);
}
fn v13_kat_bad_signature(p) {
    return crypto_unhex("17030300592a2e2385f7b92d6f0322df89652e590349e283c9dd6594cd67bec8444d52c2779d6d38ba5079dad86721a5b02e60d9d84ed3de3e147fe83c485d6e9fb0f1f6ab2b5ffec49d60f60c2268755824bb14a2d07f69563bae72e577",188,p,94);
}
fn v13_kat_bad_finished(p) {
    return crypto_unhex("170303008d2a2e2385f7b92d6f0322df89652e590349e283c9dd6594cd67bec8444d52c2779d6d38ba5079dad86721a5b02e60d9d84ed3de3e147fe83c485d6e9fb0f1f6ab2b5ffec49d60f60d20f645d4cd0dc5b3180f662e637edfeb47d8802adf7386b8aa537128ecf0659daca690dfce1cbd7ff92c78e3a49cf2701451295ccdcc2da15547717436bdd62933f0f02d50",292,p,146);
}
fn v13_kat_verified(p) {
    return crypto_unhex("170303008d2a2e2385f7b92d6f0322df89652e590349e283c9dd6594cd67bec8444d52c2779d6d38ba5079dad86721a5b02e60d9d84ed3de3e147fe83c485d6e9fb0f1f6ab2b5ffec49d60f60d20f645d4cd0dc5b3180f662e637edfeb47d8802adf7386b8aa537128ecf0659daca690dfce1cbd7ff92c78e3a49cf2701451295dcde184fcebfc1f269d8478fdd5f3eca62a",292,p,146);
}
fn v13_kat_client_finished(p) {
    return crypto_unhex("170303004d75e9f22c9c93c1465dd41d8ee32224ea91369f2a7cf6a6e325778324e777a2c2d5f7e8c2dda64493484fe0737cd2c61de03521d8190f3c0647496901cab0d036471d253b1d6b5c1247daba5733",164,p,82);
}
fn v13_kat_update(p) {
    return crypto_unhex("17030300122411b75632bf2980705e541828bc8bce644e1703030035f2e16fafef80f091064572e5e95ed7d1160aa47d8fd768289a5a59e2835f520128534dd62422e6b48782f326b275055acc9a4a6797",162,p,81);
}
fn v13_kat_response(p) {
    return crypto_unhex("1703030016abd7223f73511192488aac85e2f4d72edb85d859a002",54,p,27);
}
fn v13_kat_application(p) {
    return crypto_unhex("170303004039249452e43b7d2c0b54c946c38aaec013cc127745c0473bb73525cc14933621264e6e722702d4ceb155f20ce9bc246411409565c5d8ddf20828309452a9dc0d",138,p,69);
}
fn v13_kat_echo(p) {
    return crypto_unhex("170303001b5cc7a3e4b08bc79a0cdeb07f597681d374faece33486cc9e24a522",64,p,32);
}
fn v13_kat_peer_close(p) {
    return crypto_unhex("170303001393a45a704654b02776b25701e1d6a2ec266baf",48,p,24);
}
fn v13_kat_local_close(p) {
    return crypto_unhex("17030300139980b4e6b26bc22baedb522d2ee2ac7655c0b3",48,p,24);
}
fn v13_kat_p521_root(p) {
    return crypto_unhex("3082014a3081fda003020102020101300506032b6570301b3119301706035504030c10502d3532312066697874757265204341301e170d3235303130313030303030305a170d3335303130313030303030305a301b3119301706035504030c10502d3532312066697874757265204341302a300506032b6570032100cd14b37f956e953194ff7fb73b3d81dcc561d61a7538094b7c3e1a643ee5f3aaa366306430120603551d130101ff040830060101ff020100300e0603551d0f0101ff040403020106301d0603551d0e0416041440d465d942127cbee7196796b23ea6031e8051e0301f0603551d2304183016801440d465d942127cbee7196796b23ea6031e8051e0300506032b6570034100e4544b2ed77466dd7d25c2ca24a5d4a5ffb22e11e39891852a0a5e6e9ef36d3e1f13ae0fd02eda2c9ab69b0d1f567fad10c786919e5af784d7d0207e3f8a7c01",668,p,334);
}
fn v13_kat_p521_flight(p) {
    return crypto_unhex("160303009b020000970303606162636465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f20202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f130200004f002b00020304003300450017004104261efbd3550cf068ef013ed7366ba32f5d6fe557b4b2abce8ade58cba168a55e1788a0b29a56a6abec4084c0c96bd3dcbca6b507f35dbea9e985708479d8bdc917030302e1877ea1d8ca3bc643070e63e92f35da08b26ce53b044bf9a5336cfc4cac2e7584ec2dbf4e34c15d616464121b71442c522a3f1c759cd47b3ce6c4e8be2c9cacc367841f348e3b55017207cf2758bd6cc44846d681d1963f1ec19d10e83581650ffb18ebe27cbf4442298dac0f60efd4b8659a17fe91acf0cccceb58c00dcae1591c9c57caf5ac1452d4bfb448adc32e518d019524b4ffee81dfbc65a3b19590d4564ecaa5433e5cd347b0d9b94496cb6a9b538325e72c1a13be3602c7330a1d27c26a8be48b2ecc7bb842590d0713f0442f2d0b88b32f28770f79ede734993e8a0335738e2aab39666314c84e064c01466340ecb57a2d588eebe4f86d8f989e143570c79eff8ee1ac45c038fd7b6ff1a08c60a608c2918f8b3bf82f25b9522c020378918e4f35df0535455bcad69b1ad2d459c5e505180a6219ac4639c90e6a13c8c7bd0c80b6e251458ab95b1a4557aab3e4873fb976c2fc85f943f5048f79afd8f7a96ce61cf679a682bfe2ed857e0d776676d4e87876fc652c5aafd6b9bcb6d82d91feca355eb218a9ec71f73fd1e78b3fda0e5fa32de708152c74575a226f800bbc84e9e6cd13db873052676208fa19c4f6ff83d5be252d2bbafca9356236d14362f6eaadbb145af0809ed0b3af32b3be380c103d943e36fe5e2062986c7608ca3a31156b0f22fbcb98dd3a61843c6e8a695e79c2a0220f9591d1bda4c8d92ad4a29501cbb0bad5088441b0b9114bbdc4d745699132bd9507efdc20491a62bb176c5863a44a7769441b1db451f6ba5441aa4a3476364422804466a3df822a4ac11d824bcf53a5db20262b537e0da4ae4438dd58ff1f067ae1189ac89ef08fb6d8e73cf98be67dbe0af99505806398e67360c5fd11f080828ae504269a9a36b2dbf4033b478df04cb5a60a83c9ac212dbea64c4910294d8b89f6ee59d6afada0e779320e66a97c80c2cede4bdd16262da42c3942fb0691370642ced0b0827a26819b00635e4d80ff1913955c14069b0a3727755507ceefa03f452ce6bb35eae5",1804,p,902);
}
fn v13_kat_p521_finished(p) {
    return crypto_unhex("17030300458e1baff731ce9ef325f2058e4f223c6475b04858ba43f58cf846311814691552e6c1a6f79b6ae160f5ad120a5b1d9c3e86522010e48e3a46cde6816bb418c1439ed020b6ff",148,p,74);
}
// End offline vectors

fn v13_zero(p,n) {
    let i=0;
    while n-i>=8 {
        if load64(p+i) {return 0;}
        i=i+8;
    }
    while i<n {
        if load8(p+i) {return 0;}
        i=i+1;
    }
    return 1;
}
fn v13_failed(s,h) {
    return nt13_failed(s) && !nt13_ready(s) && !nt13_suite(s) && !nt13_alpn(s) &&
        !nt13_data(s) && !nt13_output(s) && nt13_feed(s,0,0)== -1 &&
        !nt13_write(s,"x",1) && !nt13_close(s) && !nt13_eof(s) &&
        (!h || v13_zero(nt_hello_secret(h),32)) && v13_zero(s+8,ct13_size()-8);
}
fn v13_reject(s,h,p,n) {
    return nt13_feed(s,p,n)== -1 && v13_failed(s,h);
}
fn v13_fragments(s,p,n) {
    let i=0;
    while i<n {
        let k=1+(i%13);
        if k>n-i {k=n-i;}
        if nt13_feed(s,p+i,k)!=k {return 0;}
        i=i+k;
    }
    return i==n && n>0;
}
fn v13_output(s,p,n) {
    return n>1 && nt13_output_size(s)==n && crypto_equal(nt13_output(s),p,n) &&
        !nt13_drain(s,n+1) && !nt13_drain(s,-1) && !nt13_feed(s,p,n) &&
        nt13_drain(s,1) && nt13_output_size(s)==n-1 && crypto_equal(nt13_output(s),p+1,n-1) &&
        nt13_drain(s,n-1) && !nt13_output(s);
}

// Pin the disposable ClientHello inputs so each stage can be compared
// byte for byte with the independently encoded Python reference.
fn v13_fixed_hello(trust) {
    let h=nt_hello_new("server.test",11,trust,1800000000,3,0x0304,0x0304,0x1302,23);
    if !h {return 0;}
    let i=0;
    while i<32 {
        store8(nt_hello_random(h)+i,i);
        store8(nt_hello_sid(h)+i,i+32);
        i=i+1;
    }
    trace_private(nt_hello_secret(h));
    if !nt_encode_hello(h,0,0) {return nt_hello_free(h);}
    return h;
}
fn v13_establish(s,h,p,mode) {
    let tmp=p+2048;
    if nt13_ready(s) || nt13_failed(s) || nt13_output(s) || nt13_data(s) || nt13_close(s) ||
        nt13_suite(s) || nt13_alpn(s) || nt13_write(s,"a",1) || nt13_key_update(s,0) {return 1;}
    let n=v13_kat_retry(p);
    if !v13_fragments(s,p,n) || !nt_hello_retried(h) || nt_hello_group(h)!=23 {return 2;}
    if v13_kat_retry_hash(p)!=48 || !nt13_hash(s,tmp) || !crypto_equal(p,tmp,48) {return 3;}
    store8(p,22);ct13_put16(p+1,0x0303);ct13_put16(p+3,nt_hello_size(h));
    cr_copy(p+5,nt_hello_bytes(h),nt_hello_size(h));
    if !v13_output(s,p,5+nt_hello_size(h)) || nt13_suite(s) {return 4;}
    if mode==4 {
        n=v13_kat_retry(p);
        if !v13_reject(s,h,p,n) {return 5;}
        return 0;
    }
    n=v13_kat_hello(p);
    if !v13_fragments(s,p,n) || !v13_zero(nt_hello_secret(h),32) || !v13_zero(nt13_shared(s),32) {return 6;}
    if v13_kat_handshake_keys(p)!=96 || !crypto_equal(p,nt13_secret(ct13_tx(s)),48) ||
        !crypto_equal(p+48,nt13_secret(ct13_rx(s)),48) {return 7;}
    n=v13_kat_certificates(p);
    if mode==3 {
        store8(p+n-1,load8(p+n-1)^1);
        if !v13_reject(s,h,p,n) {return 8;}
        return 0;
    }
    if !v13_fragments(s,p,n) || nt13_ready(s) || nt13_alpn(s) || nt13_output(s) {return 9;}
    if mode==1 || mode==2 {
        if mode==1 {n=v13_kat_bad_signature(p);}
        else {n=v13_kat_bad_finished(p);}
        if !v13_reject(s,h,p,n) {return 10;}
        return 0;
    }
    n=v13_kat_verified(p);
    if !v13_fragments(s,p,n) || !nt13_ready(s) || nt13_alpn(s)!=2 || nt13_suite(s)!=0x1302 {return 11;}
    if !v13_zero(ct13_master(s),48) || !v13_zero(nt13_app(s),96) || !v13_zero(ct13_transcript(s),2048)
        || !v13_zero(ct13_certs(s),1088) || nt13_write(s,"a",1) {return 12;}
    // The verified client flight must include the empty Certificate, and
    // the client Finished must incorporate it in the transcript.
    n=v13_kat_client_finished(p);
    if !v13_output(s,p,n) {return 13;}
    return 0;
}
fn v13_exchange(s,p) {
    // The ticket spans records and ends just before a reciprocal KeyUpdate.
    // Bytes for the next epoch arrive before the queued reply is drained.
    let n=v13_kat_update(p);
    let k=v13_kat_application(p+n);
    if nt13_feed(s,p,n+k)!=n || nt13_write(s,"x",1) || nt13_data(s) {return 1;}
    let tmp=p+2048;
    if !v13_output(s,tmp,v13_kat_response(tmp)) || !v13_fragments(s,p+n,k) {return 2;}
    if nt13_data_size(s)!=10 || !crypto_equal(nt13_data(s),"native",6) ||
        load8(nt13_data(s)+6) || !crypto_equal(nt13_data(s)+7,"tls",3) {return 3;}
    let data=nt13_data(s);
    if nt13_write(s,data+1,9) || !nt13_write(s,data,10) || nt13_consume(s,11) || nt13_consume(s,-1)
        || !nt13_consume(s,6) || !v13_zero(data,6) || !v13_output(s,tmp,v13_kat_echo(tmp)) {return 4;}
    n=v13_kat_peer_close(p);
    if nt13_feed(s,p,n) || !nt13_consume(s,4) || !v13_zero(data,10) || nt13_data(s) {return 5;}
    if nt13_feed(s,p,n)!=n || !nt13_peer_closed(s) || !nt13_eof(s) || nt13_feed(s,p,n)
        || !v13_zero(ct13_rx(s),96) || !v13_zero(nt13_secret(ct13_rx(s)),48) {return 6;}
    if !nt13_close(s) || !v13_output(s,tmp,v13_kat_local_close(tmp)) || nt13_close(s)
        || !v13_zero(ct13_tx(s),96) || !v13_zero(nt13_secret(ct13_tx(s)),48) ||
        nt13_key_update(s,0) || nt13_write(s,"x",1) || nt13_failed(s) {return 7;}
    return 0;
}
fn v13_run_trace(trust,p,mode) {
    let h=v13_fixed_hello(trust);
    let s=nt13_new(h);
    if !s {return 1;}
    let err=v13_establish(s,h,p,mode);
    if !err && !mode {
        err=v13_exchange(s,p);
        if err {err=20+err;}
    }
    nt13_free(s);
    nt_hello_free(h);
    return err;
}

// No retry or client Certificate here. P-521/SHA-512 authenticates a
// SHA-384 transcript, while ECDHE still uses the P-256 client share.
fn v13_p521_trace(p) {
    let trust=tls_trust_der(p,v13_kat_p521_root(p));
    if !trust {return 0;}
    let h=v13_fixed_hello(trust);
    let s=nt13_new(h);
    let n=v13_kat_p521_flight(p);
    let ok=s && n>0 && nt13_feed(s,p,n)==n && nt13_ready(s) && nt13_suite(s)==0x1302 &&
        nt13_alpn(s)==1 && !nt_hello_retried(h) && v13_output(s,p,v13_kat_p521_finished(p));
    nt13_free(s);
    nt_hello_free(h);
    tls_trust_free(trust);
    return ok;
}

// Exercise the two SHA-256 suites against the existing independent server
// profile. No client state is copied into the peer or vice versa.
fn v13_to_server(s,server) {
    let n=nt13_output_size(s);
    return n && crypto_tls13_feed(server,nt13_output(s),n)==n && nt13_drain(s,n);
}
fn v13_from_server(s,server) {
    let n=crypto_tls13_output_size(server);
    return n && nt13_feed(s,crypto_tls13_output(server),n)==n && crypto_tls13_drain(server,n);
}
fn v13_native_exchange(s,server,p) {
    if nt13_write(s,0,1) || nt13_write(s,p,0) || nt13_write(s,p,16385) ||
        nt13_write(s,s,1) || nt13_key_update(s,2) || nt13_key_update(s,-1) {return 1;}
    let i=0;
    while i<16384 {store8(p+i,i);i=i+1;}
    if !nt13_write(s,p,16384) || nt13_output_size(s)!=16406 || !v13_to_server(s,server)
        || crypto_tls13_data_size(server)!=16384 || !crypto_equal(crypto_tls13_data(server),p,16384)
        || !crypto_tls13_consume(server,16384) {return 2;}
    // Empty application record followed by 16383 bytes of padding.
    cr_fill(p,0,16384);
    store8(p,97);store8(p+1,23);
    if !ct13_send_record(server,23,0,0,1) || !ct13_send_record(server,0,p,16384,1)
        || !v13_from_server(s,server) || nt13_data_size(s)!=1 || load8(nt13_data(s))!=97 ||
        !nt13_consume(s,1) {return 3;}
    // Exercise the last two legal write slots without 16 million records.
    store64(ct13_tx(s),16777214);
    store64(ct13_rx(server),16777214);
    if nt13_key_update_needed(s) || !nt13_write(s,"k",1) || !nt13_key_update_needed(s) ||
        !v13_to_server(s,server) || !crypto_tls13_consume(server,1) || nt13_write(s,"k",1) {return 4;}
    if !nt13_key_update(s,1) || nt13_key_update_needed(s) || !v13_to_server(s,server) ||
        !v13_from_server(s,server) || load64(ct13_rx(s)) || load64(ct13_tx(s)) {return 5;}
    if !nt13_write(s,"new",3) || !v13_to_server(s,server) ||
        !crypto_equal(crypto_tls13_data(server),"new",3) || !crypto_tls13_consume(server,3) {return 6;}
    // Local close only shuts down writes. Continue authenticating in-flight
    // updates and application records until the peer sends its own close.
    if !nt13_close(s) || !v13_to_server(s,server) || !crypto_tls13_peer_closed(server) ||
        !crypto_tls13_key_update(server,1) || !v13_from_server(s,server) || nt13_output(s) ||
        !crypto_tls13_write(server,"late",4) || !v13_from_server(s,server) ||
        !crypto_equal(nt13_data(s),"late",4) || !nt13_consume(s,4) || nt13_write(s,"x",1) {return 7;}
    if !crypto_tls13_close(server) || !v13_from_server(s,server) || !nt13_eof(s) || !nt13_peer_closed(s) {return 8;}
    return 0;
}
fn v13_native_pair(trust,p,suite,mode) {
    let host="server.test";
    if mode==1 {host="absent.test";}
    let mask=1;
    if mode==2 {mask=2;}
    let h=nt_hello_new(host,11,trust,1800000000,mask,0x0303,0x0304,suite,29);
    let s=nt13_new(h);
    let scheme=0x0403;
    if suite==0x1303 {scheme=0x0807;}
    let server=trace_server(p,scheme);
    if !s || !server {return 1;}
    let n=nt_hello_size(h);
    store8(p,22);ct13_put16(p+1,0x0303);ct13_put16(p+3,n);
    cr_copy(p+5,nt_hello_bytes(h),n);
    if crypto_tls13_feed(server,p,n+5)!=n+5 {return 2;}
    n=crypto_tls13_output_size(server);
    let err=0;
    if mode {
        if !v13_reject(s,h,crypto_tls13_output(server),n) {return 3;}
    }else {
        if !v13_fragments(s,crypto_tls13_output(server),n) || !crypto_tls13_drain(server,n) ||
            nt13_suite(s)!=suite || nt13_alpn(s) || !v13_to_server(s,server) || !crypto_tls13_ready(server) {return 4;}
        err=v13_native_exchange(s,server,p);
        if err {err=4+err;}
    }
    crypto_tls13_free(server);
    nt13_free(s);
    nt_hello_free(h);
    return err;
}

// A mixed offer permits all suites. Force a P-256 -> X25519 retry and
// independently hash message_hash || HRR || ClientHello2 with SHA-256.
fn v13_group_retry(trust,p,mode) {
    let h=nt_hello_new("server.test",11,trust,1800000000,0,0x0303,0x0304,0,23);
    let s=nt13_new(h);
    if !s {return 1;}
    let digest=p+8192;
    let input=p+16384;
    ct13_header(input,254,36);
    if !crypto_sha256(nt_hello_bytes(h),nt_hello_size(h),input+4) {return 2;}
    let m=p+5;
    v13_kat_retry(p);
    cr_copy(m+39,nt_hello_sid(h),32);
    ct13_put16(m+71,0x1303);
    nt_ext(m+82,51,2);ct13_put16(m+86,29);
    let len=88;
    if mode==2 {
        // A group change and a maximum-length cookie in one retry.
        nt_ext(m+88,44,4098);ct13_put16(m+92,4096);
        let i=0;
        while i<4096 {store8(m+94+i,i);i=i+1;}
        len=4190;
    }
    ct13_put16(m+74,len-76);ct13_header(m,2,len);ct13_put16(p+3,len);
    cr_copy(input+36,m,len);
    if !v13_fragments(s,p,len+5) || nt_hello_group(h)!=29 || !nt_hello_retried(h) || nt13_new(h) {return 3;}
    let size=nt_hello_size(h);
    if mode==2 && (size<4102 || !crypto_equal(nt_hello_bytes(h)+size-4102,m+88,4102)) {return 4;}
    cr_copy(input+36+len,nt_hello_bytes(h),size);
    if !crypto_sha256(input,36+len+size,digest) || !nt13_hash(s,digest+32) || !crypto_equal(digest,digest+32,32) ||
        nt13_output_size(s)!=size+5 || !crypto_equal(nt13_output(s)+5,nt_hello_bytes(h),size) ||
        !nt13_drain(s,size+5) {return 4;}
    // The final suite must match even when a different one was offered.
    cr_fill(m+6,3,32);
    if mode==1 {ct13_put16(m+71,0x1301);}
    nt_ext(m+82,51,36);
    ct13_put16(m+86,29);ct13_put16(m+88,32);
    if !crypto_x25519_public(trace_private(p+512),m+90) {return 5;}
    ct13_put16(m+74,46);ct13_header(m,2,122);ct13_put16(p+3,122);
    if mode==1 {
        if !v13_reject(s,h,p,127) {return 6;}
    }else if !v13_fragments(s,p,127) || load64(s)!=2 || !v13_zero(nt_hello_secret(h),32) ||
        nt13_eof(s) || !v13_failed(s,h) {return 7;}
    nt13_free(s);
    nt_hello_free(h);
    return 0;
}

fn v13_reject_hello(trust,p,which) {
    let h=0;
    if which==21 {h=nt_hello_new("server.test",11,trust,1800000000,0,0x0304,0x0304,0x1302,29);}
    else {h=v13_fixed_hello(trust);}
    let s=nt13_new(h);
    if !s {return 0;}
    let n=v13_kat_retry(p);
    let m=p+5;
    if which==0 {store8(m+39,255);} // session ID mismatch
    if which==1 {ct13_put16(m+4,0x0304);}
    if which==2 {store8(m+73,1);}
    if which==3 {ct13_put16(m+76,0xffff);}
    if which==4 {ct13_put16(m+86,0);}
    if which==5 {ct13_put16(m+80,0x0303);}
    if which==6 {ct13_put16(m+71,0x1301);}
    if which==7 {store8(m+6,0);} // cookie outside a retry
    if which==8 {ct13_put16(m+74,n-5-76+1);}
    if which==9 {store8(m+38,31);}
    if which==10 {store8(p+n,8);n=n+1;ct13_put16(p+3,n-5);} // trailing fragment
    if which==11 || which==12 {
        nt_ext(m+82,51,2);ct13_put16(m+86,23+which-11);
        ct13_put16(m+74,12);ct13_header(m,2,88);ct13_put16(p+3,88);
        n=93;
    }
    if which==13 {
        cr_copy(p+n,m+76,6);
        n=n+6;
        ct13_put16(m+74,n-81);ct13_header(m,2,n-5);ct13_put16(p+3,n-5);
    }
    if which>=14 {
        // Start from an ordinary ServerHello with a valid P-256 point.
        cr_fill(m+6,3,32);
        cr_copy(m+39,nt_hello_sid(h),32);
        nt_ext(m+82,51,69);ct13_put16(m+86,23);ct13_put16(m+88,65);store8(m+90,4);
        if !crypto_p256_public(trace_private(p+512),m+91) {return 0;}
        n=160;
        if which==14 {cr_fill(m+91,0,64);}
        if which==15 {store8(m+90,2);}
        if which==16 {ct13_put16(m+88,64);}
        if which==17 {ct13_put16(m+86,24);}
        if which==18 {n=87;} // no key_share
        if which==19 {cr_copy(m+76,m+82,73);n=n-6;} // no supported_versions
        if which==20 {nt_ext(m+155,41,2);ct13_put16(m+159,0);n=n+6;} // PSK
        if which==21 {
            nt_ext(m+82,51,36);ct13_put16(m+86,29);ct13_put16(m+88,32);
            cr_fill(m+90,0,32);n=127; // all-zero X25519 result
        }
        ct13_put16(m+74,n-81);ct13_header(m,2,n-5);ct13_put16(p+3,n-5);
    }
    let ok=v13_reject(s,h,p,n);
    nt13_free(s);
    nt_hello_free(h);
    return ok;
}

// Exercise the record and message parsers in isolation. Set up a fresh
// receive epoch with a different public test key in every case. The server
// codec authenticates even intentionally malformed handshake fragments.
fn v13_malformed(s,server,h,p,which) {
    let kind=22;
    let size=5;
    cr_fill(p,0,128);
    ct13_header(p,24,5);
    if which==0 {kind=0;size=0;} // no content type after padding removal
    if which==1 {size=0;} // empty handshake
    if which==2 {store8(p+4,2);} // bad KeyUpdate request flag
    if which==3 {size=6;store8(p+5,4);} // KeyUpdate crosses an epoch
    if which==4 || which==5 {
        if !ct13_send_record(server,22,p,3,1) {return 0;}
        kind=23;size=1;
        if which==5 {kind=21;size=2;store8(p,1);store8(p+1,0);}
    }
    if which==6 {kind=20;size=1;store8(p,1);} // encrypted CCS
    if which==7 {kind=21;size=1;store8(p,1);}
    if which==8 {kind=21;size=2;store8(p,2);store8(p+1,40);}
    if which==9 {kind=21;size=4;cr_store32be(p,0x01000100);}
    if which==10 {kind=23;store64(s,2);} // no unauthenticated application
    if which==11 {ct13_header(p,13,15);size=15;} // post-handshake auth
    if which==12 {ct13_header(p,11,262145);size=4;store64(s,3);}
    if which==13 {ct13_header(p,20,52);size=4;store64(s,6);} // wrong digest size
    if which>=14 && which<=17 {
        size=18;
        ct13_put16(p+13,1);
        if which==14 {store8(p+12,255);} // ticket_nonce overrun
        if which==15 {ct13_put16(p+13,0);}
        if which==16 {size=22;ct13_put16(p+16,4);nt_ext(p+18,42,0);}
        if which==17 {size=26;ct13_put16(p+16,8);nt_ext(p+18,99,0);nt_ext(p+22,99,0);}
        ct13_header(p,4,size);
    }
    if which>=18 && which<=23 {kind=23;}
    if which==24 {size=3;} // incomplete handshake header
    if which==25 {kind=21;size=2;store8(p,1);store8(p+1,90);}
    if which==26 {return v13_reject(s,h,s,1);}
    if which==27 {return v13_reject(s,h,nt_hello_bytes(h),1);}
    if which==28 || which==29 {
        store64(s,2);
        size=15;ct13_header(p,8,size);ct13_put16(p+4,9);
        nt_ext(p+6,16,5);ct13_put16(p+10,3);store8(p+12,2);
        ct13_put16(p+13,0x6832); // h2 despite an HTTP/1.1-only offer
        if which==29 {ct13_put16(p+10,4);} // inconsistent ALPN vector
    }
    if which==30 || which==31 {
        store64(s,3);
        size=15;ct13_header(p,13,size);ct13_put16(p+5,8);
        nt_ext(p+7,13,4);ct13_put16(p+11,2);ct13_put16(p+13,0x0804);
        if which==30 {store8(p+4,1);} // nonempty request context
        if which==31 {ct13_put16(p+7,50);} // no signature_algorithms
    }
    if which==32 || which==33 {
        store8(p,20);ct13_put16(p+1,0x0303);ct13_put16(p+3,1);store8(p+5,1);
        if which==33 {store64(s,2);store8(p+5,2);}
        return v13_reject(s,h,p,6);
    }
    if which==34 {
        store64(s,2);
        ct13_header(p,8,6);
        if !ct13_send_record(server,22,p,2,1) || !v13_from_server(s,server) {return 0;}
        store8(p,20);ct13_put16(p+1,0x0303);ct13_put16(p+3,1);store8(p+5,1);
        return v13_reject(s,h,p,6);
    }
    if !ct13_send_record(server,kind,p,size,1) {return 0;}
    let q=crypto_tls13_output(server);
    let n=crypto_tls13_output_size(server);
    if which==18 {store8(q+n-1,load8(q+n-1)^1);}
    if which==19 {ct13_put16(q+1,0x0301);}
    if which==20 {ct13_put16(q+3,16402);}
    if which==21 {store64(ct13_rx(s),16777216);}
    if which==22 { // the same wire record cannot be replayed
        if nt13_feed(s,q,n)!=n || nt13_data_size(s)!=size || !nt13_consume(s,size) {return 0;}
    }
    if which>=23 && which<=25 {
        if which==23 {n=n-1;}
        return nt13_feed(s,q,n)==n && !nt13_eof(s) && v13_failed(s,h);
    }
    return v13_reject(s,h,q,n);
}
fn v13_bad_record(trust,p,which) {
    let mask=1;
    if which==29 {mask=3;}
    let h=nt_hello_new("server.test",11,trust,1800000000,mask,0x0304,0x0304,0x1301,29);
    let s=nt13_new(h);
    let server=ct13_new(1);
    if !s || !server || !nt13_select(s,0x1301) {return 0;}
    store64(s,8);
    store64(server+16,0x1301);
    cr_fill(ct13_rx(s)+40,which+1,16);
    cr_fill(ct13_tx(server)+40,which+1,16);
    let ok=v13_malformed(s,server,h,p,which);
    crypto_tls13_free(server);
    nt13_free(s);
    nt_hello_free(h);
    return ok;
}

fn main() {
    let p=cr_alloc(32768);
    if !p {return 1;}
    if !v13_p521_trace(p) {return 3;}
    let trust=tls_trust_der(p,trace_root(p));
    if !trust {return 2;}
    let mode=0;
    while mode<=4 {
        let err=v13_run_trace(trust,p,mode);
        if err {return 10+err+30*mode;}
        mode=mode+1;
    }
    let suite=0x1301;
    while suite<=0x1303 {
        mode=0;
        while mode<3 {
            let err=v13_native_pair(trust,p,suite,mode);
            if err {return 150+err;}
            mode=mode+1;
        }
        suite=suite+2;
    }
    mode=0;
    while mode<3 {
        let err=v13_group_retry(trust,p,mode);
        if err {return 165+err;}
        mode=mode+1;
    }
    mode=0;
    while mode<=21 {
        if !v13_reject_hello(trust,p,mode) {return 175+mode;}
        mode=mode+1;
    }
    mode=0;
    while mode<=34 {
        if !v13_bad_record(trust,p,mode) {return 200+mode;}
        mode=mode+1;
    }
    tls_trust_free(trust);
    return cr_free(p,32768);
}
