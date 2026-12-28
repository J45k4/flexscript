// The independent Python fixtures in tests/https/v12.py use hashlib
// and cryptography. No external files or libraries are needed at run time.
import "../v12.flex";
import "../../crypto/tests/fixtures/tls13.flex";

fn vt12_zero(p,n) {
    let i=0;
    while i<n {
        if load8(p+i) {return 0;}
        i=i+1;
    }
    return 1;
}
fn vt12_bytes(p,n,hex,tmp) {
    return crypto_unhex(hex,2*n,tmp,n)==n && crypto_equal(p,tmp,n);
}
fn vt12_terminal(s) {
    return nt12_failed(s) && !nt12_ready(s) && !nt12_output(s) && !nt12_data(s)
        && !nt12_peer_closed(s) && !nt12_close(s) && nt12_feed(s,0,0)== -1
        && vt12_zero(s+8,4088);
}

// Clone the state immediately before CCS. Independently reject an invalid
// CCS, a bad tag, a mismatching verify_data behind a valid tag, a damaged
// application record and a transport EOF during the protected handshake.
fn vt12_bad_flight(s,wire,n,k) {
    let tmp=cr_alloc(nt12_size());
    if !tmp {return 0;}
    let i=0;
    while i<5 {
        cr_copy(tmp,s,4096);
        let at=5;
        if i==1 {at=6+k+1;}
        if i==2 {at= -1;store8(nt12_expected(tmp)+11,load8(nt12_expected(tmp)+11)^1);}
        if i==3 {at=n-1;}
        let ok=0;
        if i==4 {
            ok=nt12_feed(tmp,wire,6+k+2)==6+k+2 && !nt12_eof(tmp);
        }else {
            if at>=0 {store8(wire+at,load8(wire+at)^1);}
            ok=nt12_feed(tmp,wire,n)== -1;
            if at>=0 {store8(wire+at,load8(wire+at)^1);}
        }
        if !ok || !vt12_terminal(tmp) {nt12_free(tmp);return 0;}
        i=i+1;
    }
    nt12_free(tmp);
    return 1;
}

// A deterministic 259-byte opaque transcript crosses both SHA block sizes.
// The first 96 bytes supply the client random, server random and ECDH result.
fn vt12_vector(s,p,suite,master_hex,client_hex,server_hex,echo_hex,close_hex) {
    crypto_wipe(s,nt12_size());
    let i=0;
    while i<259 {store8(p+i,i);i=i+1;}
    store64(s,6);store64(s+16,suite);store64(s+24,2);
    let shared=cr_copy(p+320,p+64,32);
    let master=p+352;
    let m=p+400;let wire=p+512;let tmp=p+1024;
    cr_copy(nt12_random(s),p+32,32);
    if !cr_kdf_init(nt12_digest(suite),nt12_transcript(s)) || !nt12_append(s,p,127)
        || !nt12_append(s,p+127,132) || !nt12_derive(s,p,shared,master)
        || !vt12_zero(shared,32) || !vt12_zero(nt12_schedule(s),256)
        || !vt12_bytes(master,48,master_hex,tmp) {return 1;}
    nt12_handshake_header(m,20,16);
    if !nt12_finished(s,master,0,m+4) || !nt12_send_handshake(s,m,16,1)
        || !nt12_finished(s,master,1,nt12_expected(s)) {return 2;}
    let k=5+nt12_overhead(suite);
    let size=nt12_output_size(s);
    if size!=k+16 || !vt12_bytes(nt12_output(s),size,client_hex,tmp) {return 3;}
    // CCS, fragmented server Finished, empty application record, payload,
    // close_notify. A single feed must stop before close until consumption.
    let total=33+5*k;
    let split=total-k-2;
    if crypto_unhex(server_hex,2*total,wire,total)!=total {return 4;}
    let output=nt12_output(s);
    if nt12_feed(s,wire,total) || nt12_drain(s,-1) || nt12_drain(s,size+1)
        || !nt12_drain(s,4) || nt12_output(s)!=output+4 || nt12_output_size(s)!=size-4
        || !nt12_drain(s,size-4) || nt12_output(s) {return 5;}
    if !vt12_bad_flight(s,wire,split,k) {return 6;}
    i=0;
    while i<6+k+2 {
        if nt12_feed(s,wire+i,1)!=1 || nt12_ready(s) || nt12_suite(s) || nt12_alpn(s) {return 7;}
        i=i+1;
    }
    if nt12_feed(s,wire+i,total-i)!=split-i || !nt12_ready(s) || nt12_suite(s)!=suite
        || nt12_alpn(s)!=2 || !vt12_zero(nt12_expected(s),12)
        || nt12_data_size(s)!=9 || load64(nt12_rx(s))!=4 || nt12_peer_closed(s) {return 8;}
    let data=nt12_data(s);
    if !vt12_bytes(data,9,"00544c5320312e32ff",tmp) || nt12_feed(s,wire+split,k+2)
        || nt12_consume(s,10) || nt12_write(s,data+1,8) || !nt12_write(s,data,9)
        || nt12_write(s,data,9) || !vt12_bytes(nt12_output(s),k+9,echo_hex,tmp) {return 9;}
    if !nt12_drain(s,k+9) || !nt12_consume(s,3) || nt12_data(s)!=data+3
        || nt12_consume(s,-1) || !nt12_consume(s,6) || !vt12_zero(data,9) {return 10;}
    if nt12_feed(s,wire+split,k+2)!=k+2 || !nt12_peer_closed(s) || !nt12_eof(s)
        || nt12_feed(s,wire,total) || nt12_write(s,"x",1) || !nt12_close(s)
        || !vt12_bytes(nt12_output(s),k+2,close_hex,tmp) || !nt12_drain(s,k+2)
        || nt12_close(s) || !vt12_zero(nt12_tx(s),128) {return 11;}
    return 0;
}

