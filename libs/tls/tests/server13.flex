// Standalone protocol tests. The two test roots are disposable, and all
// client/server leaf keys are deliberately public fixtures (01..20 hex).
// Never install a fixture root or reuse these credentials.
import "../server-hello.flex";
import "../server13.flex";
import "../../../tests/https-server/fixtures.flex";

// Ed25519 clientAuth leaf and issuer. The issuer private key was discarded.
fn s13t_root(p) {
    return crypto_unbase64("MIIBRjCB+aADAgECAgEBMAUGAytlcDAZMRcwFQYDVQQDDA5GaXh0dXJlIFRMUyBDQTAeFw0yNTAxMDEwMDAwMDBaFw0zNTAxMDEwMDAwMDBaMBkxFzAVBgNVBAMMDkZpeHR1cmUgVExTIENBMCowBQYDK2VwAyEAKofuPGGBAlqYhJsM4PgyJA/MTKVUKJs5vO95WHeLriSjZjBkMBIGA1UdEwEB/wQIMAYBAf8CAQAwDgYDVR0PAQH/BAQDAgEGMB0GA1UdDgQWBBT1mCfmRKOl+x/ouiCe/PaVmaANajAfBgNVHSMEGDAWgBT1mCfmRKOl+x/ouiCe/PaVmaANajAFBgMrZXADQQAljvzL0P7rMsBamZJ/K3hhtCdkt69IG+cG61nbzAX33d7NvkKJ8za/qfXNbZjTcoccBBpZ8PUH9+MMGPXAAqIB",440,p,330);
}
fn s13t_leaf(p) {
    return crypto_unbase64("MIIBVjCCAQigAwIBAgIBAjAFBgMrZXAwGTEXMBUGA1UEAwwORml4dHVyZSBUTFMgQ0EwHhcNMjUwMTAxMDAwMDAwWhcNMzUwMTAxMDAwMDAwWjAZMRcwFQYDVQQDDA5GaXh0dXJlIGNsaWVudDAqMAUGAytlcAMhAHm1Vi6P5lT5QHixEuipi6eQH4U65pW+1+DjkQutBJZko3UwczAMBgNVHRMBAf8EAjAAMA4GA1UdDwEB/wQEAwIHgDAdBgNVHQ4EFgQUThzxuxUgzQ2ame4fSudSFkfdalMwHwYDVR0jBBgwFoAU9Zgn5kSjpfsf6Lognvz2lZmgDWowEwYDVR0lBAwwCgYIKwYBBQUHAwIwBQYDK2VwA0EAO/7tX90mzg09UZ1QQEPMNDUlCCP195bAJ0vu66e0cdmUF2npt74F5oeLCqMepBmgyJ83zkLFC9hse2w++CznDQ==",464,p,346);
}

fn s13t_zero(p,n) {
    let i=0;
    while i<n {
        if load64(p+i) {return 0;}
        i=i+8;
    }
    return i==n;
}
fn s13t_failed(s) {
    return nts13_failed(s) && !nts13_ready(s) && !nts13_resumed(s) && !nts13_fingerprint(s) &&
        !nts13_data(s) && !nts13_output(s) && !nts13_drain(s,0) && !nts13_consume(s,0) &&
        !nts13_write(s,"x",1) && !nts13_close(s) && !nts13_key_update(s,0) && !nts13_eof(s) &&
        nts13_feed(s,0,0)== -1 && s13t_zero(s+8,ct13_size()-8);
}
fn s13t_reject(s,p,n) {return nts13_feed(s,p,n)== -1 && s13t_failed(s);}
fn s13t_to_client(s,c) {
    let n=nts13_output_size(s);
    return n && nt13_feed(c,nts13_output(s),n)==n && nts13_drain(s,n);
}
fn s13t_to_server(s,c) {
    let n=nt13_output_size(c);
    return n && nts13_feed(s,nt13_output(c),n)==n && nt13_drain(c,n);
}

