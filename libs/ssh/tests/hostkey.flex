// Offline test vectors and the optional driver for tests/ssh/hostkey.py.
import "../hostkey.flex";
import "../../crypto/base64.flex";

// RFC 8032 section 7.1 TEST 1, certified by a disposable ssh-keygen
// 2048-bit RSA CA using -t rsa-sha2-256 -h -n alpha.test,host.test
// -V 20250101000000Z:20310101000000Z -z 421 -I rfc8032.
// The raw signature begins with one zero byte for the RFC 8332 test.
fn shk_test_cert() {
    return "AAAAIHNzaC1lZDI1NTE5LWNlcnQtdjAxQG9wZW5zc2guY29tAAAAIAGJoFXMxXu1sHI4aV1ruIBtg1p0wQUDy8CB16t7YYcCAAAAINdamAGCsQq31Uv+08lkBzoO4XLz2qYjJa8CGmj3B1EaAAAAAAAAAaUAAAACAAAAB3JmYzgwMzIAAAAbAAAACmFscGhhLnRlc3QAAAAJaG9zdC50ZXN0AAAAAGd0hYAAAAAAcr0MAAAAAAAAAAAAAAAAAAAAARcAAAAHc3NoLXJzYQAAAAMBAAEAAAEBALt/MVuXIT/+canhGtjYK+JqZIoER2xYK0NHeL90XM6kJr9Hc1EbX+2G//vACVWYw8VepF6+URyNgXo7SwxFxFkhvEHem8rF/RErjN7J7tP8JSqg65InrJBkG6U4LlIgPpW1fV6clehO6lzjpVixOCVU4SRLaaShdnwnuUZnSDCFSxkLlxGdupJEydSsRmC9zL0MThsyKKmqQEKF6qUtbTmczxCaFWVKg0geplwigq7HlI9vwqQhzxdxW36w3f5DXv3D3Et3Jrl37fg2v1fz5DzSTJQXpPeOcdQLrL6jNPCGf8SPswV7mGaQMfx30YRLm7eN86Op9p/K3JO8z7faF6MAAAEUAAAADHJzYS1zaGEyLTI1NgAAAQAAy0BigO+wNZqvjTiHj1dBCp5LYYbUeLXIOiTIkJ1B95VXYJZgM9mS8v+xndvkG1WVu5pvJxdt6+/XWYULXRuH/AxojalN07znZISCS3xUULjGeARHRTgodEqwlXsJ3PoW//o6XD/thRBZRWnWEce6rrifecGdGvkELCaR14EYqLPq0J3xm617H9QxFrCdNncLnmkFXb7W+ehahXvpHk31SuClkStJYixIcCAkog+QBoPpi9Qr0oDYU46GPW8pNts9rV/f90Nt2R3ut3EKJrj2NAD68JygvOvqsYSa6wLjqp3hScEH49nmXH9xuqX+RTdazHHiyodnWV8kdqPfvdYc";
}
fn shk_test_envelopes(w) {
    if shk_name(0) || shk_blob_name(-1) || shk_name(9) {return 1;}
    let id=1;
    while id<=8 {
        let name=shk_blob_name(id);let alg=shk_name(id);
        let key=id-(id==4 || id==8);
        if shk_key_id(name,sw_len(name))!=key || !shk_binding(key,1+(id-1)%4,id) {return 2;}
        if id<=4 && shk_sig_id(alg,sw_len(alg))!=id {return 3;}
        if id>=5 && shk_sig_id(alg,sw_len(alg)) {return 4;}
        id=id+1;
    }
    if shk_sig_id("ssh-rsa",7) || shk_key_id("rsa-sha2-512",12)
        || shk_binding(3,3,4) || shk_binding(7,4,7) || shk_binding(5,1,1) {return 5;}
    let i=0;
    while i<256 {
        store8(w,0);store8(w+1,i);
        if shk_uint(w,2)!=(i>=128) || shk_uint(w+1,1)!=(i>0 && i<128) {return 6;}
        i=i+1;
    }
    if shk_plain_id(0,51) || shk_valid(0x7ffffffffffffff0,51) || shk_valid(w,32769)
        || shk_verify(0,w,5,w,5,w,5) || shk_verify(1,w,1,w,2049,0,0)
        || shk_verify(2,w,1,w,1,0,1) || shk_verify(3,w,1,w,1,w,-1)
        || shk_cert_authority(w,1,"host.test",0,0) || shk_subject(w,1,w,1) {return 7;}
    return 0;
}

