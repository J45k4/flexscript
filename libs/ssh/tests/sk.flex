// Real CTAPHID/CTAP2 and SSH codecs over private socketpairs. The fixed
// assertions were generated independently with Python cryptography using
// P-256 scalar 1 and RFC 8032 test 1. No device, TTY or network required.
import "../sk.flex";

fn skt_identity(alg,uv,w) {
    let pub="d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a";
    if alg== -7 {
        pub="6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c2964fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5";
    }
    if crypto_unhex(pub,sw_len(pub),w,64)<0 {return 0;}
    return ssh_sk_new("ssh:fixture",alg,w,"test-id",7,uv);
}
// Response = status 0, CBOR {2: SHA256(RP)||flags||89abcdef, 3: sig}.
// Sign either the six bytes 61620078797a or string(00..1f) followed by
// the SSH publickey request for user "fixture". Modes 2 and 3 have valid
// Ed25519 signatures but omit UV or UP, respectively.
fn skt_response(alg,mode) {
    if alg== -7 {
        if mode==1 {return "AKICWCUTE6fEUoJbCMfYifHjFrVcFGdLcXrwj/4JgSWN8qPOrgWJq83vA1hGMEQCIBYXxEZ4d71mblgHsSsEx8WlzUn7DUZEA5hEu8ENhDJHAiBEbrknTDzCj+PlFWscnkDixhzKC3RWzT79DM5+5uUB5g==";}
        return "AKICWCUTE6fEUoJbCMfYifHjFrVcFGdLcXrwj/4JgSWN8qPOrgWJq83vA1hIMEYCIQCaky7E3srxoiVKAwWSKnB6Ps+zHQDWAivLgCBgJCgG5AIhAL/oCzmocBa2aTl/6eGEcNN6WveQvT05k42b6DrVFA1Y";
    }
    if mode==1 {return "AKICWCUTE6fEUoJbCMfYifHjFrVcFGdLcXrwj/4JgSWN8qPOrgWJq83vA1hAwqiY6opWUCG4oUKt2S8ZMYRjZw3n8iKA23yUFedcWzrcqSugbvJ4pfroI4PIuOj9eXyT2+FQhM/VeayrEK8dAA==";}
    if mode==2 {return "AKICWCUTE6fEUoJbCMfYifHjFrVcFGdLcXrwj/4JgSWN8qPOrgGJq83vA1hApMuVIdW9Q9YkgSk+eUwq8oyIpEUHWnnIuI/ipJO5QRNViEhFUz8VglsnOdMlA0r16Hm7xIMPyFr0Ms8wLJo0Bg==";}
    if mode==3 {return "AKICWCUTE6fEUoJbCMfYifHjFrVcFGdLcXrwj/4JgSWN8qPOrgSJq83vA1hAIz3hxlQHoYCA8zAtCcuS/jKABxqpj3V1p8SLFMYHk60VvA1FXLmB6TNAlZK5AIcuTfwSbDwzU32rwij9zxNZAg==";}
    return "AKICWCUTE6fEUoJbCMfYifHjFrVcFGdLcXrwj/4JgSWN8qPOrgWJq83vA1hAcLsMLLloQPid4jXlXoYu8p92yYHxUkwwlS4AL6ZbEnyatdmT3SPmba54ARtLJpc0EDVxnNpXhPLWbE4BBR0rAQ==";
}
fn skt_expected(alg,login) {
    if alg== -7 {
        if login {return "AAAAInNrLWVjZHNhLXNoYTItbmlzdHAyNTZAb3BlbnNzaC5jb20AAABIAAAAIBYXxEZ4d71mblgHsSsEx8WlzUn7DUZEA5hEu8ENhDJHAAAAIERuuSdMPMKP4+UVaxyeQOLGHMoLdFbNPv0Mzn7m5QHmBYmrze8=";}
        return "AAAAInNrLWVjZHNhLXNoYTItbmlzdHAyNTZAb3BlbnNzaC5jb20AAABKAAAAIQCaky7E3srxoiVKAwWSKnB6Ps+zHQDWAivLgCBgJCgG5AAAACEAv+gLOahwFrZpOX/p4YRw03pa95C9PTmTjZvoOtUUDVgFiavN7w==";
    }
    if login {return "AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAQMKomOqKVlAhuKFCrdkvGTGEY2cN5/IigNt8lBXnXFs63KkroG7yeKX66CODyLjo/Xl8k9vhUITP1XmsqxCvHQAFiavN7w==";}
    return "AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAQHC7DCy5aED4neI15V6GLvKfdsmB8VJMMJUuAC+mWxJ8mrXZk90j5m2ueAEbSyaXNBA1cZzaV4Ty1mxOAQUdKwEFiavN7w==";
}
// Start at an initialized channel. Queue 64-byte CTAPHID reports on the
// peer before signing. Requests and replies use independent socket queues.
fn skt_device(w,alg,mode) {
    let text=skt_response(alg,mode);let p=w+64;let report=w+256;
    let n=crypto_unbase64(text,sw_len(text),p,192);
    if n<=0 || syscall(53,1,0x80805,0,w,0,0) {return 0;}
    let d=cr_alloc(fh_size());if !d {return 0;}
    store64(d,cr_load32le(w));store64(d+8,1000);store64(d+16,1);
    store64(d+24,-1);store64(d+32,2);
    let at=0;let seq= -1;
    while at<n {
        cr_fill(report,0,64);cr_store32be(report,1);
        let start=5;
        if seq<0 {store8(report+4,0x90);store8(report+6,n);start=7;}
        else {store8(report+4,seq);}
        let take=64-start;if n-at<take {take=n-at;}
        cr_copy(report+start,p+at,take);
        if syscall(44,cr_load32le(w+4),report,64,0x4040,0,0)!=64 {return 0;}
        at=at+take;seq=seq+1;
    }
    return d;
}
fn skt_release(w,d,key) {
    syscall(3,cr_load32le(w+4),0,0,0,0,0);
    fido_close(d);ssh_sk_free(key);
    return 0;
}
fn skt_sign(w,alg,mode) {
    let key=skt_identity(alg,mode!=3 && mode!=6,w);
    let response=mode;
    if mode==6 {response=2;} // UP alone suffices for a touch-only identity.
    let d=skt_device(w,alg,response);
    if !d || !key {return 1;}
    let raw=w+512;let out=w+769;let msg=w+1024;
    let text=skt_expected(alg,0);
    if mode==6 {text="AAAAGnNrLXNzaC1lZDI1NTE5QG9wZW5zc2guY29tAAAAQKTLlSHVvUPWJIEpPnlMKvKMiKRFB1p5yLiP4qSTuUETVYhIRVM/FYJbJznTJQNK9eh5u8SDD8ha9DLPMCyaNAYBiavN7w==";}
    let n=crypto_unbase64(text,sw_len(text),raw,128);
    if n!=103+18*(alg== -7) || crypto_unhex("61620078797a",12,msg,6)!=6 {return 2;}
    cr_fill(out-1,0xa5,130);
    if ssh_sk_sign(key,d,0,0,msg,6,out,56)!= -1 || ssh_sk_sign(key,d,0,0,msg,6,msg+5,n)!= -1
        || ssh_sk_sign(key,d,0,0,msg,6,key,n)!= -1 || ssh_sk_sign(key,d,0,0,msg,6,d,n)!= -1
        || ssh_sk_sign(key,d,0,0,0,1,out,n)!= -1 || ssh_sk_sign(key,d,msg,3,msg,6,out,n)!= -1
        || ssh_sk_sign(key,d,msg,0,msg,6,out,n)!= -1 || ssh_sk_sign(key,d,0,8,msg,6,out,n)!= -1 {return 3;}
    if mode==4 {store8(msg+2,1);}
    let got=ssh_sk_sign(key,d,0,0,msg,6,out,n-(mode==5));
    if mode && mode!=6 {
        if got!= -1 {return 4;}
        let i=0;
        while i<128 {if load8(out+i)!=0xa5 {return 5;}i=i+1;}
    }else if got!=n || !crypto_equal(out,raw,n) {return 6;}
    if load8(out-1)!=0xa5 || load8(out+n)!=0xa5 {return 7;}
    return skt_release(w,d,key);
}
fn skt_mpints(w) {
    let raw=w+256;let out=w+512;
    cr_fill(raw,0,72);store8(raw+64,1);cr_store32be(raw+65,0xffffffff);
    if ssk_signature(w,-7,raw,out,128)!= -1 {return 8;}
    store8(raw+31,127);
    if ssk_signature(w,-7,raw,out,128)!= -1 {return 9;}
    store8(raw+63,128);
    if ssk_signature(w,-7,raw,out,128)!=58 || cr_load32be(out+38)!=11
        || cr_load32be(out+42)!=1 || load8(out+46)!=127 || cr_load32be(out+47)!=2
        || load8(out+51) || load8(out+52)!=128 || !crypto_equal(out+53,raw+64,5) {return 10;}
    return 0;
}
fn skt_request(s,w,alg) {
    if !su_expect(s,5) {return 0;}
    let n=st_receive(s);
    if n<1 || load8(st_in(s))!=50 {return 0;}
    let c=st_reader(s,n);
    if !sw_match(c,"fixture") || !sw_match(c,"ssh-connection") || !sw_match(c,"publickey")
        || sw_get8(c)!=1 || !sw_match(c,ssk_name(alg)) || !sw_field(c) {return 0;}
    let sig=sw_field(c);let text=skt_expected(alg,1);
    let m=crypto_unbase64(text,sw_len(text),w,128);
    return sig && sw_left(c)==0 && sw_length(c)==m && crypto_equal(sig,w,m);
}
// Inject the service acceptance and login replies over a second pair.
// 0 = success, 1 = partial without opt-in, 2 = partial followed by
// keyboard-interactive success, 3 = ordinary failure, 4 = changed SID.
fn skt_login(w,alg,mode) {
    let key=skt_identity(alg,1,w);let d=skt_device(w,alg,1);
    if !key || !d || syscall(53,1,0x80001,0,w+512,0,0) {return 20;}
    let client=st_new(cr_load32le(w+512),0,2000);
    let peer=st_new(cr_load32le(w+516),1,2000);
    if !client || !peer {return 21;}
    let i=0;
    while i<32 {store8(st_sid(client)+i,i);i=i+1;}
    if mode==4 {store8(st_sid(client)+31,0);}
    store64(client+32,1);
    if ssh_auth_sk(client,"fixture",key,d,0,0,1) || !st_mark_trusted(client,1)
        || ssh_auth_sk(client,"fixture",key,d,0,0,2) {return 22;}
    if !su_service(peer,6) {return 23;}
    if mode>0 && mode<4 {
        let c=st_writer(peer,51);
        if !sw_text(c,"keyboard-interactive") || !sw_byte(c,mode!=3) || !st_message(peer,c) {return 24;}
    }
    if !st_message(peer,st_writer(peer,52)) {return 25;}
    let got=ssh_auth_sk(client,"fixture",key,d,0,0,mode==2 || mode==3);
    let expected=mode==0 || mode==2;
    if got!=expected || ssh_authenticated(client)!=expected || load64(client+56)
        || st_live(client)!=expected {return 26;}
    if mode!=4 && !skt_request(peer,w+512,alg) {return 27;}
    if mode==2 {
        let n=st_receive(peer);
        if n<1 || load8(st_in(peer))!=50 {return 28;}
        let c=st_reader(peer,n);
        if !sw_match(c,"fixture") || !sw_match(c,"ssh-connection") || !sw_match(c,"keyboard-interactive")
            || !sw_match(c,"") || !sw_match(c,"") || sw_left(c)!=0 {return 29;}
    }
    ssh_close(client);ssh_close(peer);
    return skt_release(w,d,key);
}
fn main() {
    let w=cr_alloc(4096);if !w {return 30;}
    let rc=skt_mpints(w);
    let alg= -8;
    while !rc && alg<= -7 {
        rc=skt_sign(w,alg,0);
        if !rc && alg== -8 {rc=skt_sign(w,alg,2);}
        if !rc && alg== -8 {rc=skt_sign(w,alg,3);}
        if !rc && alg== -8 {rc=skt_sign(w,alg,6);}
        if !rc {rc=skt_sign(w,alg,4);}
        if !rc {rc=skt_sign(w,alg,5);}
        let mode=0;
        while !rc && mode<=4 {rc=skt_login(w,alg,mode);mode=mode+1;}
        alg=alg+1;
    }
    cr_free(w,4096);return rc;
}
