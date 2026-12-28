// Source contracts for the executable TLS 1.2 client. These roots call the
// same parsers, state transitions and wire transforms as nt12_feed/write.
import "../v12.flex";

// Only server Finished can advance to the application phase. An empty
// HelloRequest is a self-transition. No message advances past CCS.
ensures !result || (n>=4 && n<=1048576 && phase>=1 && phase<=8);
ensures result!=phase || !result || (type==0 && n==4);
ensures !result || result==phase || (result==2 && phase==1 && type==2)
    || (result==3 && phase==2 && type==11) || (result==4 && phase==3 && type==12)
    || (result==5 && phase==4 && type==13)
    || (result==6 && (phase==4 || phase==5) && type==14 && n==4)
    || (result==8 && phase==7 && type==20 && n==16);
ensures phase!=6 || !result;
ensures phase!=7 || (result==8)==(type==20 && n==16);
fn nt12_prove_next(phase,type,n) {return nt12_next(phase,type,n);}

requires writable_bytes(s,64);
reads bytes(s,64);
modifies bytes(s,8);
ensures result==(old(load64(s))==6 && !load64(s+56) && value==1);
ensures !result || load64(s)==7;
ensures result || load64(s)==old(load64(s));
fn nt12_prove_change_cipher(s,value) {return nt12_change_cipher(s,value);}

// All 96 verify_data bits matter. A successful transition erases both
// operands, while rejection leaves the phase and the operands untouched.
// The reassembly buffer is the one inside the actual session layout.
requires writable_bytes(s,55312);
reads bytes(s,376),bytes(s+55296,16);
modifies bytes(s,8),bytes(s+360,16),bytes(s+55296,16);
ensures result==(old(load64(s))==7 && last!=0 && n==16
    && old(load8(s+55296))==20 && old(load8(s+55297))==0
    && old(load8(s+55298))==0 && old(load8(s+55299))==12
    && (forall i in 0..12: old(load8(s+55300+i))==old(load8(s+360+i))));
ensures !result || (load64(s)==8 && (forall i in 0..16: !load8(s+55296+i) && !load8(s+360+i)));
ensures result || load64(s)==old(load64(s));
ensures result || (forall i in 0..16: load8(s+55296+i)==old(load8(s+55296+i)) && load8(s+360+i)==old(load8(s+360+i)));
fn nt12_prove_finished(s,n,last) {return nt12_accept_finished(s,nt12_msg(s),n,last);}

// This transition is called on decrypted alert plaintext. Check both
// alert bytes and the complete read-side traffic-key erasure.
requires s>0 && s<=0x7fffffffffffffff-21506;
requires writable_bytes(s,21506);
reads bytes(s,256),bytes(s+21504,2);
modifies bytes(s+80,8),bytes(s+192,64);
ensures result==(load64(s)==8 && !load64(s+56) && !old(load64(s+80))
    && n==2 && load8(s+21504)==1 && load8(s+21505)==0);
ensures !result || (load64(s+80)==1 && (forall i in 0..64: !load8(s+192+i)));
ensures result || load64(s+80)==old(load64(s+80));
fn nt12_prove_close(s,n) {return nt12_accept_close(s,nt12_clear(s),n);}

ensures !result || (version==0x0303 && phase>=1 && phase<=8 && n>=1 && n<=16408);
ensures !result || phase>5 || (type==22 && n<=16384);
ensures !result || (phase==6)==(type==20);
ensures !result || type!=20 || n==1;
ensures !result || phase!=7 || (type==22 && n>=17 && n<=40);
ensures !result || type==20 || type==22 || (phase==8 && (type==21 || type==23));
ensures !result || type!=21 || n==18 || n==26;
fn nt12_prove_header(phase,suite,type,version,n) {
    return nt12_header_ok(phase,suite,type,version,n);
}

requires phase==7 || phase==8;
ensures result<0 || (suite==0xcca8 || suite==0xcca9 || suite==0xc02b || suite==0xc02c
    || suite==0xc02f || suite==0xc030);
ensures result== -1 || (result>=0 && result<=16384 && (result!=0 || type==23));
ensures result<0 || type!=21 || result==2;
ensures result<0 || phase!=7 || (result>=1 && result<=16);
fn nt12_prove_protected(phase,suite,type,n) {
    if !nt12_header_ok(phase,suite,type,0x0303,n) {return -1;}
    return n-nt12_overhead(suite);
}

