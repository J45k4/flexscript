// No real credentials or network. The proof-of-possession fixture uses
// the published RFC 8032 section 7.1 test 1 key.
import "../sandbox-broker.flex";
import "../sandbox-worker.flex";

fn sb_test_proof(w) {
    let record="[fixture]:2222 ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINdamAGCsQq31Uv+08lkBzoO4XLz2qYjJa8CGmj3B1Ea\n";
    let seed=w;let h=w+32;let sid=w+168;let known=w+200;
    let pub=w+416;let hash=w+448;let p=w+1024;let q=sb_flow(p);
    store64(known,sw_len(record));cr_copy(known+8,record,sw_len(record));
    if crypto_unhex("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60",64,seed,32)!=32 {return 1;}
    store8(h,sb_proof());cr_fill(hash,0x53,32);
    let sig=sb_offer(h,1,51,hash);
    if !crypto_ed25519_public(seed,pub) {return 2;}
    store8(p,sb_host());shost_encode_ed(pub,p+1);
    cr_copy(sig,p+1,15);cr_store32be(sig+15,64);store64(q,23);
    if !crypto_ed25519_sign(seed,hash,32,sig+19)
        || !sb_validate(known,"fixture",2222,"ssh-ed25519",h,121,p,52,sid)
        || !crypto_equal(sid,hash,32) || load64(q)!=sb_pin() {return 2;}
    cr_fill(sid,0xa5,32);cr_fill(w+384,0xa5,32);
    store64(q,23);
    if sb_validate(known,"other",2222,0,h,121,p,52,sid)
        || sb_validate(0,0,0,0,h,120,p,52,sid) || sb_validate(0,0,0,0,h,122,p,52,sid)
        || sb_validate(0,0,0,0,h,121,p,51,sid) || sb_validate(0,0,0,0,h,121,p,53,sid) {return 3;}
    store64(q,23);
    if sb_validate(known,"fixture",22,0,h,121,p,52,sid) {return 3;}
    store64(q,23);
    if sb_validate(known,"fixture",2222,"rsa-sha2-512",h,121,p,52,sid) {return 3;}
    // Flip fields independently, including end bytes in all variable fields.
    let i=0;
    while i<11 {
        let pos=h+i;
        if i==3 {pos=h+6;}
        if i==4 {pos=h+37;}
        if i==5 {pos=sig;}
        if i==6 {pos=sig+19;}
        if i==7 {pos=sig+82;}
        if i==8 {pos=p;}
        if i==9 {pos=p+1;}
        if i==10 {pos=p+51;}
        store64(q,23);store8(pos,load8(pos)^1);
        if sb_validate(known,"fixture",2222,0,h,121,p,52,sid) || !crypto_equal(sid,w+384,32) {return 4;}
        store8(pos,load8(pos)^1);i=i+1;
    }
    // A real signature cannot authorize an unsolicited or replayed proof.
    store64(q,sb_auth());
    if sb_validate(known,"fixture",2222,0,h,121,p,52,sid) || !crypto_equal(sid,w+384,32) {return 4;}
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
    // A fast command can exit while a full input packet and EOF are
    // still queued. Require both the drain and the exact status echo.
    let clock=w+65584;
    store8(p+1,255);
    if !sb_send(b,p,sb_input(),32769) || !sb_send(b,p,sb_eof(),1)
        || !sb_send(a,p,sb_exit(),2) || sb_output(b,q)!=255
        || !sb_drain(a,p,255,0,0,clock) || sb_receive(a,p) {return 12;}
    store8(p+1,254);
    if !sb_send(b,p,sb_exit(),2) || sb_drain(a,p,255,0,0,clock)
        || !sb_send(b,p,sb_input(),2) || sb_drain(a,p,0,1,1,clock)
        || !sb_send(b,p,sb_sign(),1) || sb_drain(a,p,0,1,0,clock) {return 26;}
    cr_store32le(p+1,0x500018);
    if !sb_send(b,p,sb_resize(),5) || !sb_send(b,p,sb_exit(),2)
        || !sb_drain(a,p,24,1,1,clock) {return 27;}
    // An unsolicited request to sign in the data phase is not output.
    if !sb_send(a,p,sb_sign(),1) || sb_output(b,q)!= -2 {return 13;}
    sn_close(a);sn_close(b);
    if !sb_input_ok(sb_input(),0,0) || sb_input_ok(sb_eof(),1,1)
        || sb_input_ok(sb_input(),1,1) || sb_input_ok(sb_resize(),0,0)
        || !sb_input_ok(sb_resize(),1,1) {return 14;}
    cr_fill(p+1,0x71,3);
    if sb_string(p,1,1) || !sb_string(p,3,1) || load8(p+3) || sb_string(p,4,1) {return 15;}
    return 0;
}
fn sb_test_policy(w) {
    let p=w+8;let blob=w+32784;
    let n=1;
    while n<=32768 {
        store8(p,sb_pin());cr_fill(p+1,n,n);cr_fill(blob,n,n);
        if !sb_accepted_pin(p,n+1,blob,n) || sb_accepted_pin(p,n,blob,n)
            || sb_accepted_pin(p,n+2,blob,n) {return 17;}
        store8(p+n,load8(p+n)^1);
        if sb_accepted_pin(p,n+1,blob,n) {return 18;}
        n=n*2;
    }
    if sb_proof_size(1,51,83)!=121 || sb_proof_size(8,32768,2048)!=2086
        || sb_proof_size(0,51,83) || sb_proof_size(9,51,83)
        || sb_proof_size(3,32769,2048) || sb_proof_size(3,32768,2049) {return 19;}
    let c=ssh_config_new("/tmp","tester");if !c {return 20;}
    if !ssh_config_set(c,"IdentityFile","~/id") || !ssh_config_set(c,"Compression","yes")
        || !ssh_config_set(c,"ConnectTimeout","7") || !ssh_config_set(c,"ServerAliveInterval","8")
        || !ssh_config_set(c,"ServerAliveCountMax","4")
        || !ssh_config_set(c,"KexAlgorithms","curve25519-sha256")
        || !ssh_config_set(c,"HostKeyAlgorithms","rsa-sha2-512,ssh-ed25519")
        || !ssh_config_resolve(c,"fixture","none") {return 21;}
    let size=sb_destination(p,"fixture",7,2222,c);
    ssh_config_free(c);
    let kn=cr_load32le(p+18);let hn=cr_load32le(p+22);
    let at=sb_target_offset(size,kn,hn);
    if !at || cr_load32le(p+1)!=2222 || cr_load32le(p+5)!=7000 || cr_load32le(p+9)!=8000
        || cr_load32le(p+13)!=4 || load8(p+17)!=1 || !sw_eq(p+26,kn,"curve25519-sha256")
        || !sw_eq(p+27+kn,hn,"rsa-sha2-512,ssh-ed25519") || !sw_eq(p+at,size-at,"fixture")
        || load8(p+26+kn) || load8(p+at-1) {return 22;}
    return 0;
}
fn sb_test_stream(w) {
    let p=w+8;let q=p+sb_workspace();
    if syscall(53,1,0x80805,0,w,0,0) {return 23;}
    let a=cr_load32le(w);let b=cr_load32le(w+4);
    if !sb_send(a,p,sb_commit(),1) || sb_next_record(b,q,1)!= -1
        || !sb_send(a,p,sb_exit(),2) || sb_next_record(b,q,0)!= -1
        || !sb_send(a,p,sb_data(),3) || sb_next_record(b,q,1)!= -1
        || !sb_send(a,p,sb_data(),2) || sb_next_record(b,q,2)!= -1
        || !sb_send(a,p,sb_stdout(),2) || sb_next_record(b,q,1)!= -1
        || sb_send(a,p,sb_data(),32258)
        || !sb_send(a,p,sb_data(),32257) || sb_next_record(b,q,32257)!=1
        || !sb_send(a,p,sb_data(),2) || sb_next_record(b,q,1)!=0
        || !sb_send(a,p,sb_commit(),1) || sb_next_record(b,q,0)!= -2
        || !sb_send(a,p,sb_commit(),1) || sb_next_record(b,q,-2)!= -1 {return 24;}
    // The setup receiver rejects a valid, but out-of-phase, record.
    sb_begin(p,0);
    if !sb_send(b,q,sb_sign(),1) || sb_accept(a,p) || load64(sb_flow(p))
        || !sb_send(b,q,sb_hello(),1) || sb_accept(a,p) {return 25;}
    sn_close(a);sn_close(b);
    return 0;
}
// Optional fixture path from tests/ssh/sandbox.py. Exercise real rename
// publication even on filesystems where O_TMPFILE normally succeeds.
fn sb_test_named(path,terminal,status,reaped,data) {
    let t=cr_alloc(sb_local_size());if !t {return -1;}
    sb_local_init(t,sb_get());
    let base=sf_root(path,sf_local_path(t),0);let dir= -1;
    if base {dir=sf_parent(sf_local_path(t),base);}
    if dir<0 {cr_free(t,sb_local_size());return -1;}
    store64(t+8,dir);store64(t+24,base);
    let file=sb_named_stage(t,dir,base);store64(t+16,file);
    if file<0 || !sf_write_all(file,data,3) {sb_local_finish(t,-1,0);return -1;}
    store64(t+40,3);store64(t+56,terminal);
    return sb_local_finish(t,status,reaped);
}
fn sb_test_publication(path) {
    if sb_test_named(path,0,0,1,"bad") || sb_test_named(path,-2,1,1,"bad")
        || sb_test_named(path,-2,0,0,"bad") {return 28;}
    if sb_test_named(path,-2,0,1,"new")!=1 || sb_test_named(path,-2,0,1,"bad") {return 29;}
    return 0;
}
fn main(argc,argv) {
    if argc==2 {return sb_test_publication(load64(argv+8));}
    let w=cr_alloc(65600);let s=cr_alloc(st_size());
    if !w || !s {return 16;}
    let code=sb_test_proof(w);
    if !code {code=sb_test_userauth(s,w);}
    if !code {code=sb_test_frames(w);}
    if !code {code=sb_test_policy(w);}
    if !code {code=sb_test_stream(w);}
    cr_free(w,65600);cr_free(s,st_size());return code;
}
