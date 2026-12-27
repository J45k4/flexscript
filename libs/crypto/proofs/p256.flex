// Proofs of executable P-256 primitives. These check arithmetic steps,
// memory access and mask semantics, not the complete group or signature.
import "../p256.flex";

// Each base-2^32 addition and subtraction preserves the digit/carry
// representation. Subtraction propagates a signed borrow of -1 or 0.
requires x>=0 && x<=0xffffffff && y>=0 && y<=0xffffffff;
requires carry==0 || carry==1;
requires mask==0 || mask==-1;
reads nothing;
modifies nothing;
ensures result>=0 && result<=0x1ffffffff;
ensures (result>>32)==0 || (result>>32)==1;
ensures mask==0 || result==x+y+carry;
ensures mask==-1 || result==x+carry;
ensures (result&0xffffffff)+((result>>32)<<32)==result;
fn cp256_prove_add_digit(x,y,mask,carry) {
    return cp256_add_digit(x,y,mask,carry);
}

requires x>=0 && x<=0xffffffff && y>=0 && y<=0xffffffff;
requires borrow==0 || borrow==-1;
reads nothing;
modifies nothing;
ensures result>=-0x100000000 && result<=0xffffffff;
ensures (result>>32)==0 || (result>>32)==-1;
ensures ((result>>32)==-1)==(x<y-borrow);
ensures (result&0xffffffff)+((result>>32)<<32)==x-(y-borrow);
fn cp256_prove_sub_digit(x,y,borrow) {
    return cp256_sub_digit(x,y,borrow);
}

// On the last digit of a one-subtraction reduction, a carry beyond
// 256 bits implies a borrow in a-m (the full input is below 2m).
// The selected high digit must then include that extra carry.
requires x>=0 && x<=0xffffffff && y>=0 && y<=0xffffffff;
requires borrow==0 || borrow==-1;
requires top==0 || (top==1 && x<y-borrow);
reads nothing;
modifies nothing;
ensures result>=0 && result<=0xffffffff;
ensures top!=0 || x>=y-borrow || result==x;
ensures (top==0 && x<y-borrow) || result==(top<<32)+x-(y-borrow);
fn cp256_prove_reduction(x,y,borrow,top) {
    let w=cp256_sub_digit(x,y,borrow);
    let mask=cp256_keep_mask(top,w>>32);
    assert mask==0 || mask==-1;
    return cp256_pick(w&0xffffffff,x,mask);
}

// The full unsigned product word survives extraction of its two digits,
// including words with the high bit set. Check the actual limb stores.
requires writable_bytes(d,16);
reads bytes(d,16);
modifies bytes(d,16);
ensures load64(d)>=0 && load64(d)<=0xffffffff;
ensures load64(d+8)>=0 && load64(d+8)<=0xffffffff;
ensures load64(d+8)==result;
ensures (load64(d)|(result<<32))==w;
fn cp256_prove_split(d,w) {
    cp256_pair(d,w);
    return cp256_high(w);
}

// Both installed moduli exceed 2^255 (one subtraction suffices for
// any 256-bit digest), have a low digit allowing m-2 without borrow,
// and have the correct negative inverse modulo 2^32.
requires writable_bytes(m,64);
reads bytes(m,64);
modifies bytes(m,64);
ensures load64(m+56)==0xffffffff;
ensures load64(m)>=2 && (load64(m)&1)==1;
ensures result==0xffffffff;
fn cp256_prove_moduli(m,order) {
    let inv=cp256_modulus(m,order);
    return cp256_factor(load64(m),inv);
}

// For the field modulus, check cancellation for every possible low word.
reads nothing;
modifies nothing;
ensures result>=0 && result<=0xffffffff;
ensures ((low+result*0xffffffff)&0xffffffff)==0;
fn cp256_prove_field_cancel(low) {
    return cp256_factor(low,1);
}
reads nothing;
modifies nothing;
ensures result>=0 && result<=0xffffffff;
ensures result==((low*0xee00bc4f)&0xffffffff);
fn cp256_prove_order_factor(low) {return cp256_factor(low,0xee00bc4f);}

// The external wire format round-trips every 256-bit pattern, including
// noncanonical values, using adjacent wire and limb buffers.
requires writable_bytes(buf,96);
reads bytes(buf,96);
modifies bytes(buf,96);
ensures load64(buf)==old(load64(buf)) && load64(buf+8)==old(load64(buf+8));
ensures load64(buf+16)==old(load64(buf+16)) && load64(buf+24)==old(load64(buf+24));
fn cp256_prove_encoding(buf) {
    let d=buf+32;
    cp256_unpack(d,buf);
    assert ((load64(d)|load64(d+8)|load64(d+16)|load64(d+24))>>32)==0;
    assert ((load64(d+32)|load64(d+40)|load64(d+48)|load64(d+56))>>32)==0;
    let low=cr_load32be(buf+28);let high=cr_load32be(buf);
    assert load64(d)==low && load64(d+56)==high;
    cp256_pack(buf,d);
    return 0;
}

// The scalar zero check covers every limb and has no writes.
requires readable_bytes(a,64);
reads bytes(a,64);
modifies nothing;
ensures result==0 || result==1;
ensures (result==0)==(load64(a)==0 && load64(a+8)==0 && load64(a+16)==0 && load64(a+24)==0 &&
    load64(a+32)==0 && load64(a+40)==0 && load64(a+48)==0 && load64(a+56)==0);
fn cp256_prove_nonzero(a) {return cp256_nonzero(a);}

// Both scalar multiplication schedules and the inversion exponent stay
// within an eight-digit integer. The window value fits its table width.
requires readable_bytes(k,64);
requires bit>=0 && bit<256;
requires width==1 || width==2 || width==4;
requires (bit&(width-1))==0;
reads bytes(k,64);
modifies nothing;
ensures result>=0 && result<(1<<width);
ensures (bit&31)+width<=32;
fn cp256_prove_window(k,bit,width) {
    return cp256_window(k,bit,width);
}

// A masked table read selects the matching word and preserves every
// previously selected word on a mismatch.
reads nothing;
modifies nothing;
ensures index==digit || result==previous;
ensures index!=digit || result==word;
fn cp256_prove_gather_word(previous,word,index,digit) {
    return cp256_pick(previous,word,-(index==digit));
}

// A later RFC 6979 candidate cannot replace the first valid signature.
requires have==0 || have==1;
requires valid==0 || valid==1;
reads nothing;
modifies nothing;
ensures !have && valid || result==best;
ensures have || !valid || result==candidate;
fn cp256_prove_first_signature(have,valid,best,candidate) {
    return cp256_pick(best,candidate,cp256_take_mask(have,valid));
}
