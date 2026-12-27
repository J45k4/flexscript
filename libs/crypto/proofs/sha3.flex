import "../sha3.flex";

// Prove the column parity and its exact read footprint on arbitrary lanes.
requires readable_bytes(s,168);
reads bytes(s,8), bytes(s+40,8), bytes(s+80,8), bytes(s+120,8), bytes(s+160,8);
modifies nothing;
ensures result == (load64(s)^load64(s+40)^load64(s+80)^load64(s+120)^load64(s+160));
fn proof_sha3_column(s) {return cr_sha3_column(s);}

// Theta wraps bit 63 into bit zero, even for signed-negative right parity.
reads nothing;
modifies nothing;
ensures (result^left) == ((right<<1)|(right<0));
fn proof_sha3_theta(left,right) {return cr_sha3_theta(left,right);}

// Chi flips exactly those bits with a clear next lane and a set second
// neighbor. Check all five writes, including the wrap across the row end.
requires writable_bytes(p,40);
reads bytes(p,40);
modifies bytes(p,40);
ensures (load64(p)^a) == (c&(~b));
ensures (load64(p+8)^b) == (d&(~c));
ensures (load64(p+16)^c) == (e&(~d));
ensures (load64(p+24)^d) == (a&(~e));
ensures (load64(p+32)^e) == (b&(~a));
fn proof_sha3_row(p,a,b,c,d,e) {return cr_sha3_row(p,a,b,c,d,e,0);}

// Both delimited suffixes fit before the final pad bit. Only the two
// addressed bytes can change, including when both bits land in one byte.
requires suffix==6 || suffix==0x1f;
requires writable_bytes(first,1) && writable_bytes(last,1);
reads bytes(first,1), bytes(last,1);
modifies bytes(first,1), bytes(last,1);
ensures (load8(first)^old(load8(first))) == (suffix|((first==last)<<7));
ensures (load8(last)^old(load8(last))) == (0x80|((first==last)*suffix));
fn proof_sha3_pad(first,last,suffix) {return cr_sha3_pad(first,last,suffix);}

// Absorbing and squeezing both use this bound. A nonempty step consumes
// the remainder or reaches the rate exactly, never entering the capacity.
requires rate>=1 && rate<=168 && pos>=0 && pos<rate && n>=0;
ensures result>=0;
ensures result<=n;
ensures (result==0)==(n==0);
ensures result<=rate-pos;
ensures result==n || result==rate-pos;
fn proof_sha3_take(rate,pos,n) {return cr_sha3_take(rate,pos,n);}

// SHA3-256 and SHAKE256 share a rate. The domain and phase distinguish
// them, and only the squeeze phase may defer a permutation at offset 136.
requires ctx>0 && ctx<=0x7fffffffffffffff-224 && readable_bytes(ctx,224);
reads bytes(ctx+200,24);
modifies nothing;
fn proof_sha3_phase(ctx) {
    let sha=cr_sha3_valid(ctx,136,6,0);
    let absorb=cr_sha3_valid(ctx,136,0x1f,0);
    let output=cr_sha3_valid(ctx,136,0x1f,1);
    let pos=load64(ctx+216);
    assert !sha || (!absorb && !output && pos>=0 && pos<136);
    assert !absorb || (output && pos>=0 && pos<136);
    assert !output || (pos>=0 && pos<=136);
    assert !output || load64(ctx+208)!=-0x1f || !absorb;
    return 0;
}
