import "../common.flex";

// Model a single arbitrary syscall result. The kernel supplies the bytes
// and their entropy. No assumption on the reported byte count is needed.
requires left>0;
ensures result>= -1 && result<=left;
ensures (result==0)==(got== -4);
ensures (result>0)==(got>0 && got<=262144 && got<=left);
ensures result<=0 || result==got;
fn cr_prove_random_progress(left,got) {
    let want=cr_random_request(left);
    assert want>0 && want<=262144 && want<=left;
    return cr_random_advance(want,got);
}

// Each new pair preserves equality of the whole prefix iff both the prior
// prefix and the new pair match. This covers all word values.
ensures (result==0)==(previous==0 && a==b);
fn cr_prove_diff(previous,a,b) {return cr_diff(previous,a,b);}

requires x>=0 && x<16;
ensures result==x;
fn cr_prove_hex(x) {return cr_hex_value(cr_hex_digit(x));}

ensures result>=-1 && result<16;
ensures (result>=0)==((c>=48 && c<=57)||(c>=65 && c<=70)||(c>=97 && c<=102));
fn cr_prove_hex_domain(c) {return cr_hex_value(c);}

ensures forall n in 0..32: cr_rotr32(cr_rotl32(x,n),n)==(x&0xffffffff);
ensures forall n in 0..64: cr_rotr64(cr_rotl64(x,n),n)==x;
fn cr_prove_rotations(x) {return 1;}

requires writable_bytes(p,8);
reads bytes(p,8);
modifies bytes(p,8);
ensures result==v;
ensures load8(p)==((v>>56)&255) && load8(p+7)==(v&255);
fn cr_prove_endian(p,v) {
    cr_store64be(p,v);
    return cr_load64be(p);
}

ensures !result || (n>=0 && p>=0 && p+n>=p && (p>0 || n==0));
ensures result || (n<0 || p<0 || p+n<p || (p==0 && n!=0));
fn cr_prove_span(p,n) {return cr_span(p,n);}

requires an>=0 && bn>=0 && a>=0 && b>=0;
requires a+an>=a && b+bn>=b;
ensures !result==(an==0 || bn==0 || a+an<=b || b+bn<=a);
fn cr_prove_overlap(a,an,b,bn) {return cr_overlap(a,an,b,bn);}

// Check both words and every source byte at arbitrary disjoint addresses.
requires writable_bytes(dst,16) && readable_bytes(src,16);
requires disjoint_bytes(dst,16,src,16);
reads bytes(dst,16),bytes(src,16);
modifies bytes(dst,16);
ensures result==dst;
ensures forall k in 0..16: load8(dst+k)==old(load8(src+k));
fn cr_prove_copy16(dst,src) {return cr_copy16(dst,src);}

// A full authentication tag is one chunk. Inputs can be unaligned and
// may alias one another. The result is zero exactly on prefix equality.
requires readable_bytes(a,16) && readable_bytes(b,16);
reads bytes(a,16),bytes(b,16);
modifies nothing;
ensures (result==0)==(prior==0 && load64(a)==load64(b) && load64(a+8)==load64(b+8));
fn cr_prove_tag(prior,a,b) {return cr_diff16(prior,a,b);}

// Prove the public entry points themselves for the standard tag, key and
// digest sizes. Compare each byte and allow overlapping or unaligned inputs.
// Native spans have representable, nonnegative end pointers.
requires a>0 && b>0 && a<=0x7fffffffffffffff-16 && b<=0x7fffffffffffffff-16;
requires readable_bytes(a,16) && readable_bytes(b,16);
reads bytes(a,16),bytes(b,16);
modifies nothing;
ensures result==(forall i in 0..16: load8(a+i)==load8(b+i));
fn cr_prove_equal16(a,b) {return crypto_equal(a,b,16);}

requires p>0 && p<=0x7fffffffffffffff-16;
requires writable_bytes(p,16);
reads bytes(p,16);
modifies bytes(p,16);
ensures result==1;
ensures forall k in 0..16: load8(p+k)==0;
fn cr_prove_wipe16(p) {return crypto_wipe(p,16);}

requires a>0 && b>0 && a<=0x7fffffffffffffff-32 && b<=0x7fffffffffffffff-32;
requires readable_bytes(a,32) && readable_bytes(b,32);
reads bytes(a,32),bytes(b,32);
modifies nothing;
ensures result==(forall i in 0..32: load8(a+i)==load8(b+i));
fn cr_prove_equal32(a,b) {return crypto_equal(a,b,32);}

requires p>0 && p<=0x7fffffffffffffff-32;
requires writable_bytes(p,32);
reads bytes(p,32);
modifies bytes(p,32);
ensures result==1;
ensures forall k in 0..32: load8(p+k)==0;
fn cr_prove_wipe32(p) {return crypto_wipe(p,32);}

requires a>0 && b>0 && a<=0x7fffffffffffffff-64 && b<=0x7fffffffffffffff-64;
requires readable_bytes(a,64) && readable_bytes(b,64);
reads bytes(a,64),bytes(b,64);
modifies nothing;
ensures result==(forall i in 0..64: load8(a+i)==load8(b+i));
fn cr_prove_equal64(a,b) {return crypto_equal(a,b,64);}

requires p>0 && p<=0x7fffffffffffffff-64;
requires writable_bytes(p,64);
reads bytes(p,64);
modifies bytes(p,64);
ensures result==1;
ensures forall k in 0..64: load8(p+k)==0;
fn cr_prove_wipe64(p) {return crypto_wipe(p,64);}

requires writable_bytes(p,4);
reads bytes(p,4);
modifies bytes(p,4);
ensures result==(v&0xffffffff);
ensures load8(p)==(v&255) && load8(p+3)==((v>>24)&255);
fn cr_prove_le(p,v) {
    cr_store32le(p,v);
    return cr_load32le(p);
}