// TLS 1.2 suite selection determines both the PRF digest and AEAD
// format. Check against independent suite IDs and exact key-block sizes.
ensures (result!=0)==(suite==0xc02b || suite==0xc02c || suite==0xc02f
    || suite==0xc030 || suite==0xcca8 || suite==0xcca9);
ensures (result==40)==(suite==0xc02b || suite==0xc02f);
ensures (result==72)==(suite==0xc02c || suite==0xc030);
ensures (result==88)==(suite==0xcca8 || suite==0xcca9);
fn nt12_prove_material(suite) {
    if !nt12_suite_ok(suite) {return 0;}
    let d=nt12_digest(suite);
    let k=nt12_keylen(suite);
    let v=nt12_ivlen(suite);
    let size=nt12_blocklen(suite);
    assert d==32 || d==48;
    assert (d==48)==(suite==0xc02c || suite==0xc030);
    assert k==16 || k==32;
    assert v==4 || v==12;
    assert k<2*k && 2*k<2*k+v && 2*k+v<size && 2*k+2*v==size;
    assert size<=88 && size+112<=256;
    return size;
}

requires d==32 || d==48;
requires remaining>0 && remaining<=88;
ensures result>0 && result<=d && result<=remaining;
ensures result==remaining || result==d;
ensures remaining-result>=0 && remaining-result<remaining;
fn nt12_prove_prf_step(d,remaining) {return cr_kdf_take(d,remaining);}

// One model session at 4096, with arbitrary previous traffic state and
// arbitrary key material. Use one concrete suite per key-block format
// to let the checker resolve all 128 output bytes at fixed offsets.

requires writable_bytes(4096,2048);
reads bytes(4096,2048);
modifies bytes(4096+16,8),bytes(4096+128,128);
ensures result && !load64(4096+128) && !load64(4096+192);
ensures forall i in 0..16: load8(4096+136+i)==old(load8(4096+1904+i))
    && load8(4096+200+i)==old(load8(4096+1920+i));
ensures forall i in 0..4: load8(4096+168+i)==old(load8(4096+1936+i))
    && load8(4096+232+i)==old(load8(4096+1940+i));
fn nt12_prove_install_aes128() {
    store64(4096+16,0xc02b);
    return nt12_install(4096,nt12_schedule(4096)+112);
}

requires writable_bytes(4096,2048);
reads bytes(4096,2048);
modifies bytes(4096+16,8),bytes(4096+128,128);
ensures result && !load64(4096+128) && !load64(4096+192);
ensures forall i in 0..32: load8(4096+136+i)==old(load8(4096+1904+i))
    && load8(4096+200+i)==old(load8(4096+1936+i));
ensures forall i in 0..4: load8(4096+168+i)==old(load8(4096+1968+i))
    && load8(4096+232+i)==old(load8(4096+1972+i));
fn nt12_prove_install_aes256() {
    store64(4096+16,0xc030);
    return nt12_install(4096,nt12_schedule(4096)+112);
}

requires writable_bytes(4096,2048);
reads bytes(4096,2048);
modifies bytes(4096+16,8),bytes(4096+128,128);
ensures result && !load64(4096+128) && !load64(4096+192);
ensures forall i in 0..32: load8(4096+136+i)==old(load8(4096+1904+i))
    && load8(4096+200+i)==old(load8(4096+1936+i));
ensures forall i in 0..12: load8(4096+168+i)==old(load8(4096+1968+i))
    && load8(4096+232+i)==old(load8(4096+1980+i));
fn nt12_prove_install_chacha() {
    store64(4096+16,0xcca8);
    return nt12_install(4096,nt12_schedule(4096)+112);
}

// Every byte of the RFC 5246 additional data is fixed by the sequence,
// type, version and plaintext length. This also covers zero-length data.
requires writable_bytes(p,13);
requires type>=0 && type<=255 && n>=0 && n<=16384;
reads bytes(p,13);
modifies bytes(p,13);
ensures result==seq;
ensures load8(p+8)==type && load8(p+9)==3 && load8(p+10)==3;
ensures load8(p+11)==n>>8 && load8(p+12)==(n&255);
fn nt12_prove_aad(p,seq,type,n) {
    return cr_load64be(nt12_aad(p,seq,type,n));
}

// Use adjacent disjoint fields. Sequence number, IV and explicit nonce
// are arbitrary. Neither the key nor the IV may be modified.
requires writable_bytes(d,84);
reads bytes(d,84);
modifies bytes(d+64,12);
ensures result==d+64;
ensures forall i in 0..4: load8(d+64+i)==old(load8(d+40+i));
ensures forall i in 0..8: load8(d+68+i)==old(load8(d+76+i));
fn nt12_prove_gcm_nonce(d) {return nt12_nonce(d,d+64,d+76);}

