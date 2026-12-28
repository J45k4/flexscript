// Local implementation properties for FIPS 203 ML-KEM-768. The native
// tests cover the complete algorithms, including all reductions in range.
import "../mlkem.flex";

// Both butterfly outputs are canonical residues, including the case
// x=y=0 where the provisional sum is exactly -q.
requires x>=0 && x<3329 && y>=0 && y<3329;
reads nothing;
modifies nothing;
fn mlkem_prove_butterfly(x,y) {
    let sum=cr_mlkem_add(x,y);let difference=cr_mlkem_sub(x,y);
    assert sum>=0 && sum<3329;
    assert sum==x+y || sum==x+y-3329;
    assert difference>=0 && difference<3329;
    assert difference==x-y || difference==x-y+3329;
    return 0;
}

// A 25-bit input covers the largest pair multiply-accumulate. Check the
// machine-word quotient bounds and the subtraction used for reduction.
reads nothing;
modifies nothing;
fn mlkem_prove_reduction_word(word) {
    let x=word&0x1ffffff;
    let quotient=cr_mlkem_quotient(x);let residue=cr_mlkem_reduce(x);
    assert 2*3328*3328+3328<33554432;
    assert 20642679*3329==(1<<36)+1655;
    assert 1655*33554432<(1<<36);
    assert x*20642679>=0 && x*20642679<(1<<50);
    assert quotient>=0 && quotient<=10079;
    assert residue==x-3329*quotient;
    return 0;
}

// Decompression picks the nearest integer to q*x/2^d, rounding a tie
// upward. Verify the signed error bounds for all three wire widths.
reads nothing;
modifies nothing;
fn mlkem_prove_decompression(word) {
    let bit=cr_mlkem_decompress(word&1,1);
    assert bit==1665*(word&1);
    let v=cr_mlkem_decompress(word&15,4);
    let ev=(v<<4)-3329*(word&15);
    assert v>=0 && v<3329 && ev> -8 && ev<=8;
    let u=cr_mlkem_decompress(word&1023,10);
    let rounded=3329*(word&1023)+512;
    assert u>=0 && u<3329;
    assert ((u<<10)|(rounded&1023))==rounded;
    let eu=512-(rounded&1023);
    assert eu> -512 && eu<=512;
    return 0;
}

// A compressed message bit is one precisely in the middle half of Z_q.
reads nothing;
modifies nothing;
fn mlkem_prove_message_bit(word) {
    let x=word&4095;
    if x<3329 {
        let bit=cr_mlkem_compress(x,1);
        assert bit==(x>=833 && x<=2496);
    }
    return 0;
}

// All 24 bits survive a write and read, including noncanonical values.
// The modulus check has to inspect both sides of the shared middle byte.
requires writable_bytes(p,3);
reads bytes(p,3);
modifies bytes(p,3);
ensures load8(p)==(x&255) && load8(p+2)==((y>>4)&255);
fn mlkem_prove_pair(p,x,y) {
    let a=x&4095;let b=y&4095;
    cr_mlkem_store_pair(p,a,b);
    let pair=cr_mlkem_load_pair(p);
    assert (pair&4095)==a && (pair>>12)==b;
    let invalid=cr_mlkem_pair_invalid(pair);
    assert invalid==-(a>=3329 || b>=3329);
    return 0;
}

// SamplePolyCBD consumes exactly four low bits. The other bits may be
// arbitrary, including the next coefficient in the same byte.
reads nothing;
modifies nothing;
fn mlkem_prove_noise(x) {
    let v=cr_mlkem_cbd2(x);
    let a=((x&1)!=0)+((x&2)!=0);
    let b=((x&4)!=0)+((x&8)!=0);
    assert v==a-b+3329*(a<b);
    assert (v>=0 && v<=2) || v==3327 || v==3328;
    return 0;
}

// Check every bit of BitRev7 and its inverse, including the slot range.
requires i>=0 && i<128;
reads nothing;
modifies nothing;
ensures result==i;
fn mlkem_prove_root_index(i) {
    let j=cr_mlkem_reverse(i);
    assert j>=0 && j<128;
    assert forall bit in 0..7: ((j>>bit)&1)==((i>>(6-bit))&1);
    return cr_mlkem_reverse(j);
}

// Each 32-byte comparison extends the prior mismatch accumulator. A
// mismatch anywhere selects the fallback word, including bit 63 alone.
requires readable_bytes(a,32) && readable_bytes(b,32);
reads bytes(a,32),bytes(b,32);
modifies nothing;
fn mlkem_prove_rejection(prior,a,b,good,bad) {
    let diff=cr_diff32(prior,a,b);
    let equal=prior==0 && load64(a)==load64(b) && load64(a+8)==load64(b+8)
        && load64(a+16)==load64(b+16) && load64(a+24)==load64(b+24);
    let mask=cr_mlkem_reject_mask(diff);
    assert mask==-(equal==0);
    let picked=cr_mlkem_pick(good,bad,mask);
    assert !equal || picked==good;
    assert equal || picked==bad;
    return 0;
}

// Check every byte of the selected key for arbitrary data and mismatch
// words at three fixed, disjoint, unaligned model addresses.
requires readable_bytes(4097,32) && readable_bytes(8193,32) && writable_bytes(12289,32);
reads bytes(4097,32),bytes(8193,32),bytes(12289,32);
modifies bytes(12289,32);
ensures result==1;
fn mlkem_prove_select(diff) {
    let good=4097;let fallback=8193;let out=12289;
    let mask=cr_mlkem_reject_mask(diff);
    let ok=cr_mlkem_select(out,good,fallback,diff);
    if diff==0 {
        assert mask==0;
        assert load64(out)==load64(good);
        assert load64(out+8)==load64(good+8);
        assert load64(out+16)==load64(good+16);
        assert load64(out+24)==load64(good+24);
    } else {
        assert mask== -1;
        assert load64(out)==load64(fallback);
        assert load64(out+8)==load64(fallback+8);
        assert load64(out+16)==load64(fallback+16);
        assert load64(out+24)==load64(fallback+24);
    }
    return ok;
}

// On valid spans, the encapsulation and decapsulation APIs require
// pairwise separation, allowing adjacent ranges in either order.
requires n==1184 || n==2400;
requires key>0 && key<=0x7fffffffffffffff-n;
requires ct>0 && ct<=0x7fffffffffffffff-1088;
requires ss>0 && ss<=0x7fffffffffffffff-32;
reads nothing;
modifies nothing;
ensures result==((key+n<=ct || ct+1088<=key) && (key+n<=ss || ss+32<=key)
    && (ct+1088<=ss || ss+32<=ct));
fn mlkem_prove_buffers(key,n,ct,ss) {return cr_mlkem_buffers(key,n,ct,ss);}