fn vt12_vectors(s,p) {
    let code=0;
    code=vt12_vector(s,p,0xc02b,
        "b16be4c4b022c467b57e61869e65ba5331fcdd5acb138dc270c2df5da18e69ec0075fb678b8a5503ac4de73013425ab9",
        "1603030028000000000000000040675797211d0ddcbfe31a3a1404f8882c5237da70c37cf96ee81f1b678da015",
        "140303000101160303001a8796a5b4c3d2e1f02ac4b532f0721f08ae0b3c141185e51cd42c16030300268796a5b4c3d2e1f1ce0396ad09be55b69299572a5cdfb63ef6302b64e05abc45483b7ca2a15d17030300188796a5b4c3d2e1f2db6d837479768eb40fd976e8b97b80f917030300218796a5b4c3d2e1f3253bb00120f9229e26695fef127151b93e0165161591ec206d150303001a8796a5b4c3d2e1f4d12dff0f8dd4e5f398e928db791d4a9b2e69",
        "170303002100000000000000019e7d61c617dc073eae50cb5b1f37b05cfb03e69feeabc76f24",
        "150303001a0000000000000002a19f0d9643483393c7422cb495f00868ccbc");
    if code {return 0+code;}
    code=vt12_vector(s,p,0xc030,
        "8300ede78846a8bba41ec9ba57393247215df060e6e900d0d72264bc70e6a2f6caf9a3a22ed3a47fe6f2eb4c3a4e2e72",
        "1603030028000000000000000019c18d27bccad4376504ad9f7833eedd7528b20bce0260f003c4cb1881ba35c3",
        "140303000101160303001a8796a5b4c3d2e1f0dac02109cf4ba90869fb6dae976084a4213d16030300268796a5b4c3d2e1f125797b94fea7e11f5dd39a62f570d562988fa7cf394106db1bd36bfd8ad117030300188796a5b4c3d2e1f2c7a7e02949fd46a4d6faf152e0da776817030300218796a5b4c3d2e1f3fd9586c214b0df79a843862f23fa16581667ce53227802efc5150303001a8796a5b4c3d2e1f40a24b586b721ef63deee3d492cf1fa0041bc",
        "170303002100000000000000014ccdef301ed1fe6973e37528f03991936f1a71d390182b4b07",
        "150303001a00000000000000026e3a3826d7e20d8df0d909cfab621c73b1ab");
    if code {return 20+code;}
    code=vt12_vector(s,p,0xcca8,
        "b16be4c4b022c467b57e61869e65ba5331fcdd5acb138dc270c2df5da18e69ec0075fb678b8a5503ac4de73013425ab9",
        "1603030020c369bd80b16f376b0d64bb2bac7eda2bd9caaaa5c59d1c38698aa9c49f712b8d",
        "1403030001011603030012a1e0b6c75a919894139696aa34af761eea1a160303001e6aa0c4ede9217556b89ab8d7c8dbc8ba217e5b44aa9639e5f0898cad926a17030300108e9d1da056b3fb88278eaf68c1199c6a1703030019ed19a55f5d0e6ef90ed6a6a8f1bad5eb7348e948fb61cf25a715030300124297e7e2b09f040178d91e6453ec04efa20d",
        "1703030019db24f5471e90a9855bf94bcf139315311fd7a6dd32fdff5a64",
        "15030300126d60366f64d74909aa43ad7a33428abb5d32");
    if code {return 40+code;}
    return 0;
}