fn shk_test_policy(w) {
    let p=w+32;let c=sw_begin(w,p,2048);
    sw_text(c,"first");sw_text(c,"AbC");sw_text(c,"last");
    let n=sw_size(c);
    if !shk_principals(c,p,n,2,"abc",3) || shk_principals(c,p,n,2,"ab",2)
        || shk_principals(c,p,n-1,2,"abc",3) || shk_principals(c,p,0,2,0,0)
        || !shk_principals(c,p,0,1,0,0) {return 8;}
    store8(p+n-1,0);
    if shk_principals(c,p,n,2,"abc",3) {return 9;}
    sw_begin(c,p,2048);sw_text(c,"*.test");
    if shk_principals(c,p,10,2,"host.test",9) {return 10;}
    sw_begin(c,p,2048);sw_text(c,"a");sw_text(c,"");sw_text(c,"ab");sw_text(c,"x");
    n=sw_size(c);
    if !shk_options(c,p,n) || shk_options(c,p,n-1) {return 11;}
    store8(p+4,98);
    if shk_options(c,p,n) {return 12;}
    sw_begin(c,p,2048);sw_text(c,"a");sw_text(c,"");sw_text(c,"a");sw_text(c,"");
    if shk_options(c,p,18) {return 13;}
    cr_fill(p,97,256);
    if shk_host_length(p) || shk_host_length("") || shk_host_length("*.test") {return 14;}
    store8(p+255,0);
    if shk_host_length(p)!=255 || !shk_current(0,-1,0x7fffffffffffffff)
        || shk_current(-1,-1,42) || shk_current(0,0,0) || shk_current(0,-1,-1) {return 15;}
    return 0;
}

fn shk_test_authority(p,host,now,len,accept) {
    store64(len,-1);
    let ca=shk_cert_authority(p,753,host,now,len);
    if !accept {return !ca && !load64(len);}
    return ca==p+194 && load64(len)==279;
}
fn shk_test_signed(p,sig,out) {
    if !shk_valid(p,753) || shk_plain_id(p,753) || shk_user_cert_id(p,753)
        || !shk_verify(5,p,753,sig,83,0,0) || shk_verify(1,p,753,sig,83,0,0)
        || shk_verify(5,p,753,sig,83,"x",1) {return 16;}
    if !shk_test_authority(p,"HOST.test",1735689600,out,1)
        || !shk_test_authority(p,"alpha.test",1924991999,out,1)
        || !shk_test_authority(p,"host.test",1735689599,out,0)
        || !shk_test_authority(p,"host.test",1924992000,out,0)
        || !shk_test_authority(p,"other.test",1800000000,out,0)
        || !shk_test_authority(p,"",1800000000,out,0)
        || !shk_test_authority(p,0,1800000000,out,0)
        || !shk_test_authority(p,"[host.test]:22",1800000000,out,0) {return 17;}
    if shk_plain_id(p+194,279)!=3 || !shk_verify(4,p+194,279,p+477,276,p,473)
        || shk_verify(3,p+194,279,p+477,276,p,473) {return 18;}
    // Omit just the leading zero of the unsigned RSA signature. The two
    // enclosing lengths change, while the initial 473 signed bytes stay
    // exactly the same. Dropping another, nonzero byte must then fail.
    if load8(p+497) || !load8(p+498) {return 64;}
    cr_copy(out,p,497);cr_copy(out+497,p+498,255);
    cr_store32be(out+473,275);cr_store32be(out+493,255);
    if !shk_verify(5,out,752,sig,83,0,0) {return 65;}
    cr_copy(out+497,p+499,254);
    cr_store32be(out+473,274);cr_store32be(out+493,254);
    if shk_verify(5,out,751,sig,83,0,0) {return 66;}
    if shk_cert_authority(p,753,"host.test",1800000000,p+40)
        || shk_subject(p,753,p,753) || !shk_valid(p,753) {return 67;}
    cr_fill(out-1,0xa5,160);
    if shk_subject(p,753,out,50) || load8(out)!=0xa5 || load8(out+49)!=0xa5
        || shk_subject(p,753,out,51)!=51 || load8(out-1)!=0xa5 || load8(out+51)!=0xa5
        || shk_plain_id(out,51)!=1 || !shk_verify(1,out,51,sig,83,0,0)
        || shk_subject(out,51,out+64,51)!=51 || !crypto_equal(out,out+64,51) {return 19;}
    if shk_valid(p,754) || shk_valid(out,52) || shk_verify(1,out,51,sig,84,0,0) {return 20;}
    let i=0;
    while i<5 {
        let at=40;
        if i==1 {at=112;}
        if i==2 {at=139;}
        if i==3 {at=250;}
        if i==4 {at=752;}
        store8(p+at,load8(p+at)^1);
        if shk_verify(5,p,753,sig,83,0,0) || !shk_test_authority(p,"host.test",1800000000,out,0)
            || shk_subject(p,753,out,51) {return 21;}
        store8(p+at,load8(p+at)^1);
        i=i+1;
    }
    return 0;
}

