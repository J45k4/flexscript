import "../sha2.flex";

// FIPS 180-4 sections 4.1.2 and 4.1.3. The specifications assemble
// rotations from two disjoint fields without calling runtime shift helpers.
requires n>=1 && n<=31;
spec fn sha2_spec_r32(x,n) {
    return ((x&0xffffffff)>>n)^((x<<(32-n))&0xffffffff);
}

requires n>=1 && n<=63;
spec fn sha2_spec_r64(x,n) {
    return ((x>>n)&(0x7fffffffffffffff>>(n-1)))^(x<<(64-n));
}

// Each output bit selects y when x is set and z when x is clear.
ensures (result&x)==(y&x);
ensures (result&(~x))==(z&(~x));
fn sha2_prove_ch(x,y,z) {return cr_sha2_ch(x,y,z);}

// At every position where any two inputs agree the majority must match.
ensures ((result^x)&(~(x^y)))==0;
ensures ((result^x)&(~(x^z)))==0;
ensures ((result^y)&(~(y^z)))==0;
fn sha2_prove_maj(x,y,z) {return cr_sha2_maj(x,y,z);}

ensures result==(sha2_spec_r32(x,2)^sha2_spec_r32(x,13)^sha2_spec_r32(x,22));
fn sha2_prove_256_sigma0(x) {return cr_sha256_sigma0(x);}

ensures result==(sha2_spec_r32(x,6)^sha2_spec_r32(x,11)^sha2_spec_r32(x,25));
fn sha2_prove_256_sigma1(x) {return cr_sha256_sigma1(x);}

ensures result==(sha2_spec_r64(x,28)^sha2_spec_r64(x,34)^sha2_spec_r64(x,39));
fn sha2_prove_512_sigma0(x) {return cr_sha512_sigma0(x);}

ensures result==(sha2_spec_r64(x,14)^sha2_spec_r64(x,18)^sha2_spec_r64(x,41));
fn sha2_prove_512_sigma1(x) {return cr_sha512_sigma1(x);}

// The two round terms computed from arbitrary working words, schedule
// word and 64-bit K entry. Check the SHA-256 terms modulo 2^32.
ensures (result&0xffffffff)==((h+(sha2_spec_r32(e,6)^sha2_spec_r32(e,11)^sha2_spec_r32(e,25))
    +((e&f)^((~e)&g))+((k>>32)&0xffffffff)+word)&0xffffffff);
fn sha2_prove_256_t1(h,e,f,g,k,word) {return cr_sha2_t1(64,h,e,f,g,k,word);}

ensures (result&0xffffffff)==(((sha2_spec_r32(a,2)^sha2_spec_r32(a,13)^sha2_spec_r32(a,22))
    +((a&b)^(a&c)^(b&c)))&0xffffffff);
fn sha2_prove_256_t2(a,b,c) {return cr_sha2_t2(64,a,b,c);}

ensures result==h+(sha2_spec_r64(e,14)^sha2_spec_r64(e,18)^sha2_spec_r64(e,41))
    +((e&f)^((~e)&g))+k+word;
fn sha2_prove_512_t1(h,e,f,g,k,word) {return cr_sha2_t1(128,h,e,f,g,k,word);}

ensures result==(sha2_spec_r64(a,28)^sha2_spec_r64(a,34)^sha2_spec_r64(a,39))
    +((a&b)^(a&c)^(b&c));
fn sha2_prove_512_t2(a,b,c) {return cr_sha2_t2(128,a,b,c);}

// Full schedule recurrence on arbitrary words, including both small sigmas.
requires x>=0 && x<=0xffffffff && y>=0 && y<=0xffffffff;
ensures result>=0 && result<=0xffffffff;
ensures result==((u+(sha2_spec_r32(x,7)^sha2_spec_r32(x,18)^(x>>3))
    +v+(sha2_spec_r32(y,17)^sha2_spec_r32(y,19)^(y>>10)))&0xffffffff);
fn sha2_prove_256_schedule(u,x,v,y) {return cr_sha256_schedule(u,x,v,y);}

ensures result==u+(sha2_spec_r64(x,1)^sha2_spec_r64(x,8)^((x>>7)&0x01ffffffffffffff))
    +v+(sha2_spec_r64(y,19)^sha2_spec_r64(y,61)^((y>>6)&0x03ffffffffffffff));
fn sha2_prove_512_schedule(u,x,v,y) {return cr_sha512_schedule(u,x,v,y);}

// At round t, the slot for t-16 is recycled. Every other still-live
// predecessor uses a distinct slot inside the 128-byte schedule.
requires t>=16 && t<80;
ensures result>=0 && result+8<=128 && (result&7)==0;
ensures result==(t%16)*8;
fn sha2_prove_slot(t) {
    let dest=cr_sha2_slot(t);
    let prev=cr_sha2_slot(t-16);
    assert dest==prev;
    let i=1;
    invariant i>=1 && i<=16;
    decreases 16-i;
    while i<16 {
        let live=cr_sha2_slot(t-i);
        assert live>=0 && live+8<=128;
        assert live+8<=dest || dest+8<=live;
        i=i+1;
    }
    return dest;
}

