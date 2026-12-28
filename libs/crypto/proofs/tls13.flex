import "../tls13.flex";

// The two dispatch tables are policy boundaries. Check them against
// independent, type-oriented specifications for arbitrary word arguments.
ensures result==((type==1 && phase==6) || (type==2 && phase==1)
    || (type==8 && phase==2) || (type==11 && phase==3)
    || (type==15 && phase==4) || (type==20 && (phase==5 || phase==7))
    || ((type==4 || type==24) && phase==8));
fn ct13_prove_dispatch(phase,type) {return ct13_expected(phase,type);}

ensures !result || (n>0 && n<=16401 && (version==0x0303 || (version==0x0301 && phase==6)));
ensures !result || type==20 || type==22 || type==23;
ensures !result || type!=22 || ((phase==1 || phase==6) && n<=16384);
ensures !result || type!=20 || (n==1 && phase>=1 && phase<=7 && phase!=6);
ensures !result || type!=23 || (phase>=2 && phase<=8 && phase!=6 && n>=17);
ensures !result || phase!=8 || type==23;
fn ct13_prove_header(phase,type,version,n) {return ct13_header_ok(phase,type,version,n);}

ensures !result || (n-16>=1 && n-16<=16385);
ensures result || n<17 || n>16401;
fn ct13_prove_protected_size(n) {return ct13_protected_size_ok(n);}

ensures (result<0)==(n<0 || n>16384);
ensures result<0 || (result>=5 && result<=16406);
ensures result<0 || !encrypted || result-5-16-1==n;
ensures result<0 || encrypted || result-5==n;
fn ct13_prove_size(n,encrypted) {return ct13_record_size(n,encrypted);}

// Split the two exhaustive minimum cases so the verifier can check the
// selected length and zero-progress condition within the normal work limit.
requires remaining>=0 && available>=0 && remaining<available;
ensures result==remaining && result>=0 && result<available;
ensures (result==0)==(remaining==0);
fn ct13_prove_take(remaining,available) {return ct13_take(remaining,available);}

requires remaining>=0 && available>=0 && remaining>=available;
ensures result==available && result>=0 && result<=remaining;
ensures (result==0)==(available==0);
fn ct13_prove_take_available(remaining,available) {return ct13_take(remaining,available);}

ensures !result || (seq+1>seq && seq+1<=16777216);
ensures result || seq<0 || seq>=16777216;
fn ct13_prove_sequence(seq) {return ct13_sequence_ok(seq);}

requires writable_bytes(p,4);
modifies bytes(p,4);
reads bytes(p,4);
requires type>=0 && type<=255 && n>=4 && n<=262144;
ensures load8(p)==type && result==n;
fn ct13_prove_message_header(p,type,n) {
    ct13_header(p,type,n);
    return ct13_u24(p+1)+4;
}

// Check all 96 nonce bits from the live traffic state, with no writes to
// either the record counter or the IV. The output follows the state here.
requires writable_bytes(d,108);
modifies bytes(d+96,12);
reads bytes(d,108);
ensures load8(d+96)==old(load8(d+72)) && load8(d+97)==old(load8(d+73));
ensures load8(d+98)==old(load8(d+74)) && load8(d+99)==old(load8(d+75));
ensures result==old(load64(d));
fn ct13_prove_nonce(d) {
    let q=ct13_nonce(d,d+96);
    return cr_load64be(q+4)^cr_load64be(d+76);
}

requires writable_bytes(s,88);
reads bytes(s,88);
modifies nothing;
ensures result==(load64(s)==8 && load64(s+80)==0 && load64(s+32)==0);
fn ct13_prove_send_policy(s) {return ct13_can_send(s);}

requires readable_bytes(s,264);
requires load64(s+256)>=0 && load64(s+256)<16777216;
reads bytes(s,8),bytes(s+80,8),bytes(s+256,8);
modifies nothing;
ensures result==(load64(s)==8 && load64(s+80)==0 && load64(s+256)+1==16777216);
fn ct13_prove_update_policy(s) {return crypto_tls13_key_update_needed(s);}

// Drain preserves the end of the pending flight, never wraps the queue
// cursor, and leaves it at zero on completion. Invalid counts are a no-op.
requires writable_bytes(s,40);
requires load64(s+24)>=0 && load64(s+24)<=270336;
requires load64(s+32)>=0 && load64(s+32)<=270336-load64(s+24);
reads bytes(s,40);
modifies bytes(s+24,16);
ensures result==(n>=0 && n<=old(load64(s+32)));
ensures !result || load64(s+32)==old(load64(s+32))-n;
ensures !result || load64(s+24)>=0;
ensures !result || load64(s+32)==0 || load64(s+24)==old(load64(s+24))+n;
ensures !result || load64(s+32)!=0 || load64(s+24)==0;
ensures result || (load64(s+24)==old(load64(s+24)) && load64(s+32)==old(load64(s+32)));
fn ct13_prove_drain(s,n) {return crypto_tls13_drain(s,n);}