// Send an authenticated handshake fragment, splitting both the wire
// header and the tag across calls. No state transition before the tag.
fn s13t_handshake(s,c,p,n,reject) {
    let phase=load64(s);
    if !nt13_seal(c,22,p,n) {return 0;}
    let q=nt13_output(c);
    let len=nt13_output_size(c);
    if nts13_feed(s,q,2)!=2 || nts13_feed(s,q+2,len-3)!=len-3 || phase!=load64(s) ||
        nts13_ready(s) || nts13_fingerprint(s) || nts13_data(s) || nts13_output(s) {return 0;}
    if reject {return s13t_reject(s,q+len-1,1);}
    return nts13_feed(s,q+len-1,1)==1 && nt13_drain(c,len);
}

// Let the native client authenticate the new server through CertificateVerify.
// Check server Finished separately so this test client can send a nonempty
// certificate, sign the exact transcript and vary fragmentation boundaries.
fn s13t_server_flight(s,c,p) {
    let n=nts13_output_size(s);
    let d=nt13_width(s);
    let left=n-26-d;
    if left<=0 || nts13_ready(s) || nts13_resumed(s) || nts13_fingerprint(s) || nts13_close(s) ||
        nts13_key_update(s,1) || nts13_write(s,p,1) || nts13_feed(s,p,1)!=0 ||
        nts13_drain(s,-1) || nts13_drain(s,n+1) || !s13t_zero(nts13_private(s),32) ||
        !s13t_zero(nt13_shared(s),32) || !s13t_zero(ct13_master(s),48) ||
        !s13t_zero(nt13_app(s)+48,48) || !s13t_zero(ct13_work(s),384) {return 1;}
    while left {
        let k=1+left%17;
        if k>left {k=left;}
        if nt13_feed(c,nts13_output(s),k)!=k || !nts13_drain(s,k) {return 2;}
        left=left-k;
    }
    let hdr=nts13_output(s);
    let m=ct13_clear(c);
    if load64(c)!=6 || nts13_output_size(s)!=26+d || load8(hdr)!=23 || ct13_u16(hdr+3)!=21+d ||
        !nt13_aead(c,ct13_rx(c),hdr,21+d,1) || load8(m+4+d)!=22 || load8(m)!=20 ||
        ct13_u24(m+1)!=d || !nt13_finished(c,ct13_rx(c),p) || !crypto_equal(p,m+4,d) ||
        !nt13_append(c,m,4+d) || !nts13_drain(s,26+d) {return 3;}
    if !nt13_hash(c,p) || !nt13_hash(s,p+48) || !crypto_equal(p,p+48,d) ||
        !nt13_application_keys(c) || !crypto_equal(nt13_app(c),nt13_app(s),d) ||
        !crypto_equal(nt13_app(c)+48,nt13_secret(ct13_tx(s)),d) ||
        !crypto_equal(nt13_secret(ct13_tx(c)),nt13_secret(ct13_rx(s)),d) {return 4;}
    // A plaintext compatibility CCS does not change the transcript.
    let ccs=crypto_unhex("140303000101",12,p,6);
    if ccs!=6 || nts13_feed(s,p,6)!=6 || !nt13_hash(s,p) || !crypto_equal(p,p+48,d) {return 5;}
    return 0;
}

