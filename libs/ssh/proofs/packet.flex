import "../packet.flex";

ensures (result<0)==(n<1 || n>262124 || cipher<0 || cipher>3);
ensures result<0 || (result>=4 && result<=19 && n+result+1>=8 && n+result+1<=262144);
ensures result<0 || cipher==0 || cipher==3 || ((n+result+1)&15)==0;
ensures result<0 || cipher!=3 || (result<=11 && ((n+result+1)&7)==0);
ensures result<0 || cipher || ((n+result+5)&7)==0;
fn sp_prove_padding(n,cipher) {return sp_padding(n,cipher);}

ensures !result || (n>=8 && n<=262144 && result>=16 && result<=262164);
ensures !result || ((cipher==1 || cipher==2) && n>=16 && result==n+20 && (n&15)==0)
    || (cipher==3 && result==n+20 && (n&7)==0)
    || (!cipher && n>=12 && result==n+4 && (result&7)==0);
ensures result || n<8 || n>262144 || cipher<0 || cipher>3
    || (!cipher && ((n+4)&7)) || (cipher==3 && (n&7))
    || ((cipher==1 || cipher==2) && (n&15));
fn sp_prove_length(n,cipher) {return sp_wire_size(n,cipher);}

ensures !result || (result>=1 && result==n-pad-1 && n<=262144 && pad>=4 && pad<=255);
ensures result || n<8 || n>262144 || pad<4 || pad>255 || n<=pad+1;
fn sp_prove_payload(n,pad) {return sp_payload_size(n,pad);}

// Compose the checked encoder and decoder contracts for every cipher.
requires n>=1 && n<=262124 && cipher>=0 && cipher<=3;
ensures result==n;
fn sp_prove_frame(n,cipher) {
    let pad=sp_prove_padding(n,cipher);
    let body=n+pad+1;
    let total=sp_prove_length(body,cipher);
    assert total>=16 && total<=262164;
    return sp_payload_size(body,pad);
}

// Every accepted body fits the primitive's block counter, including
// incoming frames using more padding than the local encoder emits.
ensures !result || (result==n+20 && result-4>=n+16 && result<=262164);
fn sp_prove_block_limit(n,cipher) {
    if !cipher {return 0;}
    let total=sp_wire_size(n,cipher);
    if !total {return 0;}
    if cipher==3 {
        let valid=cr_chacha_fits(1,n);
        assert valid && 1+((n-1)>>6)<=4096;
    }else {
        let lengths=cr_gcm_lengths(16*cipher,4,n);
        let last=cr_gcm_counter(n-1);
        assert lengths && last<=16385;
    }
    return total;
}

// The unauthenticated header and first four keystream bytes are arbitrary.
// Neither buffer can be written before the tag check.
requires readable_bytes(4096,4) && readable_bytes(8192,4);
reads bytes(4096,4),bytes(8192,4);
modifies nothing;
ensures !result || (result>=28 && result<=262164 && ((result-20)&7)==0);
fn sp_prove_chacha_length() {
    let n=sp_chacha_length_xor(4096,8192);
    assert n>=0 && n<=0xffffffff;
    assert forall i in 0..4: ((n>>(24-8*i))&255)==(load8(4096+i)^load8(8192+i));
    return sp_wire_size(n,3);
}

requires writable_bytes(p,12);
requires seq>=0 && seq<=0xffffffff;
reads bytes(p,12);
modifies bytes(p,12);
ensures result==p && load64(p)==0;
ensures forall i in 0..4: load8(p+8+i)==((seq>>(24-8*i))&255);
fn sp_prove_chacha_nonce(p,seq) {return sp_chacha_nonce(p,seq);}

ensures !result || (packets+1>0 && packets+1<=16777216 && bytes>=0 && bytes<2147483648);
ensures !result || (counter+1!=0 && counter+1!=counter);
fn sp_prove_budget(packets,bytes,counter) {return sp_can_use(packets,bytes,counter);}

requires writable_bytes(d,64);
requires load64(d+56)==1 || load64(d+56)==2;
requires total>=16 && total<=262164;
reads bytes(d,64);
modifies bytes(d+20,8),bytes(d+32,24);
ensures load64(d+32)==old(load64(d+32))+total;
ensures load64(d+40)==old(load64(d+40))+1;
ensures load64(d+48)==((old(load64(d+48))+1)&0xffffffff);
ensures result==1;
fn sp_prove_nonce(d,total) {
    let before=cr_load64be(d+20);
    let ok=sp_advance(d,total);
    let after=cr_load64be(d+20);
    assert after==before+1 && after!=before;
    return ok;
}