// Sign deliberately unusual metadata using the public RFC 8032 test
// seed. A rejection here cannot be explained by changing a signed byte.
// Modes 0/1 reach the exact blob and principal-count limits respectively.
fn shk_test_issue(w,p,pub,issuer,cn,mode) {
    let c=sw_begin(w,p,32769);
    let seed=w+32;let signature=w+64;
    let hex="9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60";
    if crypto_unhex(hex,64,seed,32)!=32 {return 0;}
    let nonce=32;
    if mode==0 || mode==2 {nonce=32768-279+(mode==2);}
    sw_text(c,shk_name(5));sw_word(c,nonce);
    let bytes=sw_take(c,nonce);if !bytes {return 0;}
    cr_fill(bytes,0x42,nonce);
    sw_string(c,pub+19,32);sw_quad(c,42);sw_word(c,2);sw_text(c,"");
    let start=sw_size(c);
    sw_word(c,0);sw_text(c,"host.test");
    if mode==1 || mode==3 {
        let count=1;
        while count<256+(mode==3) {sw_text(c,"other.test");count=count+1;}
    }
    if mode==4 {sw_word(c,1);sw_byte(c,0);}
    if mode==5 {sw_word(c,2);sw_byte(c,120);}
    cr_store32be(p+start,sw_size(c)-start-4);
    sw_quad(c,0);sw_quad(c,-1);
    sw_word(c,0); // critical options
    if mode==6 {
        sw_word(c,18);sw_text(c,"a");sw_text(c,"");sw_text(c,"a");sw_text(c,"");
    }else {sw_word(c,0);}
    if mode==7 {sw_text(c,"reserved");}else {sw_word(c,0);}
    if !sw_string(c,issuer,cn) || !crypto_ed25519_sign(seed,p,sw_size(c),signature)
        || !sw_ed_put(c,signature,64) {return 0;}
    return sw_size(c);
}
fn shk_test_signed_policy(w,cert,sig,pub) {
    if shk_subject(cert,753,pub,51)!=51 {return 50;}
    let p=w+16384;let len=w+128;
    let mode=0;
    while mode<=8 {
        let issuer=pub;let cn=51;
        if mode==8 {issuer=cert;cn=753;} // nested issuer
        let n=shk_test_issue(w,p,pub,issuer,cn,mode);
        if n<1 || (mode==0 && n!=32768) || (mode==2 && n!=32769) {return 51;}
        if !shk_verify(1,pub,51,p+n-83,83,p,n-87) {return 52;}
        let accept=mode<=1;
        if shk_valid(p,n)!=accept || shk_verify(5,p,n,sig,83,0,0)!=accept {return 53+mode;}
        let ca=shk_cert_authority(p,n,"host.test",0,len);
        if accept {
            if !ca || load64(len)!=51 || !crypto_equal(ca,pub,51) {return 62;}
        }else if ca || load64(len) {return 63;}
        mode=mode+1;
    }
    return 0;
}