// Build a standalone ServerHello record. A nonnegative expectation checks
// the provisional ALPN result and transition to Certificate. Public
// negotiation results must stay hidden at this point.
fn vt12_hello(h,p,suite,hex,mode,want) {
    let m=p+5;
    let sid=0;
    if mode==1 {sid=32;}
    let len=0;
    while load8(hex+len) {len=len+1;}
    let size=crypto_unhex(hex,len,m+44+sid,256);
    if size<0 {return 0;}
    let n=44+sid+size;
    nt12_record_header(p,22,n);
    nt12_handshake_header(m,2,n);
    nt12_put16(m+4,0x0303);
    cr_fill(m+6,66,32);
    store8(m+38,sid);
    if sid {cr_copy(m+39,nt_hello_sid(h),32);}
    nt12_put16(m+39+sid,suite);
    store8(m+41+sid,0);
    nt12_put16(m+42+sid,size);
    if mode==2 {cr_store64be(m+30,0x444f574e47524401);}
    if mode==3 {cr_store64be(m+30,0x444f574e47524400);}
    if mode==4 {store8(m+41,1);}
    if mode==5 {store8(m+5,4);}
    if mode==6 {nt12_put16(m+42,size-1);}
    if mode==7 {
        crypto_unhex("cf21ad74e59a6111be1d8c021e65b891c2a211167abb8c5e079e09e2c8a8339c",64,m+6,32);
    }
    if mode==8 {store8(m+38,33);}
    if mode==9 {store8(p+2,1);}
    let s=nt12_new(h);
    if !s {return 0;}
    let got=nt12_feed(s,p,n+5);
    let ok=got== -1 && vt12_terminal(s);
    if want>=0 {
        ok=got==n+5 && load64(s)==2 && load64(s+24)==want && !nt12_ready(s)
            && !nt12_suite(s) && !nt12_alpn(s) && !nt12_output(s) && !nt12_data(s);
    }
    nt12_free(s);
    return ok;
}