// Maximal write counter, requested update, deferred wire suffix, echo
// from borrowed plaintext, explicit erasure, then a half-close.
fn s13t_exchange(s,c,p) {
    store64(ct13_tx(s),16777214);store64(ct13_rx(c),16777214);
    if nts13_key_update_needed(s) || !nts13_write(s,"x",1) || !nts13_key_update_needed(s) ||
        !s13t_to_client(s,c) || !nt13_consume(c,1) || nts13_write(s,"x",1) ||
        nts13_key_update(s,2) || !nts13_key_update(s,1) || !s13t_to_client(s,c) ||
        !s13t_to_server(s,c) || load64(ct13_tx(s)) || load64(ct13_rx(s)) {return 1;}
    // This KeyUpdate crosses records. The following record uses the new
    // key and must stay with the caller until the response is drained.
    cr_store32be(p,0x18000001);store8(p+4,1);
    if !nt13_seal(c,22,p,3) || !s13t_to_server(s,c) || load64(s+48)!=3 ||
        !nt13_seal(c,22,p+3,2) || !nt13_next_key(c,ct13_tx(c)) {return 2;}
    let n=nt13_output_size(c);
    cr_copy(p,nt13_output(c),n);
    if !nt13_drain(c,n) || !nt13_write(c,"record",6) {return 3;}
    let size=nt13_output_size(c);
    cr_copy(p+n,nt13_output(c),size);
    if !nt13_drain(c,size) || nts13_feed(s,p,n+size)!=n || nts13_data(s) ||
        nts13_write(s,"x",1) || nts13_feed(s,p+n,size) || !s13t_to_client(s,c) ||
        nt13_output(c) || nts13_feed(s,p+n,size)!=size || nts13_data_size(s)!=6 {return 4;}
    let data=nts13_data(s);
    if !crypto_equal(data,"record",6) || nts13_write(s,data+1,5) ||
        !nts13_write(s,data,6) || nts13_consume(s,7) || !nts13_consume(s,2) ||
        load8(data) || load8(data+1) || nts13_data(s)!=data+2 || !s13t_to_client(s,c) ||
        !crypto_equal(nt13_data(c),"record",6) || !nt13_consume(c,6) ||
        nts13_feed(s,p,1) || !nts13_consume(s,4) || nts13_data(s) {return 5;}
    if !nts13_close(s) || !s13t_to_client(s,c) || !nt13_eof(c) || nts13_close(s) ||
        !s13t_zero(ct13_tx(s),96) || !s13t_zero(nt13_secret(ct13_tx(s)),48) ||
        !nt13_key_update(c,1) || !s13t_to_server(s,c) || nts13_output(s) ||
        !nt13_write(c,"late",4) || !s13t_to_server(s,c) || !crypto_equal(nts13_data(s),"late",4) ||
        !nts13_consume(s,4) || nts13_write(s,p,1) {return 6;}
    if !nt13_close(c) || !s13t_to_server(s,c) || !nts13_peer_closed(s) || !nts13_eof(s) ||
        !s13t_zero(ct13_rx(s),96) || !s13t_zero(nt13_secret(ct13_rx(s)),48) ||
        nts13_feed(s,p,1) || nts13_failed(s) {return 7;}
    return 0;
}