// Every certificate and signature prefix ends exactly at an inaccessible
// page. The complete certificate is then verified from a read-only page.
fn shk_test_guard(w,p,sig,out) {
    let end=w+4096;
    if syscall(10,end,4096,0,0,0,0) {return 22;}
    let i=0;let rc=0;
    while i<753 && !rc {
        cr_copy(end-i,p,i);
        if shk_valid(end-i,i) {rc=23;}
        i=i+1;
    }
    if shk_subject(p,753,out,51)!=51 {rc=24;}
    i=0;
    while i<83 && !rc {
        cr_copy(end-i,sig,i);
        if shk_verify(1,out,51,end-i,i,0,0) {rc=25;}
        i=i+1;
    }
    cr_copy(end-753,p,753);
    if syscall(10,w,4096,1,0,0,0) || !shk_verify(5,end-753,753,sig,83,0,0) {rc=26;}
    if syscall(10,w,8192,3,0,0,0) {return 27;}
    return rc;
}

fn shk_test_integer(c,p) {
    let i=0;
    while i<31 && !load8(p+i) {i=i+1;}
    let guard=load8(p+i)>=128;
    return sw_word(c,32-i+guard) && (!guard || sw_byte(c,0)) && sw_bytes(c,p+i,32-i);
}
fn shk_test_p256(w) {
    let c=w;let raw=w+32;let hash=w+96;let scalar=w+128;
    let pub=w+160;let key=w+224;let sig=w+352;
    cr_fill(scalar,0,32);store8(scalar+31,1);
    if !crypto_p256_public(scalar,pub) || !crypto_sha256("message",7,hash)
        || !crypto_p256_sign(scalar,hash,raw) {return 28;}
    sw_begin(c,key,128);
    sw_text(c,shk_name(2));sw_text(c,"nistp256");sw_word(c,65);sw_byte(c,4);sw_bytes(c,pub,64);
    let bn=sw_size(c);
    if bn!=104 || shk_plain_id(key,bn)!=2 {return 29;}
    sw_begin(c,sig,128);sw_text(c,shk_name(2));sw_word(c,0);
    if !shk_test_integer(c,raw) || !shk_test_integer(c,raw+32) {return 30;}
    let sn=sw_size(c);cr_store32be(sig+23,sn-27);
    if !shk_verify(2,key,bn,sig,sn,"message",7) || shk_verify(2,key,bn,sig,sn,"messagE",7)
        || shk_verify(2,key,bn,sig,sn-1,"message",7) {return 31;}
    cr_store32be(sig+23,sn-26);
    if shk_verify(2,key,bn,sig,sn+1,"message",7) {return 32;}
    cr_store32be(sig+23,sn-27);store8(sig+31,128);
    if shk_verify(2,key,bn,sig,sn,"message",7) {return 33;}
    store8(key+39,2);
    if shk_valid(key,bn) {return 34;}
    store8(key+39,4);cr_fill(key+40,0,64);
    if shk_plain_id(key,bn) {return 35;}
    return 0;
}