requires writable_bytes(d,76);
reads bytes(d,76);
modifies bytes(d+64,12);
ensures forall i in 0..4: load8(d+64+i)==old(load8(d+40+i));
ensures result==old(load64(d));
fn nt12_prove_chacha_nonce(d) {
    let q=nt12_nonce(d,d+64,0);
    return cr_load64be(q+4)^cr_load64be(d+44);
}

ensures result==(seq>=0 && seq<16777216);
ensures !result || (seq+1>seq && seq+1<=16777216);
fn nt12_prove_sequence(seq) {return nt12_sequence_ok(seq);}

ensures result== -1 || (n>=0 && n<=16384 && result>=5 && result<=16413);
ensures result<0 || encrypted || result==5+n;
ensures result<0 || !encrypted || result==21+n || result==29+n;
ensures result<0 || !encrypted || (result==21+n)==(suite==0xcca8 || suite==0xcca9);
fn nt12_prove_wire_size(suite,n,encrypted) {return nt12_record_size(suite,n,encrypted);}

requires writable_bytes(p,4);
requires type>=0 && type<=255 && n>=4 && n<=1048576;
reads bytes(p,4);
modifies bytes(p,4);
ensures load8(p)==type && result==n;
fn nt12_prove_handshake_length(p,type,n) {
    nt12_handshake_header(p,type,n);
    return nt12_u24(p+1)+4;
}

// Validate the exact two variable-width prefixes of the server flight.
requires n>=0 && n<=65611 && readable_bytes(m,n);
reads bytes(m,n);
modifies nothing;
ensures !result || (result>=44 && result<=76 && result<=n && result==44+load8(m+38));
ensures !result || (load8(m+4)==3 && load8(m+5)==3 && !load8(m+result-3));
ensures !result || 256*load8(m+42+load8(m+38))+load8(m+43+load8(m+38))==n-44-load8(m+38);
fn nt12_prove_hello_fields(m,n) {return nt12_hello_fields(m,n);}

requires n>=0 && n<=1101 && readable_bytes(m,n);
reads bytes(m,n);
modifies nothing;
ensures !result || (n>12+result && load8(m+4)==3 && !load8(m+5) && load8(m+7)==result);
ensures !result || (result==32 && load8(m+6)==29)
    || (result==65 && load8(m+6)==23 && load8(m+8)==4);
ensures !result || 256*load8(m+10+result)+load8(m+11+result)==n-12-result;
fn nt12_prove_parameter_size(m,n) {return nt12_parameter_size(m,n);}

// A TLS 1.3 offer rejects both RFC 8446 downgrade markers. A TLS 1.2
// offer to a 1.3-capable peer may legitimately receive the 01 suffix.
requires maximum==0x0303 || maximum==0x0304;
ensures result==(maximum==0x0304 && (tail&0xfffffffffffffffe)==0x444f574e47524400);
fn nt12_prove_downgrade(maximum,tail) {return nt12_downgrade(maximum,tail);}

requires readable_bytes(p,32);
reads bytes(p,32);
modifies nothing;
ensures result==(load64(p)==0x11619ae574ad21cf && load64(p+8)==0x91b8651e028c1dbe
    && load64(p+16)==0x5e8cbb7a1611a2c2 && load64(p+24)==0x9c33a8c8e2099e07);
fn nt12_prove_retry_random(p) {return nt12_retry_random(p);}

// Independent key-oriented allowlist. The RSA schemes use rsaEncryption
// keys. Legacy ECDSA hashes are independent of the three certificate curves.
ensures result==((kind==1 && (suite==0xc02f || suite==0xc030 || suite==0xcca8)
        && ((scheme>=0x0804 && scheme<=0x0806) || scheme==0x0401 || scheme==0x0501 || scheme==0x0601))
    || ((suite==0xc02b || suite==0xc02c || suite==0xcca9)
        && ((kind==4 && scheme==0x0807) || ((kind==2 || kind==3 || kind==5)
            && (scheme==0x0403 || scheme==0x0503 || scheme==0x0603)))));
fn nt12_prove_authentication(suite,kind,scheme) {
    return nt12_signature_ok(suite,kind,scheme);
}

// The record and handshake reassembly loops both take the smaller of
// the outstanding bytes and the available input. Neither can overrun.
requires remaining>=0 && available>=0 && remaining<available;
ensures result==remaining && result>=0 && result<available;
ensures (result==0)==(remaining==0);
fn nt12_prove_take_remaining(remaining,available) {return nt12_take(remaining,available);}

