// Local public-only fixtures made with the generator in tests/https/verify.py.
// An RSA-2048 CA signs the P-384 leaf with PSS/SHA-384. Its CertificateVerify
// signature covers an un-hashed binary message. No private keys are required.
import "../verify.flex";
import "../../crypto/tests/fixtures/tls13.flex";

fn tv_fixture_root(p) {
    return crypto_unbase64("MIIDFzCCAf+gAwIBAgIBZDANBgkqhkiG9w0BAQsFADAbMRkwFwYDVQQDDBBWZXJpZmllciBUZXN0IENBMB4XDTI1MDEwMTAwMDAwMFoXDTMwMDEwMTAwMDAwMFowGzEZMBcGA1UEAwwQVmVyaWZpZXIgVGVzdCBDQTCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBAL4CQCAWTuaJ/o3ctmFqC+fPOQZzLs7e3H3mR2t9eeJqzfSh+t7yq1wdCQFepBDeFEk6ry24eTnarEmXyQEiqQ2et2Evpqd2XzdWYyzq70iswLurx4gMmHp6wlnKJ0qqcvyCblorg9/s8UNGV8SuCKY8hVziNYCpWQ7ALNKCkZezobiH1zJ9TczmKTtxRiaH7LSLKedwfMLykCP5zq3yHIpMxQ7tTAifKRR0GSthZlozjdSb/iYWKBansTlealBONVnlKJ5hSn4Dbx0uE8uaWf1fLCUYOlVcGFj57+ZqUWTixwGPDSlgc5gYgrJ+FeJpEAkHOQxp59OD30Vxvtu+o2UCAwEAAaNmMGQwEgYDVR0TAQH/BAgwBgEB/wIBADAOBgNVHQ8BAf8EBAMCAQYwHQYDVR0OBBYEFNkaysutTkmvHn5ESl4kcryn79i9MB8GA1UdIwQYMBaAFNkaysutTkmvHn5ESl4kcryn79i9MA0GCSqGSIb3DQEBCwUAA4IBAQAD4hgyzvamxyBuwXZtP7gZ92pezIAYI1Eh0HG0e+rNu4vWM83Bh5CuGfZdtENPub6JMhgyeomGvG9rQto2GjrXD5RynSqerm+ce5JKh+JavKaeXYQHBtxFb7ubsfE2JIt3TWY5+dvn5V3LejUQjof/T60B5gzDtvpqPc8zQnNB4pqtlkVjsdi2ZmPKqDg4ejHriVQhiEyT/iS6zJIN7fC9cKg1Giui+r2KIRpZDx/Yh5XE4oooT4OK6TbvWNTXhxE6dD3ykpSfRTBWxpWp3zyZRdQNcsOjsZPj2cJW+uyq/Kjp6tnAO7chx0LM+H91350LI0dnDFzMdyGN8xuZqHK4",1060,p,1024);
}
fn tv_fixture_leaf(p) {
    return crypto_unbase64("MIIDMTCCAeWgAwIBAgIBZTBBBgkqhkiG9w0BAQowNKAPMA0GCWCGSAFlAwQCAgUAoRwwGgYJKoZIhvcNAQEIMA0GCWCGSAFlAwQCAgUAogMCATAwGzEZMBcGA1UEAwwQVmVyaWZpZXIgVGVzdCBDQTAeFw0yNTAxMDEwMDAwMDBaFw0zMDAxMDEwMDAwMDBaMB0xGzAZBgNVBAMMElZlcmlmaWVyIFRlc3QgTGVhZjB2MBAGByqGSM49AgEGBSuBBAAiA2IABJZKLMo53+5AlOjDEVqLWJuEtUmOW5WkzHOAMvX2NXTDDDySZXFOKw/vb6nU6CHvcJ1MrOMs3A3vPMZvS3avx28bfbA9LJQMKkA6jdA0dMCXlYyefHeZayVF/mpiBtBl3aOBwzCBwDAMBgNVHRMBAf8EAjAAMA4GA1UdDwEB/wQEAwIHgDAdBgNVHQ4EFgQUMtBH7x6E+3x36AMhgpbNvYHGRIYwHwYDVR0jBBgwFoAU2RrKy61OSa8efkRKXiRyvKfv2L0wEwYDVR0lBAwwCgYIKwYBBQUHAwEwSwYDVR0RBEQwQoIUc2VydmljZS5leGFtcGxlLnRlc3SCEiouc3ZjLmV4YW1wbGUudGVzdIcEwAACIocQIAENuAAAAAAAAAAAAAAAQjBBBgkqhkiG9w0BAQowNKAPMA0GCWCGSAFlAwQCAgUAoRwwGgYJKoZIhvcNAQEIMA0GCWCGSAFlAwQCAgUAogMCATADggEBAF+D4HQXZXHbR+lOiILeJbEjy078+6zdiO1FILC4ApLu7T+mVW9+6YPvDQOvBXbOTnf9qfNsw7pZesuJAnyzcqwI8mhiPs6SHRH9zYDMhJb4PFBeWKGSZpRKvhIXNyNlgD8xyoqwQ6pp3EFk69KvubmEUnLiWFcK0Hks+p3jlSN4yAAc/x8+DABXwqi3inbDvu5+6vBCCUiTh1/n7Thxnm3HKmoy0cL/e2QLqy81teLx6WdNTTKYDeK/1kSEx0qJeFqUGWmOzrTtbKtf9NRWQwOH197Nw7SGr50VyXvS4MlpeZIAzOgXSXn3Rgq5IT5t05RIYhEvPrKJ3aHzPZ6AevI=",1096,p,1024);
}
fn tv_fixture_sig(p) {
    return crypto_unbase64("MGUCMQCn+Lm9XxmDM1HoCsDWa96iXDNt2hro/71Ujq+4ILsf3uTDUe0E97l67nWl0cXeytUCMFAjRw+oGTbpP43Je+viayDcL8NRJpimdDKe0IHjbOWMl9GPW5/sRNEDISh6uDpSEg==",140,p,1024);
}