fn vt12_negotiation(t,p) {
    let h=nt_hello_new("server.test",11,t,1800000000,3,0x0303,0x0304,0,29);
    if !h {return 60;}
    let core="ff0100010000170000";
    let all="ff010001000017000000000000000b000403000102001000050003026832";
    let suite=0xc02b;
    if !vt12_hello(h,p,suite,core,0,0) || !vt12_hello(h,p,suite,all,0,2) {return 61;}
    let mode=1;
    while mode<=9 {
        if !vt12_hello(h,p,suite,all,mode,-1) {return 62+mode;}
        mode=mode+1;
    }
    if !vt12_hello(h,p,0x1301,all,0,-1) || !vt12_hello(h,p,0xc013,all,0,-1) {return 72;}
    // Missing, duplicated, nonempty or incorrectly encoded EMS and
    // renegotiation_info, followed by unsupported or unsolicited fields.
    if !vt12_hello(h,p,suite,"ff0100010000000000",0,-1)
        || !vt12_hello(h,p,suite,"00170000000b00020100",0,-1)
        || !vt12_hello(h,p,suite,"ff010001000017000000170000",0,-1)
        || !vt12_hello(h,p,suite,"ff010001000017000100",0,-1)
        || !vt12_hello(h,p,suite,"ff0100010100170000",0,-1) {return 73;}
    if !vt12_hello(h,p,suite,"ff0100010000170000002b00020304",0,-1)
        || !vt12_hello(h,p,suite,"ff01000100001700000000000100",0,-1)
        || !vt12_hello(h,p,suite,"ff0100010000170000000b0003020102",0,-1)
        || !vt12_hello(h,p,suite,"ff0100010000170000000b00020200",0,-1)
        || !vt12_hello(h,p,suite,"ff0100010000170000001000050004026832",0,-1)
        || !vt12_hello(h,p,suite,"ff0100010000170000001000050003026833",0,-1)
        || !vt12_hello(h,p,suite,"ff010001000017000000",0,-1) {return 74;}
    if !nt_hello_retry(h,23,0,0) || nt12_new(h) {return 75;}
    nt_hello_free(h);
    h=nt_hello_new("server.test",11,t,1800000000,1,0x0303,0x0303,suite,29);
    if !h || !vt12_hello(h,p,suite,core,2,0) || !vt12_hello(h,p,suite,all,0,-1)
        || !vt12_hello(h,p,0xc02f,core,0,-1) {return 76;}
    nt_hello_free(h);
    h=nt_hello_new("127.0.0.1",9,t,1800000000,2,0x0303,0x0304,0,29);
    if !h || !vt12_hello(h,p,suite,core,0,-1) || !vt12_hello(h,p,suite,all,0,-1)
        || !vt12_hello(h,p,suite,"ff0100010000170000001000050003026832",0,2) {return 77;}
    nt_hello_free(h);
    return 0;
}

// Check opaque list framing separately from certificate verification.
// Each synthetic certificate has just one byte and a three-byte length.
fn vt12_lists(p) {
    let chain=p+512;
    let i=0;
    while i<17 {cr_store32be(p+7+i*4,256+i);i=i+1;}
    ct13_put24(p+4,64);
    if nt12_chain(p,71,chain)!=16 || load64(chain)!=p+10 || load64(chain+240)!=p+70
        || load64(chain+248)!=1 || nt12_chain(p,70,chain) {return 80;}
    ct13_put24(p+4,68);
    if nt12_chain(p,75,chain) {return 81;}
    ct13_put24(p+4,64);
    ct13_put24(p+67,0);
    if nt12_chain(p,71,chain) {return 82;}
    ct13_put24(p+67,2);
    if nt12_chain(p,71,chain) {return 83;}
    if crypto_unhex("0d00000c010100020403000400023000",32,p,16)!=16
        || !nt12_request(p,16) || nt12_request(p,15) {return 84;}
    store8(p+13,0);
    if nt12_request(p,16) {return 85;}
    store8(p+13,2);store8(p+7,3);
    if nt12_request(p,16) {return 86;}
    store8(p+7,2);store8(p+4,0);
    if nt12_request(p,16) {return 87;}
    store8(p+4,3);
    nt12_put16(p+5,23);store8(p+7,65);store8(p+8,4);
    nt12_put16(p+75,64);
    if nt12_parameter_size(p,141)!=65 || nt12_parameter_size(p,140) {return 88;}
    store8(p+8,3);
    if nt12_parameter_size(p,141) {return 89;}
    nt12_put16(p+5,29);
    if nt12_parameter_size(p,141) {return 90;}
    return 0;
}