requires remaining>=0 && available>=0 && remaining>=available;
ensures result==available && result>=0 && result<=remaining;
ensures (result==0)==(available==0);
fn nt12_prove_take_available(remaining,available) {return nt12_take(remaining,available);}

// The caller has authenticated this record. Check the only application
// publication path and its exact effect on the pending plaintext range.
requires writable_bytes(s,88);
reads bytes(s,88);
modifies bytes(s+64,16);
ensures result==(type==23 && load64(s)==8 && !load64(s+56) && !old(load64(s+72))
    && !load64(s+80) && n>=0 && n<=16384);
ensures !result || (load64(s+64)==0 && load64(s+72)==n);
ensures result || (load64(s+64)==old(load64(s+64)) && load64(s+72)==old(load64(s+72)));
fn nt12_prove_publish(s,type,n) {return nt12_publish(s,type,n);}

// Peer close blocks data writes but leaves a reciprocal alert possible.
requires readable_bytes(s,136);
requires load64(s+128)>=0 && load64(s+128)<16777216;
reads bytes(s,136);
modifies nothing;
ensures result==(load64(s)==8 && !load64(s+40) && !load64(s+80)
    && !load64(s+88) && load64(s+128)+1<16777216);
fn nt12_prove_write(s) {
    let can_send=nt12_can_send(s);
    assert can_send==(load64(s)==8 && !load64(s+40) && !load64(s+88));
    return nt12_can_write(s);
}

requires writable_bytes(s,48);
requires load64(s+32)>=0 && load64(s+32)<=17408;
requires load64(s+40)>=0 && load64(s+40)<=17408-load64(s+32);
reads bytes(s,48);
modifies bytes(s+32,16);
ensures result==(load64(s)>=0 && n>=0 && n<=old(load64(s+40)));
ensures !result || load64(s+40)==old(load64(s+40))-n;
ensures !result || load64(s+32)>=0;
ensures !result || load64(s+40)==0 || load64(s+32)==old(load64(s+32))+n;
ensures !result || load64(s+40)!=0 || load64(s+32)==0;
ensures result || (load64(s+32)==old(load64(s+32)) && load64(s+40)==old(load64(s+40)));
fn nt12_prove_drain(s,n) {return nt12_drain(s,n);}

// The five unique bits correspond to the only possible ServerHello
// extensions. Inserting a new extension strictly increases the mask.
requires seen>=0 && seen<=31;
ensures (result==1)==(type==0xff01 && !(seen&1));
ensures (result==2)==(type==23 && !(seen&2));
ensures (result==4)==(type==0 && !(seen&4));
ensures (result==8)==(type==11 && !(seen&8));
ensures (result==16)==(type==16 && !(seen&16));
ensures !result || result==1 || result==2 || result==4 || result==8 || result==16;
ensures !result || ((seen|result)>seen && (seen|result)<=31);
fn nt12_prove_extension(seen,type) {return nt12_fresh_extension(seen,type);}

ensures result==((seen&1)!=0 && (seen&2)!=0 && (mask!=2 || alpn==2));
fn nt12_prove_requirements(seen,mask,alpn) {return nt12_extensions_ok(seen,mask,alpn);}

// Check the fixed layout relative to an arbitrary representable base.
// 16413 is the largest record including header and GCM explicit nonce.
requires s>0 && s<=0x7fffffffffffffff-1103872;
reads nothing;
modifies nothing;
ensures result==1103872 && s+result>s;
fn nt12_prove_storage(s) {
    let tx=nt12_tx(s);let rx=nt12_rx(s);let random=nt12_random(s);
    let peer=nt12_peer(s);let expected=nt12_expected(s);let aead=nt12_aead_work(s);
    let key=nt12_authkey(s);let work=nt12_work(s);let schedule=nt12_schedule(s);
    let transcript=nt12_transcript(s);let snapshot=nt12_snapshot(s);
    let raw=nt12_raw(s);let clear=nt12_clear(s);let wire=nt12_wire(s);
    let msg=nt12_msg(s);let size=nt12_size();
    assert tx+64==rx && rx+64==random && random+32==peer;
    assert peer+65<=expected && expected+16<=aead && aead+32<=key;
    assert key+1088==work && work+16*16==schedule && schedule+256==transcript;
    assert transcript+1024==snapshot && snapshot+1024==raw && work+2560==raw;
    assert raw+16413<=clear && clear+16384<=wire;
    assert wire+17408==msg && msg+1048576==s+size && msg+76+65791<=s+size;
    return size;
}
