// Checked against the executable helpers, with no external contracts.
// The roots below cover individual algorithm steps, not the entire AEAD.
import "../chacha.flex";

// For nonempty input, the counter of the last byte must still fit in
// 32 bits. This form is independent of the runtime capacity calculation.
reads nothing;
modifies nothing;
ensures result==(counter>=0 && counter<=0xffffffff && n>=0 && (n==0 || counter+((n-1)>>6)<=0xffffffff));
fn chacha_proof_counter(counter,n) {
    return cr_chacha_fits(counter,n);
}

reads nothing;
modifies nothing;
ensures result==(n>=0 && n<=274877906880);
fn chacha_proof_aead_limit(n) {
    return cr_chacha_fits(1,n);
}

// Both public AEAD entry points use this validator. Check the accepted
// ranges and the only supported output alias, exact in-place operation.
reads nothing;
modifies nothing;
ensures !result || (n>=0 && n<=274877906880 && an>=0);
ensures !result || (key>0 && key<=0x7fffffffffffffff-32 && nonce>0 && nonce<=0x7fffffffffffffff-12);
ensures !result || (tag>0 && tag<=0x7fffffffffffffff-16);
ensures !result || (n==0 || (text>0 && out>0 && text<=0x7fffffffffffffff-n && out<=0x7fffffffffffffff-n));
ensures !result || (an==0 || (aad>0 && aad<=0x7fffffffffffffff-an));
ensures !result || (text==out || n==0 || text+n<=out || out+n<=text);
ensures !result || (an==0 || n==0 || out+n<=aad || aad+an<=out);
ensures !result || (n==0 || out+n<=nonce || nonce+12<=out);
ensures !result || (n==0 || out+n<=key || key+32<=out);
ensures !result || (n==0 || tag+16<=text || text+n<=tag);
ensures !result || (n==0 || tag+16<=out || out+n<=tag);
ensures !result || (an==0 || tag+16<=aad || aad+an<=tag);
ensures !result || (tag+16<=key || key+32<=tag);
ensures !result || (tag+16<=nonce || nonce+12<=tag);
fn chacha_proof_args(key,nonce,aad,an,text,n,out,tag) {
    return cr_chacha_aead_args(key,nonce,aad,an,text,n,out,tag);
}

// Every column and diagonal of an arbitrary 64-byte state. Compare all
// four updated words with independent RFC 8439 shift expressions and
// constrain writes to those words, including their serialization.
requires writable_bytes(x,64);
requires lane>=0 && lane<4 && (diagonal==0 || diagonal==1);
reads bytes(x,64);
modifies bytes(x+4*lane,4),bytes(x+16+4*((lane+diagonal)&3),4);
modifies bytes(x+32+4*((lane+2*diagonal)&3),4),bytes(x+48+4*((lane+3*diagonal)&3),4);
fn chacha_proof_quarter(x,lane,diagonal) {
    let pa=x+4*lane;
    let pb=x+16+4*((lane+diagonal)&3);
    let pc=x+32+4*((lane+2*diagonal)&3);
    let pd=x+48+4*((lane+3*diagonal)&3);
    let a=cr_load32le(pa);
    let b=cr_load32le(pb);
    let c=cr_load32le(pc);
    let d=cr_load32le(pd);
    a=(a+b)&0xffffffff;
    d=(((d^a)<<16)&0xffffffff)|((d^a)>>16);
    c=(c+d)&0xffffffff;
    b=(((b^c)<<12)&0xffffffff)|((b^c)>>20);
    a=(a+b)&0xffffffff;
    d=(((d^a)<<8)&0xffffffff)|((d^a)>>24);
    c=(c+d)&0xffffffff;
    b=(((b^c)<<7)&0xffffffff)|((b^c)>>25);
    cr_chacha_quarter(pa,pb,pc,pd);
    assert load8(pa)+(load8(pa+1)<<8)+(load8(pa+2)<<16)+(load8(pa+3)<<24)==a;
    assert load8(pb)+(load8(pb+1)<<8)+(load8(pb+2)<<16)+(load8(pb+3)<<24)==b;
    assert load8(pc)+(load8(pc+1)<<8)+(load8(pc+2)<<16)+(load8(pc+3)<<24)==c;
    assert load8(pd)+(load8(pd+1)<<8)+(load8(pd+2)<<16)+(load8(pd+3)<<24)==d;
    return 0;
}

// Reassemble the limbs. They must represent exactly the RFC clamp of r,
// fit the radix, and preserve the second half of the one-time key.
requires readable_bytes(key,32);
requires writable_bytes(p,112);
requires disjoint_bytes(p,112,key,32);
reads bytes(key,32),bytes(p,112);
modifies bytes(p,40),bytes(p+80,16);
fn chacha_proof_clamp(p,key) {
    cr_poly_init(p,key);
    let r0=load64(p);
    let r1=load64(p+8);
    let r2=load64(p+16);
    let r3=load64(p+24);
    let r4=load64(p+32);
    assert ((r0|r1|r2|r3|r4)>>26)==0;
    assert (r0|(r1<<26)|(r2<<52))==(load64(key)&0x0ffffffc0fffffff);
    assert ((r2>>12)|(r3<<14)|(r4<<40))==(load64(key+8)&0x0ffffffc0ffffffc);
    assert load64(p+80)==load64(key+16);
    assert load64(p+88)==load64(key+24);
    return 0;
}