// Isolate the per-key record ceiling. Use matching disposable test keys
// in the two directions to loop one full-sized encrypted record back.
fn vt12_limits(s,p,suite) {
    crypto_wipe(s,nt12_size());
    store64(s,8);store64(s+16,suite);
    store64(nt12_tx(s),16777214);store64(nt12_rx(s),16777214);
    cr_fill(nt12_tx(s)+8,suite,32);cr_fill(nt12_rx(s)+8,suite,32);
    cr_fill(p,0x5a,16384);
    if nt12_write(s,0,0) || nt12_write(s,p,16385) || nt12_write(s,nt12_raw(s),1)
        || !nt12_write(s,p,16384) {return 91;}
    let n=nt12_output_size(s);
    let wire=cr_copy(p+16384,nt12_output(s),n);
    if n!=16389+nt12_overhead(suite) || !nt12_drain(s,n) || nt12_write(s,p,1)
        || nt12_feed(s,wire,n)!=n || nt12_data_size(s)!=16384
        || !crypto_equal(p,nt12_data(s),16384) || !nt12_consume(s,16384) {return 92;}
    if !nt12_close(s) || !vt12_zero(nt12_tx(s),64) {return 93;}
    n=nt12_output_size(s);
    cr_copy(wire,nt12_output(s),n);
    if !nt12_drain(s,n) || nt12_write(s,p,1) || nt12_feed(s,wire,n)!=n
        || !nt12_peer_closed(s) || !nt12_eof(s) || !vt12_zero(nt12_rx(s),64) {return 94;}

    // A replay at the next sequence must fail authentication, erase keys
    // and publish no further data. Also reject an exhausted read sequence.
    let mode=0;
    while mode<2 {
        crypto_wipe(s,nt12_size());
        store64(s,8);store64(s+16,suite);
        store64(nt12_tx(s),1);store64(nt12_rx(s),1);
        if !nt12_write(s,p,16) {return 95;}
        n=nt12_output_size(s);
        cr_copy(wire,nt12_output(s),n);
        if !nt12_drain(s,n) {return 96;}
        if !mode {
            if nt12_feed(s,wire,n)!=n || !nt12_consume(s,16) {return 97;}
        }else {store64(nt12_rx(s),16777216);}
        if nt12_feed(s,wire,n)!= -1 || !vt12_terminal(s) {return 98;}
        mode=mode+1;
    }
    return 0;
}

// Test-only SHA-256 P_hash. Use public one-shot HMAC calls and a
// contiguous A(i) || label || seed input for the native server fixture.
fn vt12_expand(key,kn,label,ln,seed,sn,out,n,w) {
    let d=w+128;
    cr_copy(w+32,label,ln);
    cr_copy(w+32+ln,seed,sn);
    if !crypto_hmac_sha256(key,kn,w+32,ln+sn,w) {return 0;}
    let at=0;
    while at<n {
        if !crypto_hmac_sha256(key,kn,w,32+ln+sn,d) {return 0;}
        let take=n-at;
        if take>32 {take=32;}
        cr_copy(out+at,d,take);
        at=at+take;
        if at<n {
            if !crypto_hmac_sha256(key,kn,w,32,d) {return 0;}
            cr_copy(w,d,32);
        }
    }
    return 1;
}