// Check every initial ring write against the message byte order. No byte
// outside the one selected slot may change. The input is observed at entry.
requires t>=0 && t<16;
requires readable_bytes(p,64) && writable_bytes(w,128);
reads bytes(p,64),bytes(w,128);
modifies bytes(w+8*t,8);
ensures load64(w+8*t)==result;
ensures result>=0 && result<=0xffffffff;
ensures forall i in 0..4: ((result>>(24-8*i))&255)==old(load8(p+4*t+i));
fn sha2_prove_256_input(w,p,t) {return cr_sha2_word(w,p,t,64);}

requires t>=0 && t<16;
requires readable_bytes(p,128) && writable_bytes(w,128);
reads bytes(p,128),bytes(w,128);
modifies bytes(w+8*t,8);
ensures load64(w+8*t)==result;
ensures forall i in 0..8: ((result>>(56-8*i))&255)==old(load8(p+8*t+i));
fn sha2_prove_512_input(w,p,t) {return cr_sha2_word(w,p,t,128);}

// For all later rounds, the ring contains all the state needed to expand
// the schedule. The old W[t-16] slot is the only one written.
requires t>=16 && t<64;
requires writable_bytes(w,128);
reads bytes(w,128);
modifies bytes(w+8*(t&15),8);
ensures load64(w+8*(t&15))==result;
ensures result>=0 && result<=0xffffffff;
fn sha2_prove_256_expand(w,t) {
    let u=load64(w+8*((t-16)&15));
    let x=load64(w+8*((t-15)&15));
    let v=load64(w+8*((t-7)&15));
    let y=load64(w+8*((t-2)&15));
    let step=cr_sha2_word(w,0,t,64);
    let expected=cr_sha256_schedule(u,x,v,y);
    assert step==expected;
    return step;
}

requires t>=16 && t<80;
requires writable_bytes(w,128);
reads bytes(w,128);
modifies bytes(w+8*(t&15),8);
ensures load64(w+8*(t&15))==result;
fn sha2_prove_512_expand(w,t) {
    let u=load64(w+8*((t-16)&15));
    let x=load64(w+8*((t-15)&15));
    let v=load64(w+8*((t-7)&15));
    let y=load64(w+8*((t-2)&15));
    let step=cr_sha2_word(w,0,t,128);
    let expected=cr_sha512_schedule(u,x,v,y);
    assert step==expected;
    return step;
}

// The sign-bit bias maps unsigned order to signed order. Every permitted
// update carries exactly when its unsigned low word decreases.
requires n>=0;
ensures result==(((lo+n)^0x8000000000000000)<(lo^0x8000000000000000));
fn sha2_prove_carry(lo,n) {return cr_sha2_carry(lo,n);}

ensures result==(hi==0 && lo>=0 && n>=0 && lo+n>=0 && lo+n<=0x1fffffffffffffff);
fn sha2_prove_256_limit(hi,lo,n) {return cr_sha2_fits(64,hi,lo,n);}

ensures result==(n>=0 && hi>=0 && (hi<0x1fffffffffffffff
    || (hi==0x1fffffffffffffff && ((lo+n)^0x8000000000000000)>=(lo^0x8000000000000000))));
fn sha2_prove_512_limit(hi,lo,n) {return cr_sha2_fits(128,hi,lo,n);}

// A partial-block copy consumes all remaining input or fills exactly one
// block. The test for an extra padding block includes the marker byte.
requires block==64 || block==128;
requires used>=0 && used<block && n>=0;
ensures result>=0;
ensures result<=n;
ensures result<=block-used;
ensures result==n || result==block-used;
ensures (result>0)==(n>0);
fn sha2_prove_take(block,used,n) {return cr_sha2_take(block,used,n);}

requires block==64 || block==128;
requires used>=0 && used<block;
ensures result==((block==64 && used+1+8>64) || (block==128 && used+1+16>128));
ensures used+1<=block && block-used-1>=0;
fn sha2_prove_padding(block,used) {return cr_sha2_extra_block(block,used);}

// Exact writable frame and big-endian bit lengths for the final block.
requires lo>=0 && lo<=0x1fffffffffffffff;
requires writable_bytes(p,8);
reads bytes(p,8);
modifies bytes(p,8);
ensures result==lo*8;
ensures forall i in 0..8: load8(p+i)==(((lo<<3)>>(56-8*i))&255);
fn sha2_prove_256_length(p,lo) {
    cr_sha2_length(p+8,64,0,lo);
    return cr_load64be(p);
}

requires hi>=0 && hi<=0x1fffffffffffffff;
requires writable_bytes(p,16);
reads bytes(p,16);
modifies bytes(p,16);
ensures result==((hi<<3)|((lo>>61)&7));
ensures forall i in 0..8: load8(p+i)==((result>>(56-8*i))&255);
ensures forall j in 0..8: load8(p+8+j)==(((lo<<3)>>(56-8*j))&255);
fn sha2_prove_512_length(p,hi,lo) {
    cr_sha2_length(p+16,128,hi,lo);
    let low=cr_load64be(p+8);
    assert low==lo*8;
    return cr_load64be(p);
}