// Flip every byte of both EMSA-PKCS1-v1_5 encodings in turn.
fn shk_test_encoding(w,id) {
    let em=w+64;let dn=32;
    if id==3 {dn=64;}
    cr_fill(w,0x42,64);
    cr_fill(em,255,256);store8(em,0);store8(em+1,1);
    let p=em+256-dn-20;
    let prefix="003031300d060960864801650304020105000420";
    if id==3 {prefix="003051300d060960864801650304020305000440";}
    if crypto_unhex(prefix,40,p,20)!=20 {return 36;}
    cr_copy(p+20,w,dn);
    if !shk_rsa_encoded(em,256,w,id) || shk_rsa_encoded(em,256,w,7-id) {return 37;}
    let i=0;
    while i<256 {
        store8(em+i,load8(em+i)^1);
        if shk_rsa_encoded(em,256,w,id) {return 38;}
        store8(em+i,load8(em+i)^1);i=i+1;
    }
    return 0;
}
fn shk_test_native(w) {
    let rc=shk_test_envelopes(w);
    if !rc {rc=shk_test_policy(w);}
    if !rc {rc=shk_test_p256(w);}
    if !rc {rc=shk_test_encoding(w,3);}
    if !rc {rc=shk_test_encoding(w,4);}
    if rc {return rc;}
    let p=w+8192;let sig=w+9216;let out=w+10240;
    let text=shk_test_cert();
    if crypto_unbase64(text,sw_len(text),p,1024)!=753 {return 39;}
    sw_begin(w,sig,128);sw_text(w,"ssh-ed25519");sw_word(w,64);
    let hex="e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b";
    if crypto_unhex(hex,128,sig+19,64)!=64 {return 40;}
    rc=shk_test_signed(p,sig,out);
    if !rc {rc=shk_test_signed_policy(w,p,sig,out);}
    if !rc {rc=shk_test_guard(w,p,sig,out);}
    return rc;
}

// The optional test protocol receives only public arguments. Emit flags,
// the borrowed CA and the plain subject so the Python oracle can compare
// their exact bytes. The RSA mode returns a public operation or EOF.
fn shk_test_inspect(c,w) {
    let id=sw_get32(c);let now=sw_get64(c);
    let host=sw_field(c);let hn=sw_length(c);
    let blob=sw_field(c);let bn=sw_length(c);
    let sig=sw_field(c);let sn=sw_length(c);
    let msg=sw_field(c);let n=sw_length(c);
    if sw_left(c)!=0 || hn>256 {return 41;}
    cr_copy(w,host,hn);store8(w+hn,0);
    let len=w+264;let subject=w+272;let out=w+2320;
    let ca=shk_cert_authority(blob,bn,w,now,len);let cn=load64(len);
    if (!ca && cn) || (ca && (ca<blob || cn<1 || cn>bn || ca>blob+bn-cn)) {return 42;}
    let size=shk_subject(blob,bn,subject,2048);
    sw_begin(c,out,8192);
    sw_byte(c,shk_valid(blob,bn));sw_byte(c,shk_plain_id(blob,bn));sw_byte(c,shk_user_cert_id(blob,bn));
    sw_byte(c,shk_verify(id,blob,bn,sig,sn,msg,n));
    if !sw_string(c,ca,cn) || !sw_string(c,subject,size) {return 43;}
    let m=sw_size(c);
    if syscall(1,1,out,m,0,0,0)!=m {return 44;}
    return 0;
}
fn shk_test_driver(w,rsa) {
    let n=0;let data=w+16384;let got=1;
    while got && n<65536 {
        got=syscall(0,0,data+n,65536-n,0,0,0);
        if got>0 {n=n+got;}
        else if got<0 && got!= -4 {return 45;}
    }
    let c=sw_begin(w,data,n);
    if !rsa {return shk_test_inspect(c,w+32);}
    let e=sw_get32(c);
    let m=sw_field(c);let mn=sw_length(c);
    let sig=sw_field(c);let sn=sw_length(c);
    if sw_left(c)!=0 {return 46;}
    let em=shk_rsa_recover(w+32,m,mn,e,sig,sn);
    if em && syscall(1,1,em,mn,0,0,0)!=mn {return 47;}
    return 0;
}
fn main(argc,argv) {
    let w=cr_alloc(81920);if !w {return 48;}
    let rc=49;
    if argc==1 {rc=shk_test_native(w);}
    if argc==2 {rc=shk_test_driver(w,sw_eq(load64(argv+8),sw_len(load64(argv+8)),"--rsa"));}
    if rc!=27 {cr_free(w,81920);}
    return rc;
}
