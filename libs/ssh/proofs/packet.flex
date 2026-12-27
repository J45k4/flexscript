import "../packet.flex";

ensures (result<0)==(n<1 || n>262124);
ensures result<0 || (result>=4 && result<=19 && n+result+1<=262144);
ensures result<0 || !protected || ((n+result+1)&15)==0;
ensures result<0 || protected || ((n+result+5)&7)==0;
fn sp_prove_padding(n,protected) {return sp_padding(n,protected);}

ensures !result || (n>=12 && n<=262144 && result>=16 && result<=262164);
ensures !result || (protected && result==n+20 && (n&15)==0)
    || (!protected && result==n+4 && (result&7)==0);
fn sp_prove_length(n,protected) {return sp_wire_size(n,protected);}

ensures !result || (result>=1 && result==n-pad-1 && n<=262144 && pad>=4 && pad<=255);
ensures result || n<12 || n>262144 || pad<4 || pad>255 || n<=pad+1;
fn sp_prove_payload(n,pad) {return sp_payload_size(n,pad);}

requires n>=1 && n<=262124;
ensures result==n;
fn sp_prove_frame(n,protected) {
    let pad=sp_padding(n,protected);
    let body=n+pad+1;
    let total=sp_wire_size(body,protected);
    assert total>=16 && total<=262164;
    return sp_payload_size(body,pad);
}

ensures !result || (packets+1>0 && packets+1<=16777216 && bytes>=0 && bytes<2147483648);
ensures !result || (counter+1!=0 && counter+1!=counter);
fn sp_prove_budget(packets,bytes,counter) {return sp_can_use(packets,bytes,counter);}

requires writable_bytes(d,64);
requires load64(d+56)==1;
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
requires load64(4152)==1;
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

// Neither packet entry point may touch the caller's payload or wire
// buffer once a protected direction has reached any hard limit.
requires writable_bytes(4096,64);
reads bytes(4096,64);
modifies bytes(4116,8),bytes(4128,16),bytes(4152,8);
ensures result==0;
fn sp_prove_exhausted(wire,p) {
    store64(4152,1);store64(4128,0);store64(4136,0);
    cr_store64be(4116,-1);
    let nonce=sp_pack(4096,wire,p,1)|sp_unpack(4096,wire,36);
    cr_store64be(4116,0);store64(4128,2147483648);
    let bytes=sp_pack(4096,wire,p,1)|sp_unpack(4096,wire,36);
    store64(4128,0);store64(4136,16777216);
    let packets=sp_pack(4096,wire,p,1)|sp_unpack(4096,wire,36);
    return nonce|bytes|packets;
}