fn tv_test_names() {
    if tls_verify_identity("service.example.test",20)!=1 || tls_verify_identity("localhost",9)!=1 ||
       tls_verify_identity("192.0.2.34",10)!=2 || tls_verify_identity("::",2)!=2 ||
       tls_verify_identity("::ffff:192.0.2.34",17)!=2 {return 1;}
    if tls_verify_identity(0,0) || tls_verify_identity(0,1) || tls_verify_identity(1,-1) ||
       tls_verify_identity(1,254) || tls_verify_identity(0x7ffffffffffffff0,17) ||
       tls_verify_identity("*.a.test",8) || tls_verify_identity("a.\0test",7) ||
       tls_verify_identity("[::1]",5) || tls_verify_identity(":::1",4) ||
       tls_verify_identity("01.2.3.4",8) || tls_verify_identity("256.2.3.4",9) {return 2;}
    return 0;
}

fn tv_test_algorithms(p) {
    // Both nested hash identifiers may independently omit their NULL.
    if crypto_unhex("06092a864886f70d01010a3030a00d300b0609608648016503040201a11a301806092a864886f70d010108300b0609608648016503040201a203020120",122,p,65)!=61 ||
       tv_signature_algorithm(p,p+61)!=0x0804 {return 25;}
    if crypto_unhex("06092a864886f70d01010a3032a00d300b0609608648016503040202a11c301a06092a864886f70d010108300d06096086480165030402020500a203020130",126,p,65)!=63 ||
       tv_signature_algorithm(p,p+63)!=0x0805 {return 26;}
    if crypto_unhex("06092a864886f70d01010a3032a00f300d06096086480165030402020500a11a301806092a864886f70d010108300b0609608648016503040202a203020130",126,p,65)!=63 ||
       tv_signature_algorithm(p,p+63)!=0x0805 {return 27;}
    // SHA-384 with MGF1/SHA-384 and a 48-byte salt.
    if crypto_unhex("06092a864886f70d01010a3034a00f300d06096086480165030402020500a11c301a06092a864886f70d010108300d06096086480165030402020500a203020130",130,p,65)!=65 ||
       tv_signature_algorithm(p,p+65)!=0x0805 {return 3;}
    let i=0;
    while i<65 {
        if tv_signature_algorithm(p,p+i) {return 4;}
        i=i+1;
    }
    store8(p+57,1);
    if tv_signature_algorithm(p,p+65) {return 5;}
    store8(p+57,2);store8(p+64,32);
    if tv_signature_algorithm(p,p+65) {return 6;}
    store8(p+10,5);store8(p+11,5);store8(p+12,0);
    if tv_signature_algorithm(p,p+13) || !tv_anchor_algorithm(p,p+13) {return 7;}
    if tv_serial("\0",1,0) || !tv_serial("\0",1,1) || tv_serial("\0\0",2,1) {return 8;}
    if tv_anchor_time(24,"20491231235959Z",15)!=2524607999 ||
       tv_anchor_time(24,"19500101000000Z",15)!= -631152000 ||
       tv_anchor_time(24,"19491231235959Z",15)!=0x8000000000000000 ||
       tv_anchor_time(24,"20190229000000Z",15)!=0x8000000000000000 {return 9;}
    return 0;
}

