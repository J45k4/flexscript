// No real credentials or network. The proof-of-possession fixture uses
// the published RFC 8032 section 7.1 test 1 key.
import "../sandbox-broker.flex";
import "../sandbox-worker.flex";

fn sb_test_proof(w) {
    let record="[fixture]:2222 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINdamAGCsQq31Uv+08lkBzoO4XLz2qYjJa8CGmj3B1Ea\n";
    let seed=w;let p=w+32;let sid=w+168;let known=w+200;
    store64(known,sw_len(record));cr_copy(known+8,record,sw_len(record));
    if crypto_unhex("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60",64,seed,32)!=32 {return 1;}
    store8(p,sb_proof());cr_fill(p+33,0x53,32);
    if !crypto_ed25519_public(seed,p+1) || !crypto_ed25519_sign(seed,p+33,32,p+65)
        || !sb_validate(known,"fixture",2222,p,129,sid) || !crypto_equal(sid,p+33,32) {return 2;}
    cr_fill(sid,0xa5,32);cr_fill(w+384,0xa5,32);
    if sb_validate(known,"other",2222,p,129,sid) || sb_validate(known,"fixture",22,p,129,sid)
        || sb_validate(0,0,0,p,128,sid) || sb_validate(0,0,0,p,130,sid) {return 3;}
    // Alter the tag, claimed host, exchange hash and signature in turn.
    let i=0;
    while i<4 {
        let pos=p;if i {pos=p+1+(i-1)*32;}
        store8(pos,load8(pos)^1);
        if sb_validate(known,"fixture",2222,p,129,sid) || !crypto_equal(sid,w+384,32) {return 4;}
        store8(pos,load8(pos)^1);i=i+1;
    }
    return 0;
}

// Independently compare every allowed username length against the
// worker's standard SSH codec, including the session-ID signing prefix.
fn sb_test_userauth(s,w) {
    let sid=w;let pub=w+32;let user=w+64;let out=w+328;
    let i=0;
    while i<64 {store8(w+i,i);i=i+1;}
    let n=0;
    while n<=256 {
        store8(user+n,0);cr_fill(out-1,0xa5,400);
        let size=sb_request(out,sid,user,pub);
        if !n || n==256 {
            if size || load8(out)!=0xa5 {return 5;}
        }else {
            let c=su_userauth(s,user,"publickey");
            if !sw_byte(c,1) || !sw_text(c,"ssh-ed25519") || !sw_ed_put(c,pub,32) {return 6;}
            let expected=su_prefix(st_out(s),sid);
            if size!=36+sw_size(c) || size!=143+n || !crypto_equal(expected,out,size)
                || load8(out-1)!=0xa5 || load8(out+size)!=0xa5 {return 7;}
        }
        store8(user+n,33+(n%90));n=n+1;
    }
    return 0;
}

fn sb_test_frames(w) {
    let p=w+8;let q=w+32784;
    if syscall(53,1,0x80805,0,w,0,0) {return 8;}
    let a=cr_load32le(w);let b=cr_load32le(w+4);
    store8(p,sb_stdout());cr_fill(p+1,0x71,32769);
    store8(q+32769,0xb7);
    if !sb_transmit(a,p,32769) || sb_receive(b,q)!=32769 || !crypto_equal(p,q,32769)
        || load8(q+32769)!=0xb7 || sb_transmit(a,p,32770)!= -1 {return 9;}
    // Bypass the sender's check. Receiver must see MSG_TRUNC and reject
    // the whole oversized record, not deliver its otherwise valid prefix.
    if syscall(44,a,p,32770,0x4040,0,0)!=32770 || sb_receive(b,q)!= -1
        || load8(q+32769)!=0xb7 || sb_receive(b,q)!=0 {return 10;}
    store8(p,0xff);
    if syscall(44,a,p,1,0x4040,0,0)!=1 || sb_receive(b,q)!= -1 {return 11;}
    store8(p+1,255);
    if !sb_send(a,p,sb_exit(),2) || sb_output(b,q)!=255 {return 12;}
    // An unsolicited request to sign in the data phase is not output.
    if !sb_send(a,p,sb_sign(),1) || sb_output(b,q)!= -2 {return 13;}
    sn_close(a);sn_close(b);
    if !sb_input_ok(sb_input(),0,0) || sb_input_ok(sb_eof(),1,1)
        || sb_input_ok(sb_input(),1,1) || sb_input_ok(sb_resize(),0,0)
        || !sb_input_ok(sb_resize(),1,1) {return 14;}
    if sb_string(p,1,1) || !sb_string(p,3,1) || load8(p+3) || sb_string(p,4,1) {return 15;}
    return 0;
}
fn main(argc,argv) {
    let w=cr_alloc(65584);let s=cr_alloc(st_size());
    if !w || !s {return 16;}
    let code=sb_test_proof(w);
    if !code {code=sb_test_userauth(s,w);}
    if !code {code=sb_test_frames(w);}
    cr_free(w,65584);cr_free(s,st_size());return code;
}