fn s13t_client_auth(s,c,p,mode) {
    let d=nt13_width(c);
    let msg=p+1024;
    let fingerprint=p+1280;
    let leaf=s13t_leaf(p+11);
    if leaf<1 || !crypto_sha256(p+11,leaf,fingerprint) {return 1;}
    let n=leaf+13;
    ct13_header(p,11,n);store8(p+4,0);ct13_put24(p+5,n-8);
    ct13_put24(p+8,leaf);ct13_put16(p+n-2,0);
    if mode==5 {
        // A syntactically valid Finished cannot omit the certificate.
        ct13_header(p,20,d+4);
        return !s13t_handshake(s,c,p,d+4,1);
    }
    if !s13t_handshake(s,c,p,2,0) || load64(s+48)!=2 {return 2;}
    if mode==6 {return !s13t_reject(s,p,crypto_unhex("140303000101",12,p,6));}
    if mode==7 {return nts13_eof(s) || !s13t_failed(s);}
    if !s13t_handshake(s,c,p+2,n-2,0) || load64(s)!=5 || nts13_fingerprint(s) ||
        !crypto_equal(nts13_leaf(s),fingerprint,32) || !nt13_append(c,p,n) {return 3;}
    if mode==4 {
        ct13_header(p,20,d+4);
        return !s13t_handshake(s,c,p,d+4,1);
    }
    cr_fill(msg,32,64);
    cr_copy(msg+64,"TLS 1.3, client CertificateVerify",33);
    if mode==1 {cr_copy(msg+64,"TLS 1.3, server CertificateVerify",33);}
    store8(msg+97,0);
    ct13_header(p,15,72);ct13_put16(p+4,0x0807);ct13_put16(p+6,64);
    if !nt13_hash(c,msg+98) || !crypto_ed25519_sign(trace_private(p+1408),msg,98+d,p+8) ||
        !nt13_append(c,p,72) {return 4;}
    if mode==1 {return !s13t_handshake(s,c,p,72,1);}
    let fin=p+72;
    ct13_header(fin,20,4+d);
    if !nt13_finished(c,ct13_tx(c),fin+4) {return 5;}
    // Coalesce the complete CertificateVerify with half a Finished
    // header. No fingerprint or ready state until its final byte.
    if !s13t_handshake(s,c,p,74,0) || load64(s)!=6 || load64(s+48)!=2 ||
        nts13_fingerprint(s) || !s13t_zero(ct13_certs(s),1088) {return 6;}
    if mode==2 {store8(fin+3+d,load8(fin+3+d)^1);}
    if mode==3 {store8(fin+4+d,24);}
    if !s13t_handshake(s,c,fin+2,2+d+(mode==3),mode!=0) {return 7;}
    if mode {return 0;}
    if !nts13_ready(s) || nts13_resumed(s) || !nts13_fingerprint(s) ||
        !crypto_equal(nts13_fingerprint(s),fingerprint,32) || nts13_output(s) ||
        !s13t_zero(ct13_transcript(s),2048) || !s13t_zero(nt13_app(s),96) ||
        !s13t_zero(nt13_control(s),64) || !s13t_zero(nts13_saved(s),48) ||
        !nt13_pair(c,nt13_app(c)) || !nt13_advance(c,20,0,1) {return 8;}
    let code=s13t_exchange(s,c,p);
    if code {return 8+code;}
    return 0;
}

fn s13t_pair(config,trust,p,suite,mode) {
    let group=29;
    if suite==0x1302 {group=23;}
    let ch=nt_hello_new("server.test",11,trust,1800000000,3,772,772,suite,group);
    let h=nts_hello_new(config,1800000000);
    if !ch || !h || !nts_parse(h,nt_hello_bytes(ch),nt_hello_size(ch)) {return 1;}
    let c=nt13_new(ch);
    let s=nts13_new(h);
    if !c || !s || load64(s)!=4 || !s13t_zero(nts13_saved(s),48) ||
        !crypto_equal(nts_hello(h),nt_hello_bytes(ch),nt_hello_size(ch)) {return 2;}
    let code=s13t_server_flight(s,c,p);
    if code {return 2+code;}
    code=s13t_client_auth(s,c,p,mode);
    nts13_free(s);nt13_free(c);nts_hello_free(h);nt_hello_free(ch);
    if code {return 7+code;}
    return 0;
}

