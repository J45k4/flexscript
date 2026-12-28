// Source-level obligations for the executable TLS 1.3 client. The
// contracts below call production decision, parsing and memory functions.
import "../v13.flex";

// Decide suite selection independently of ClientHello ordering. Even on
// retry no unauthenticated input can switch transcript hash or AEAD.
ensures result==((suite==0x1301 || suite==0x1302 || suite==0x1303) &&
    offered!=0 && (previous==0 || (previous==suite && retry==0)));
fn nt13_prove_selection(previous,suite,offered,retry) {
    return nt13_selection(previous,suite,offered,retry);
}

ensures (result==32)==(suite==0x1301 || suite==0x1303);
ensures (result==48)==(suite==0x1302);
ensures result==0 || result==32 || result==48;
fn nt13_prove_digest(suite) {
    let d=nt13_digest(suite);
    if d {
        let k=ct13_keysize(suite);
        assert (k==16 && suite==0x1301) || (k==32 && (suite==0x1302 || suite==0x1303));
        let size=cr_kdf_ctx_size(d);
        assert size>0 && size<=1024;
    }
    return d;
}

requires current==23 || current==29;
ensures result==((current==23 && group==29) || (current==29 && group==23));
fn nt13_prove_retry_group(current,group) {return nt13_retry_group(current,group);}

// No ECDSA curve substitution, raw RSA, TLS 1.2 PKCS#1 v1.5 or unoffered
// signature scheme can satisfy the CertificateVerify gate.
ensures result==(offered!=0 && ((kind==1 && (scheme==0x0804 || scheme==0x0805 || scheme==0x0806)) ||
    (kind==2 && scheme==0x0403) || (kind==3 && scheme==0x0503) ||
    (kind==4 && scheme==0x0807) || (kind==5 && scheme==0x0603)));
fn nt13_prove_signature(kind,scheme,offered) {return nt13_signature(kind,scheme,offered);}

// Specify the state machine by message type, independently of the runtime
// phase order. Boundary checks cover both Finished and both kinds of Hello.
ensures result==((type==2 && phase==1 && last!=0) || (type==8 && phase==2) ||
    (type==13 && phase==3) || (type==11 && (phase==3 || phase==4)) ||
    (type==15 && phase==5) || (type==20 && phase==6 && last!=0) ||
    (type==4 && phase==8) || (type==24 && phase==8 && last!=0));
fn nt13_prove_dispatch(phase,type,last) {
    return nt13_next(phase,type,0) && nt13_boundary(type,last);
}

// Check the actual state write, including the no-op on a failed check.
// Only verified Finished can change a non-ready phase to established.
requires writable_bytes(s,8);
reads bytes(s,8);
modifies bytes(s,8);
ensures result || load64(s)==old(load64(s));
ensures !result || valid!=0;
ensures !result || !retry || (old(load64(s))==1 && type==2 && load64(s)==1);
ensures !result || retry || ((old(load64(s))==1 && type==2 && load64(s)==2) ||
    (old(load64(s))==2 && type==8 && load64(s)==3) ||
    (old(load64(s))==3 && type==13 && load64(s)==4) ||
    ((old(load64(s))==3 || old(load64(s))==4) && type==11 && load64(s)==5) ||
    (old(load64(s))==5 && type==15 && load64(s)==6) ||
    (old(load64(s))==6 && type==20 && load64(s)==8) ||
    (old(load64(s))==8 && (type==4 || type==24) && load64(s)==8));
ensures (old(load64(s))!=8 && load64(s)==8)==(old(load64(s))==6 && type==20 && !retry && valid);
fn nt13_prove_advance(s,type,retry,valid) {return nt13_advance(s,type,retry,valid);}

// The full Finished field must match for each negotiated hash. Inputs
// may be unaligned and do not have to be disjoint.
requires readable_bytes(p,32) && readable_bytes(q,32);
reads bytes(p,32),bytes(q,32);
modifies nothing;
ensures result==(forall i in 0..32: load8(p+i)==load8(q+i));
fn nt13_prove_finished256(p,q) {return nt13_finished_match(p,q,32);}