// Exercise the actual block multiply with h=0 and r=1, so that its
// result exposes the decoding of every arbitrary 16-byte block and its
// implicit high bit. Fix the model address to keep the multiplications
// by zero within the default circuit size. No input bytes are fixed.
requires writable_bytes(4096,112);
requires full==0 || full==1;
reads bytes(4096,112);
modifies bytes(4096,80);
fn chacha_proof_block(full) {
    let p=4096;
    store64(p,1);
    store64(p+8,0);
    store64(p+16,0);
    store64(p+24,0);
    store64(p+32,0);
    store64(p+40,0);
    store64(p+48,0);
    store64(p+56,0);
    store64(p+64,0);
    store64(p+72,0);
    let lo=load64(p+96);
    let hi=load64(p+104);
    cr_poly_block(p,p+96,full<<24);
    assert load64(p+40)==(lo&0x3ffffff);
    assert load64(p+48)==((lo>>26)&0x3ffffff);
    assert load64(p+56)==(((lo>>52)&4095)|((hi&16383)<<12));
    assert load64(p+64)==((hi>>14)&0x3ffffff);
    assert load64(p+72)==(((hi>>40)&0xffffff)|(full<<24));
    return 0;
}

// Every product column below 2^58 restores the invariant used by the
// next block and by final reduction. h1 alone has a deferred carry.
requires writable_bytes(p,112);
requires d0>=0 && d0<(1<<58) && d1>=0 && d1<(1<<58);
requires d2>=0 && d2<(1<<58) && d3>=0 && d3<(1<<58);
requires d4>=0 && d4<(1<<58);
reads bytes(p+40,40);
modifies bytes(p+40,40);
fn chacha_proof_carry(p,d0,d1,d2,d3,d4) {
    cr_poly_carry(p,d0,d1,d2,d3,d4);
    assert ((load64(p+40)|load64(p+56)|load64(p+64)|load64(p+72))>>26)==0;
    assert load64(p+48)>=0 && load64(p+48)<0x4000200;
    return 0;
}

// With these limb bounds h >= 2^130-5 iff all three high limbs are
// maximal and the low two combined reach 2^52-5. Include the excess h1.
requires h0>=0 && h0<0x4000000 && h1>=0 && h1<0x4000200;
requires h2>=0 && h2<0x4000000 && h3>=0 && h3<0x4000000;
requires h4>=0 && h4<0x4000000;
reads nothing;
modifies nothing;
ensures result==(h4==0x3ffffff && h3==0x3ffffff && h2==0x3ffffff && h0+(h1<<26)>=0xffffffffffffb);
fn chacha_proof_reduce(h0,h1,h2,h3,h4) {
    return cr_poly_reduce_bit(h0,h1,h2,h3,h4);
}

// Bias signed order to express unsigned overflow independently of the
// bitwise calculation. The sum wraps below a iff addition carries out.
reads nothing;
modifies nothing;
ensures result==(((a+b)^0x8000000000000000)<(a^0x8000000000000000));
fn chacha_proof_add_carry(a,b) {
    return cr_poly_add_carry(a,b);
}

// Check final word assembly, pad addition and tag storage in the scratch
// layout used by open. Reduction and unsigned carry are checked above.
requires writable_bytes(p,112);
requires load64(p+40)>=0 && load64(p+40)<0x4000000;
requires load64(p+48)>=0 && load64(p+48)<0x4000200;
requires load64(p+56)>=0 && load64(p+56)<0x4000000;
requires load64(p+64)>=0 && load64(p+64)<0x4000000;
requires load64(p+72)>=0 && load64(p+72)<0x4000000;
reads bytes(p+40,72);
modifies bytes(p+96,16);
fn chacha_proof_tag(p) {
    let h0=load64(p+40);
    let h1=load64(p+48);
    let h2=load64(p+56);
    let h3=load64(p+64);
    let h4=load64(p+72);
    let reduce=cr_poly_reduce_bit(h0,h1,h2,h3,h4);
    let lo=h0+(h1<<26)+5*reduce;
    let mid=h2+(h3<<26)+(lo>>52);
    let a=(lo&0xfffffffffffff)+(mid<<52);
    let b=(mid>>12)+(h4<<40);
    let sum=a+load64(p+80);
    let high=b+load64(p+88)+cr_poly_add_carry(a,load64(p+80));
    cr_poly_finish(p,p+96);
    assert load64(p+96)==sum;
    assert load64(p+104)==high;
    return 0;
}