// Fresh authenticated receive epochs for malformed record cases. A bad
// message is still encrypted and tagged correctly unless testing the tag.
fn s13t_malformed(s,c,p,mode) {
    cr_fill(p,0,128);
    let kind=22;let size=5;
    ct13_header(p,24,5);
    if mode==0 {kind=0;size=0;} // all padding, missing content type
    if mode==1 {size=0;} // empty handshake
    if mode==2 {store8(p+4,2);}
    if mode==3 {size=6;store8(p+5,24);} // crosses traffic epochs
    if mode==4 || mode==5 {
        if !nt13_seal(c,22,p,3) || !s13t_to_server(s,c) {return 0;}
        kind=23;
        if mode==5 {kind=21;size=2;ct13_put16(p,0x0100);}
    }
    if mode==6 {kind=20;size=1;store8(p,1);} // protected CCS
    if mode==7 {kind=21;size=2;ct13_put16(p,0x0228);}
    if mode==8 {ct13_header(p,4,18);size=18;} // client cannot send tickets
    if mode==9 {ct13_header(p,1,100);} // renegotiation
    if mode==10 {store64(s,6);kind=23;}
    if mode==11 {store64(s,4);ct13_header(p,11,262145);}
    if mode==12 {store64(s,5);ct13_header(p,15,1033);}
    if mode==13 {store64(s,6);ct13_header(p,20,4+nt13_width(s)-1);}
    if mode==14 {store64(s,6);kind=21;size=2;ct13_put16(p,0x0100);}
    if mode==15 || mode==16 {
        let n=crypto_unhex("140303000101",12,p,6);
        if mode==16 {store64(s,6);store8(p+5,2);}
        return n==6 && s13t_reject(s,p,n);
    }
    if mode==17 {return s13t_reject(s,p,crypto_unhex("160303000101",12,p,6));}
    if mode==18 {kind=25;}
    if mode>=19 && mode<=25 {kind=23;}
    if mode==26 {size=3;} // incomplete handshake at EOF
    if mode==27 {kind=21;size=2;ct13_put16(p,0x015a);} // user_canceled
    if mode==28 {return s13t_reject(s,s,1);}
    if mode==29 {return s13t_reject(s,nts13_hello(s),1);}
    if mode==30 {return s13t_reject(s,p,-1);}
    if mode==31 {return s13t_reject(s,0,1);}
    if mode==32 {kind=21;size=4;cr_store32be(p,0x01000100);}
    if mode==33 {kind=21;size=2;ct13_put16(p,0x0000);}
    if !nt13_seal(c,kind,p,size) {return 0;}
    let q=nt13_output(c);let n=nt13_output_size(c);
    if mode==19 {store64(ct13_rx(s),16777216);}
    if mode==20 {ct13_put16(q+1,0x0301);}
    if mode==21 {ct13_put16(q+3,16402);}
    if mode==22 {store8(q+n-1,load8(q+n-1)^1);}
    if mode==23 { // replay must fail after the first authenticated delivery
        if nts13_feed(s,q,n)!=n || nts13_data_size(s)!=size || !nts13_consume(s,size) {return 0;}
    }
    if mode>=24 && mode<=27 {
        if mode==24 {n=3;}
        if mode==25 {n=n-1;}
        return nts13_feed(s,q,n)==n && !nts13_eof(s) && s13t_failed(s);
    }
    return s13t_reject(s,q,n);
}
fn s13t_bad_records(h,p) {
    let mode=0;
    while mode<=33 {
        let c=ct13_new(0);let s=ct13_new(1);
        if !c || !s {return 1;}
        let suite=0x1301+mode%3;
        store64(s+16,suite);store64(c+16,suite);
        store64(s,8);store64(s+96,1);store64(s+120,h);
        cr_fill(nts13_leaf(s),0x55,32);cr_fill(nts13_saved(s),0x66,48);
        let seed=cr_fill(p+512,mode+1,48);
        if !nt13_install(s,ct13_rx(s),seed) || !nt13_install(c,ct13_tx(c),seed) {return 2;}
        let ok=s13t_malformed(s,c,p,mode);
        nts13_free(s);nt13_free(c);
        if !ok {return 3+mode;}
        mode=mode+1;
    }
    return 0;
}