requires readable_bytes(p,48) && readable_bytes(q,48);
reads bytes(p,48),bytes(q,48);
modifies nothing;
ensures result==(forall i in 0..48: load8(p+i)==load8(q+i));
fn nt13_prove_finished384(p,q) {return nt13_finished_match(p,q,48);}

// Specify the 32 random octets of a HelloRetryRequest as four native
// little-endian words, independent of the big-endian wire reader.
requires readable_bytes(p,32);
reads bytes(p,32);
modifies nothing;
ensures result==(load64(p)==0x11619ae574ad21cf && load64(p+8)==0x91b8651e028c1dbe &&
    load64(p+16)==0x5e8cbb7a1611a2c2 && load64(p+24)==0x9c33a8c8e2099e07);
fn nt13_prove_retry_random(p) {return nt13_retry_random(p);}

// A truncated ServerHello must not access the session ID or any fields.
requires n<76;
reads nothing;
modifies nothing;
ensures !result;
fn nt13_prove_short_prefix(m,n,sid) {return nt13_server_prefix(m,n,sid);}

// Check every byte of the echoed session ID and both enclosing lengths
// at disjoint model addresses. No access to the extension tail is granted.
requires n>=76 && n<=65611 && readable_bytes(4096,76) && readable_bytes(131072,32);
reads bytes(4096,76),bytes(131072,32);
modifies nothing;
ensures result==(load8(4100)==3 && load8(4101)==3 && load8(4134)==32 &&
    (forall i in 0..32: load8(4135+i)==load8(131072+i)) && load8(4169)==0 &&
    ((load8(4170)<<8)|load8(4171))==n-76);
fn nt13_prove_server_prefix(n) {return nt13_server_prefix(4096,n,131072);}

ensures result==(version==0x0303 && ((type==22 && phase==1 && n>=1 && n<=16384) ||
    (type==20 && phase>=1 && phase<=6 && n==1) ||
    (type==23 && ((phase>=2 && phase<=6) || phase==8) && n>=17 && n<=16401)));
ensures !result || (n>0 && n+5<=17408);
ensures !result || type!=23 || (n-16>=1 && n-16<=16385);
fn nt13_prove_header(phase,type,version,n) {return nt13_header_ok(phase,type,version,n);}

ensures !result || (n>=5 && n<=262144);
ensures !result || type!=20 || (n==36 && d==32) || (n==52 && d==48);
ensures !result || type!=24 || n==5;
ensures !result || type!=15 || (n-8>0 && n-8<=1024);
ensures !result || type!=11 || (n-8>=6 && n-8<=262136);
fn nt13_prove_message_capacity(type,n,d) {return nt13_message_size(type,n,d);}

// Prefix copying never passes the input or destination. If input remains
// and the destination is incomplete, at least one byte is consumed.
requires have>=0 && have<=need && need<=262144 && available>=0;
ensures result>=0 && result<=available;
ensures have+result<=need && (have+result==need || result==available);
ensures (result==0)==(available==0 || have==need);
fn nt13_prove_take(have,need,available) {return nt13_take(have,need,available);}

ensures (result!=0)==((d==32 || d==48) && len>=1 && len<=32 && (n==0 || n==d) && size>=1 && size<=d);
ensures !result || (result==10+len+n && result<=128 && len+6<=255 && n<=255 && size<=65535);
fn nt13_prove_label(d,len,n,size) {return nt13_label_size(d,len,n,size);}

// These parser premises grant exactly the containing input span, even
// when truncated. No untrusted length is assumed well formed.
requires n>=0 && n<=65535 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures (result==4)==(current==29 && n==36 && load8(p)==0 && load8(p+1)==29 &&
    load8(p+2)==0 && load8(p+3)==32);
ensures (result==5)==(current==23 && n==69 && load8(p)==0 && load8(p+1)==23 &&
    load8(p+2)==0 && load8(p+3)==65 && load8(p+4)==4);
ensures result==0 || result==4 || result==5;
fn nt13_prove_share(p,n,current) {return nt13_share_offset(p,n,current);}