// Build one signed, coalesced Ed25519/X25519 server flight from the
// local test CA fixtures. The two negative cases independently alter
// the leaf signature and the signed ServerKeyExchange.
fn vt12_signed(s,h,p,mode) {
    let m=p+5;
    cr_store32be(m,0x02000031);ct13_put16(m+4,0x0303);
    cr_fill(m+6,66,32);
    if crypto_unhex("00cca9000009ff0100010000170000",30,m+38,15)!=15 {return 101;}
    let cert=m+53;
    let cn=trace_ed(cert+10);
    if cn<1 {return 102;}
    cr_store32be(cert,0x0b000006+cn);
    ct13_put24(cert+4,cn+3);ct13_put24(cert+7,cn);
    let ske=cert+10+cn;
    cr_store32be(ske,0x0c000068);
    cr_store32be(ske+4,0x03001d20);
    let secret=cr_fill(p+2048,0x37,32);
    let signed=p+2112;
    if !crypto_x25519_public(secret,ske+8) {return 103;}
    cr_copy(signed,nt_hello_random(h),32);
    cr_copy(signed+32,m+6,32);
    cr_copy(signed+64,ske+4,36);
    cr_store32be(ske+40,0x08070040);
    if !crypto_ed25519_sign(trace_private(p+2080),signed,100,ske+44) {return 104;}
    if mode==1 {store8(ske-1,load8(ske-1)^1);}
    if mode==2 {store8(ske+107,load8(ske+107)^1);}
    if crypto_unhex("0d00000801010002080700000e000000",32,ske+108,16)!=16 {return 105;}
    let server=ske+124-m;
    store8(p,22);ct13_put16(p+1,0x0303);ct13_put16(p+3,server);
    let got=nt12_feed(s,p,server+5);
    if mode {
        if got== -1 && vt12_terminal(s) {return 0;}
        return 106;
    }
    if got!=server+5 || nt12_ready(s) || nt12_output_size(s)!=97 || !vt12_zero(nt12_work(s),2560) {
        return 107;
    }

    // Reconstruct the EMS transcript using only wire bytes. Derive and
    // check the client's Finished without reading the session's keys.
    let wire=nt12_output(s);
    let tmp=p+16384;
    if !vt12_bytes(wire,22,"16030300070b00000300000016030300251000002120",tmp)
        || !vt12_bytes(wire+54,11,"1403030001011603030020",tmp) {return 108;}
    let transcript=p+4096;
    let n=nt_hello_size(h);
    cr_copy(transcript,nt_hello_bytes(h),n);
    cr_copy(transcript+n,m,server);n=n+server;
    cr_copy(transcript+n,wire+5,7);cr_copy(transcript+n+7,wire+17,37);n=n+44;
    let hash=p+2304;let shared=hash+32;let master=shared+32;let keys=master+48;
    let seed=keys+88;let aad=seed+64;let finished=aad+16;let check=finished+16;
    cr_copy(seed,m+6,32);cr_copy(seed+32,nt_hello_random(h),32);
    if !crypto_x25519(secret,wire+22,shared) || !crypto_sha256(transcript,n,hash)
        || !vt12_expand(shared,32,"extended master secret",22,hash,32,master,48,tmp)
        || !vt12_expand(master,48,"key expansion",13,seed,64,keys,88,tmp)
        || !vt12_expand(master,48,"client finished",15,hash,32,check,12,tmp) {return 109;}
    if crypto_unhex("00000000000000001603030010",26,aad,13)!=13
        || !crypto_chacha20poly1305_open(keys,keys+64,aad,13,wire+65,16,wire+81,finished)
        || cr_load32be(finished)!=0x1400000c || !crypto_equal(finished+4,check,12) {return 110;}
    cr_copy(transcript+n,finished,16);
    cr_copy(p,wire+54,11);
    if !nt12_drain(s,97) || !crypto_sha256(transcript,n+16,hash)
        || !vt12_expand(master,48,"server finished",15,hash,32,finished+4,12,tmp)
        || !crypto_chacha20poly1305_seal(keys+32,keys+76,aad,13,finished,16,p+11,p+27)
        || nt12_feed(s,p,43)!=43 || !nt12_ready(s) || nt12_suite(s)!=0xcca9 {return 111;}
    return 0;
}
fn vt12_native_peer(t,p) {
    let mode=0;
    while mode<3 {
        let h=nt_hello_new("server.test",11,t,1800000000,0,0x0303,0x0303,0xcca9,29);
        let s=nt12_new(h);
        if !s {return 100;}
        let code=vt12_signed(s,h,p,mode);
        nt12_free(s);
        nt_hello_free(h);
        crypto_wipe(p,65536);
        if code {return code;}
        mode=mode+1;
    }
    return 0;
}

fn main() {
    let p=cr_alloc(65536);
    let s=cr_alloc(nt12_size());
    if !p || !s {return 255;}
    let code=vt12_vectors(s,p);
    if !code {
        let size=trace_root(p);
        let trust=tls_trust_der(p,size);
        if !trust {return 254;}
        code=vt12_negotiation(trust,p);
        if !code {code=vt12_native_peer(trust,p);}
        tls_trust_free(trust);
    }
    if !code {code=vt12_lists(p);}
    if !code {code=vt12_limits(s,p,0xc02f);}
    if !code {code=vt12_limits(s,p,0xc02c);}
    if !code {code=vt12_limits(s,p,0xcca9);}
    nt12_free(s);
    cr_free(p,65536);
    return code;
}