// A synthetic 16-entry chain ends at the very last legal byte. Verify
// all 16 full-sized records, the exact transcript and both queue limits.
fn s13t_maximum(s,c,p) {
    let m=ct13_msg(s);let original=ct13_msg(c);let der=ct13_certs(s);
    cr_fill(der,0x5a,262144);
    let i=0;
    while i<16 {
        store64(p+16*i,der);store64(p+16*i+8,1);
        i=i+1;
    }
    store64(p+8,262042);
    if nts13_certificate(m,p,16) || nts13_certificate(m,p,17) || nts13_certificate(m,p,0) {return 1;}
    store64(p+8,262041);
    if nts13_certificate(m,p,16)!=262144 || load8(m)!=11 || ct13_u24(m+1)!=262140 ||
        load8(m+4) || ct13_u24(m+5)!=262136 || ct13_u24(m+8)!=262041 ||
        load8(m+262141)!=0x5a || ct13_u16(m+262142) {return 2;}
    cr_copy(original,m,262144);
    store64(s+16,0x1303);store64(c+16,0x1303);
    let key=cr_fill(p+1024,0xa9,32);
    if !nt13_install(s,ct13_tx(s),key) || !nt13_install(c,ct13_rx(c),key) ||
        !nts13_send(s,m,262144) || nts13_output_size(s)!=16*16406 || !s13t_zero(m,262144) ||
        !crypto_sha256(original,262144,p) || !nt13_hash(s,p+32) || !crypto_equal(p,p+32,32) {return 3;}
    i=0;
    while i<16 {
        let q=nts13_output(s)+i*16406;
        if load8(q)!=23 || ct13_u16(q+1)!=0x0303 || ct13_u16(q+3)!=16401 ||
            !nt13_aead(c,ct13_rx(c),q,16401,1) || load8(ct13_clear(c)+16384)!=22 ||
            !crypto_equal(ct13_clear(c),original+i*16384,16384) {return 4;}
        i=i+1;
    }
    if nts13_fragment(s,p,7819) || !nts13_fragment(s,p,7818) || nts13_output_size(s)!=270336 ||
        !nts13_drain(s,8192) || nts13_fragment(s,p,1) || !nts13_drain(s,262144) ||
        nts13_output(s) || load64(ct13_tx(s))!=17 {return 5;}
    return 0;
}
fn s13t_bad_share(config,trust,group) {
    let ch=nt_hello_new("server.test",11,trust,1800000000,1,772,772,0x1303,group);
    let h=nts_hello_new(config,1800000000);
    if !ch || !h {return 0;}
    // The pinned client puts key_share last. Retain the SEC1 tag.
    let bytes=32;
    if group==23 {bytes=64;}
    cr_fill(nt_hello_bytes(ch)+nt_hello_size(ch)-bytes,0,bytes);
    let ok=nts_parse(h,nt_hello_bytes(ch),nt_hello_size(ch)) && !nts13_new(h);
    nts_hello_free(h);nt_hello_free(ch);
    return ok;
}

fn main() {
    let p=cr_alloc(32768);
    if !p {return 1;}
    let id=tsh_identity(p);
    let trust=tls_trust_der(p,trace_root(p));
    let auth=tls_trust_der(p,s13t_root(p));
    let config=tls_server_config(id);
    if !config || !trust || !auth || !tls_server_client_auth(config,auth) {return 2;}
    let code=s13t_pair(config,trust,p,0x1301,0);
    if !code {code=s13t_pair(config,trust,p,0x1303,0);}
    let mode=0;
    while !code && mode<=7 {
        code=s13t_pair(config,trust,p,0x1302,mode);
        if code {code=code+24*mode;}
        mode=mode+1;
    }
    if !code && (!s13t_bad_share(config,trust,23) || !s13t_bad_share(config,trust,29)) {code=192;}
    let h=nts_hello_new(config,1800000000);
    if !code && (!h || nts13_new(h) || nts13_new(0) || nts13_feed(0,0,0)!= -1) {code=193;}
    if !code {
        code=s13t_bad_records(h,p);
        if code {code=code+193;}
    }
    nts_hello_free(h);
    if !code {
        let s=ct13_new(1);let c=ct13_new(0);
        if !s || !c {return 231;}
        code=s13t_maximum(s,c,p);
        nts13_free(s);nt13_free(c);
        if code {code=code+231;}
    }
    tls_server_config_free(config);tls_identity_free(id);
    tls_trust_free(auth);tls_trust_free(trust);
    cr_free(p,32768);
    return code;
}