requires n>=0 && n<=65535 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==(n>2 && n-2<=4096 && ((load8(p)<<8)|load8(p+1))==n-2);
fn nt13_prove_cookie(p,n) {return nt13_cookie(p,n);}

requires n>=0 && n<=65535 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result==(n>=4 && (n&1)==0 && ((load8(p)<<8)|load8(p+1))==n-2);
fn nt13_prove_word_list(p,n) {return nt13_word_list(p,n);}

// Fix only the base address for this variable-offset read, leaving the
// entire entry, its uint24 length and the enclosing size symbolic.
requires n>=0 && n<=262136 && readable_bytes(4096,n);
modifies nothing;
ensures result==0 || (result>0 && result+5<=n);
ensures !result || result==((load8(4096)<<16)|(load8(4097)<<8)|load8(4098));
fn nt13_prove_entry(n) {return nt13_entry(4096,n);}

// For every in-bounds DER object the *only* acceptable extension vector
// is empty. State its offset directly so comparison needs no merged return.
requires n>=6 && n<=262136 && readable_bytes(4096,3);
requires size>0 && size<=n-5;
requires size==((load8(4096)<<16)|(load8(4097)<<8)|load8(4098));
requires readable_bytes(4099+size,2);
reads bytes(4096,3),bytes(4099+size,2);
modifies nothing;
ensures (result==size)==(!load8(4099+size) && !load8(4100+size));
fn nt13_prove_entry_extensions(n,size) {return nt13_entry(4096,n);}

// Exact AAD bytes for every possible outgoing TLSInnerPlaintext size.
requires n>=0 && n<=16384 && writable_bytes(p,5);
reads bytes(p,5);
modifies bytes(p,5);
ensures result==p+5 && load8(p)==23 && load8(p+1)==3 && load8(p+2)==3;
ensures ((load8(p+3)<<8)|load8(p+4))==n+17;
fn nt13_prove_aad(p,n) {return nt13_wire_header(p,ct13_record_size(n,1));}

// A secret erasure touches only one direction. The gap includes the
// other direction's keys and counters, which must remain live.
requires writable_bytes(d,304);
reads bytes(d,304);
modifies bytes(d,96),bytes(d+256,48);
ensures forall i in 0..64: load8(d+i)==0;
fn nt13_prove_forget_direction(d) {return nt13_forget_direction(d);}

requires writable_bytes(d,304);
reads bytes(d,304);
modifies bytes(d,96),bytes(d+256,48);
ensures forall i in 64..96: load8(d+i)==0;
fn nt13_prove_forget_iv(d) {return nt13_forget_direction(d);}

requires writable_bytes(d,304);
reads bytes(d,304);
modifies bytes(d,96),bytes(d+256,48);
ensures forall i in 0..48: load8(d+256+i)==0;
fn nt13_prove_forget_secret(d) {return nt13_forget_direction(d);}

// The exclusive end of the borrowed storage must be representable as a
// nonnegative word, matching the native crypto buffer contract.
requires h>0 && h<=0x7fffffffffffffff-192 && writable_bytes(h,192);
reads bytes(h+160,32);
modifies bytes(h+160,32);
ensures result==1;
ensures forall i in 0..32: load8(h+160+i)==0;
fn nt13_prove_forget_share(h) {return nt13_forget_share(h);}

// No partially negotiated metadata is exposed through the public getters.
requires readable_bytes(s,112);
reads bytes(s,112);
modifies nothing;
ensures result==(load64(s)==8);
fn nt13_prove_public_state(s) {
    let suite=nt13_suite(s);
    let alpn=nt13_alpn(s);
    let closed=nt13_peer_closed(s);
    if load64(s)!=8 {
        assert !closed && !alpn && !suite;
    }else {
        assert suite==load64(s+16) && alpn==load64(s+104);
        assert closed==(load64(s+72)!=0);
    }
    return nt13_ready(s);
}