fn tv_test_invalid(chain,t,key,check) {
    let host="service.example.test";
    let now=1800000000;
    cr_fill(key,165,1088);cr_fill(check,165,1088);
    if tls_verify_chain(chain,0,t,host,20,now,key) || tls_verify_chain(chain,17,t,host,20,now,key) ||
       tls_verify_chain(chain,1,0,host,20,now,key) || tls_verify_chain(0,1,t,host,20,now,key) ||
       tls_verify_chain(chain,1,t,host,20,now,0) || tls_verify_chain(chain,1,t,host,20,now,chain) ||
       tls_verify_chain(chain,1,t,host,20,now,load64(chain)) ||
       tls_verify_chain(chain,1,t,host,20,now,tls_trust_data(t,0)) ||
       tls_verify_chain(chain,1,t,host,20,now,host) ||
       tls_verify_chain(chain,1,t,host,20,now,0x7ffffffffffffc00) {return 10;}
    if tls_verify_chain(chain,1,t,host,20,1735689599,key) ||
       tls_verify_chain(chain,1,t,host,20,1893456001,key) ||
       tls_verify_chain(chain,1,t,"a.b.svc.example.test",20,now,key) ||
       tls_verify_chain(chain,1,t,"svc.example.test",16,now,key) ||
       tls_verify_chain(chain,1,t,"192.0.2.35",10,now,key) ||
       tls_verify_chain(chain,1,t,"::ffff:192.0.2.34",17,now,key) {return 11;}
    let n=load64(chain+8);
    store64(chain+8,1048577);
    if tls_verify_chain(chain,1,t,host,20,now,key) {return 12;}
    store64(chain+8,n-1);
    if tls_verify_chain(chain,1,t,host,20,now,key) {return 13;}
    store64(chain+8,n);
    let last=load64(chain)+n-1;
    store8(last,load8(last)^1);
    if tls_verify_chain(chain,1,t,host,20,now,key) {return 14;}
    store8(last,load8(last)^1);
    if !crypto_equal(key,check,1088) {return 15;}
    return 0;
}

fn tv_test_web(p) {
    let root=p;let leaf=p+1024;let chain=p+2048;let key=p+2305;
    let check=p+3400;let sig=p+4500;let msg=p+5600;
    let rn=tv_fixture_root(root);
    let n=tv_fixture_leaf(leaf);
    let sn=tv_fixture_sig(sig);
    if rn<1 || n<1 || sn<1 {return 16;}
    let t=tls_trust_der(root,rn);
    if !t {return 17;}
    store64(chain,leaf);store64(chain+8,n);
    store64(chain+16,root);store64(chain+24,rn);
    let code=tv_test_invalid(chain,t,key,check);
    if code {tls_trust_free(t);return code;}
    let ok=tls_verify_chain(chain,2,t,"SERVICE.Example.Test",20,1735689600,key) &&
           tls_verify_chain(chain,1,t,"a.svc.example.test",18,1893456000,key) &&
           tls_verify_chain(chain,1,t,"192.0.2.34",10,1800000000,key) &&
           tls_verify_chain(chain,1,t,"2001:0db8:0:0::42",17,1800000000,key);
    tls_trust_free(t);
    crypto_wipe(p,2304);
    if !ok || tls_verify_key_type(key)!=3 {return 18;}
    cr_copy(msg,"CertificateVerify\0signed bytes",30);
    store8(msg+24,255);
    if !tls_verify_signature(key,0x0503,msg,30,sig,sn) ||
       tls_verify_signature(0,0x0503,msg,30,sig,sn) ||
       tls_verify_signature(key,0x0503,0,30,sig,sn) ||
       tls_verify_signature(key,0x0503,msg,30,0,sn) ||
       tls_verify_signature(key,0x0403,msg,30,sig,sn) ||
       tls_verify_signature(key,0x0503,msg,29,sig,sn) ||
       tls_verify_signature(key,0x0503,msg,30,sig,sn+1) {return 19;}
    let i=104;
    while i<1088 {
        if load8(key+i) {return 20;}
        i=i+1;
    }
    return 0;
}

// Reuse the original TLS fixtures to exercise both short key formats.
fn tv_test_short(p) {
    let root=p;let leaf=p+1024;let chain=p+2048;let key=p+2304;
    let rn=trace_root(root);
    let t=tls_trust_der(root,rn);
    if !t {return 21;}
    store64(chain,leaf);store64(chain+8,trace_ec(leaf));
    let ok=tls_verify_chain(chain,1,t,"server.test",11,1800000000,key) && tls_verify_key_type(key)==2;
    store64(chain+8,trace_ed(leaf));
    ok=ok && tls_verify_chain(chain,1,t,"server.test",11,1800000000,key) && tls_verify_key_type(key)==4;
    tls_trust_free(t);
    if !ok {return 22;}
    let i=40;
    while i<1088 {if load8(key+i) {return 23;}i=i+1;}
    return 0;
}

fn main() {
    let p=cr_alloc(6144);
    if !p {return 24;}
    let code=tv_test_names();
    if !code {code=tv_test_algorithms(p);}
    if !code {code=tv_test_web(p);}
    if !code {code=tv_test_short(p);}
    cr_free(p,6144);
    return code;
}