// Compose the actual availability guard and state update for a protected
// direction. The final counter value and exhausted budgets must block the
// next packet. A rejected step cannot change the traffic state.
requires writable_bytes(4096,64);
requires load64(4152)==1 || load64(4152)==2;
requires total>=36 && total<=262164;
reads bytes(4096,64);
modifies bytes(4116,8),bytes(4128,24);
ensures !result || (load64(4128)>old(load64(4128)) && load64(4128)<2147483648+262164);
ensures !result || (load64(4136)==old(load64(4136))+1 && load64(4136)<=16777216);
ensures result || (forall i in 0..64: load8(4096+i)==old(load8(4096+i)));
fn sp_prove_protected_step(total) {
    let before=cr_load64be(4116);
    let bytes=load64(4128);let packets=load64(4136);
    let allowed=sp_available(4096);
    assert allowed==(before!= -1 && bytes>=0 && bytes<2147483648 && packets>=0 && packets<16777216);
    if !allowed {return 0;}
    sp_advance(4096,total);
    let after=cr_load64be(4116);
    assert after==before+1 && after!=0;
    let next=sp_available(4096);
    assert next==(after!= -1 && bytes+total<2147483648 && packets+1<16777216);
    return 1;
}

// The sequence itself is the ChaCha packet nonce. A usable state cannot
// wrap even on the last allowed step. No GCM counter bytes are touched.
requires writable_bytes(4096,64) && load64(4152)==3;
requires total>=28 && total<=262164;
reads bytes(4096,64);
modifies bytes(4128,24);
ensures !result || (load64(4128)==old(load64(4128))+total && load64(4128)<2147483648+262164);
ensures !result || (load64(4136)==old(load64(4136))+1 && load64(4136)<=16777216);
ensures !result || (load64(4144)==old(load64(4144))+1 && load64(4144)>0 && load64(4144)<=0xffffffff);
ensures result || (forall i in 0..64: load8(4096+i)==old(load8(4096+i)));
fn sp_prove_chacha_step(total) {
    let seq=load64(4144);let bytes=load64(4128);let packets=load64(4136);
    let allowed=sp_available(4096);
    assert allowed==(seq>=0 && seq<0xffffffff && bytes>=0 && bytes<2147483648 && packets>=0 && packets<16777216);
    if !allowed {return 0;}
    sp_advance(4096,total);
    let next=sp_available(4096);
    assert next==(seq+1<0xffffffff && bytes+total<2147483648 && packets+1<16777216);
    return 1;
}

// Neither packet entry point may touch the caller's payload or wire
// buffer once a protected direction has reached any hard limit.
fn sp_gcm_exhausted(wire,p,cipher) {
    store64(4152,cipher);store64(4128,0);store64(4136,0);
    cr_store64be(4116,-1);
    let nonce=sp_pack(4096,wire,p,1)|sp_unpack(4096,wire,36);
    cr_store64be(4116,0);store64(4128,2147483648);
    let bytes=sp_pack(4096,wire,p,1)|sp_unpack(4096,wire,36);
    store64(4128,0);store64(4136,16777216);
    let packets=sp_pack(4096,wire,p,1)|sp_unpack(4096,wire,36);
    return nonce|bytes|packets;
}

requires writable_bytes(4096,64);
reads bytes(4096,64);
modifies bytes(4116,8),bytes(4128,16),bytes(4152,8);
ensures result==0;
fn sp_prove_exhausted(wire,p) {
    return sp_gcm_exhausted(wire,p,1)|sp_gcm_exhausted(wire,p,2);
}

requires writable_bytes(4096,64);
reads bytes(4096,64);
modifies bytes(4128,32);
ensures result==0;
fn sp_prove_chacha_exhausted(wire,p) {
    store64(4152,3);store64(4128,0);store64(4136,0);
    store64(4144,0xffffffff);
    let seq=sp_pack(4096,wire,p,1)|sp_unpack(4096,wire,28)|sp_peek(4096,wire);
    store64(4144,0);store64(4128,2147483648);
    let bytes=sp_pack(4096,wire,p,1)|sp_unpack(4096,wire,28);
    store64(4128,0);store64(4136,16777216);
    let packets=sp_pack(4096,wire,p,1)|sp_unpack(4096,wire,28);
    return seq|bytes|packets;
}