requires readable_bytes(s,264);
requires load64(s+256)>=0 && load64(s+256)<16777216;
reads bytes(s,264);
modifies nothing;
ensures result==(load64(s)==8 && load64(s+80)==0 && load64(s+32)==0 && load64(s+256)<16777215);
ensures !result || (load64(s+256)+1>load64(s+256) && load64(s+256)+1<16777216);
fn nt13_prove_write_slot(s) {return ct13_can_send(s) && !nt13_key_update_needed(s);}

// After local close a KeyUpdate cannot cause new output. All other valid
// requests for a reciprocal change must queue a reply under the old key.
requires n>=0 && n<=262144 && readable_bytes(m,n);
reads bytes(m,n);
modifies nothing;
ensures result>=0 && result<=2;
ensures (result!=0)==(phase==8 && n==5 && (load8(m+4)==0 || load8(m+4)==1));
ensures (result==2)==(phase==8 && n==5 && load8(m+4)==1 && !closed);
fn nt13_prove_update(phase,closed,m,n) {return nt13_update_action(phase,closed,m,n);}

// No application plaintext before Finished, across a fragmented handshake,
// after close or over an unread record. Check the actual cursor writes.
requires writable_bytes(s,80);
reads bytes(s,80);
modifies bytes(s+56,16);
ensures result==(load64(s)==8 && !load64(s+48) && !old(load64(s+64)) &&
    !load64(s+72) && type==23 && n>=0 && n<=16384);
ensures !result || (load64(s+56)==0 && load64(s+64)==n);
ensures result || (load64(s+56)==old(load64(s+56)) && load64(s+64)==old(load64(s+64)));
fn nt13_prove_deliver(s,type,n) {return nt13_deliver(s,type,n);}

// At one model session address check arbitrary decrypted alert contents.
// Only close_notify may close reads. user_canceled grants no EOF permission.
requires writable_bytes(4096,21506);
reads bytes(4096,80),bytes(4448,96),bytes(4704,48),bytes(25600,2);
modifies bytes(4168,8),bytes(4448,96),bytes(4704,48);
ensures result==(load64(4096)==8 && !load64(4144) && !load64(4160) && !old(load64(4168)) &&
    n==2 && (load8(25600)==1 || load8(25600)==2) && (load8(25601)==0 || load8(25601)==90));
ensures (load64(4168)!=old(load64(4168)))==(result && load8(25601)==0);
ensures !result || load8(25601)!=0 || (load64(4168)==1 && !load64(4448) &&
    !load64(4488) && !load64(4520) && !load64(4704));
fn nt13_prove_alert(n) {return nt13_alert(4096,n);}

requires readable_bytes(s,80);
reads bytes(s,80);
modifies nothing;
ensures result==(load64(s)==8 && load64(s+72)!=0 && !load64(s+40) && !load64(s+48));
fn nt13_prove_eof(s) {return nt13_complete(s);}

// Include the full SHA-384 slots when checking the layout inherited from
// the older profile. Every end below is exclusive.
requires s>0 && s<=0x7fffffffffffffff-860160;
ensures result==860160;
fn nt13_prove_layout(s) {
    let tx=ct13_tx(s);let rx=ct13_rx(s);let master=ct13_master(s);
    let a=nt13_secret(tx);let b=nt13_secret(rx);let app=nt13_app(s);
    let control=nt13_control(s);let shared=nt13_shared(s);
    let transcript=ct13_transcript(s);let snapshot=ct13_snapshot(s);
    let label=ct13_label(s);let work=ct13_work(s);
    let raw=ct13_raw(s);let clear=ct13_clear(s);let stage=ct13_stage(s);
    let msg=ct13_msg(s);let wire=ct13_wire(s);let key=ct13_certs(s);
    let total=ct13_size();
    assert s+120<=tx && tx+96<=rx && rx+96<=master;
    assert master+48<=a && a+48<=b && b+48<=app;
    assert app+96<=s+800 && s+812<=control && control+64<=shared;
    assert shared+32<=transcript && transcript+1024<=snapshot && snapshot+1024<=label;
    assert label+128<=work && work+384<=raw;
    assert raw+16406<=clear && clear+16385<=stage && stage+8192<=msg;
    assert msg+262144<=wire && wire+16406<=key && key+1088<=s+total;
    return total;
}
