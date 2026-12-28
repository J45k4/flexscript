// Local contracts for public P-521 verification. The shared digit
// operations also have full-width contracts in proofs/p384.flex.
import "../../crypto/p521.flex";

reads nothing;
modifies nothing;
ensures result==(pub>0 && pub<=0x7fffffffffffffff-132 &&
    digest>0 && digest<=0x7fffffffffffffff-64 && sig>0 && sig<=0x7fffffffffffffff-132);
fn cp521_prove_spans(pub,digest,sig) {return cp521_spans(pub,digest,sig);}

// The digest ends at byte 64. There is no implicit 66-byte read.
requires writable_bytes(buf,200);
reads bytes(buf,200);
modifies bytes(buf+64,136);
ensures forall i in 0..16: load64(buf+64+8*i)==
    ((old(load8(buf+60-4*i))<<24)|(old(load8(buf+61-4*i))<<16)|
    (old(load8(buf+62-4*i))<<8)|old(load8(buf+63-4*i)));
ensures load64(buf+192)==0;
fn cp521_prove_digest(buf) {
    cp521_digest(buf+64,buf);
    return 0;
}

// Keep all 16 high bits. A noncanonical coordinate or scalar cannot be
// silently rounded down to 521 bits by unpacking.
requires writable_bytes(buf,202);
reads bytes(buf,202);
modifies bytes(buf+66,136);
ensures forall i in 0..16: load64(buf+66+8*i)==
    ((old(load8(buf+62-4*i))<<24)|(old(load8(buf+63-4*i))<<16)|
    (old(load8(buf+64-4*i))<<8)|old(load8(buf+65-4*i)));
ensures load64(buf+194)==((old(load8(buf))<<8)|old(load8(buf+1)));
fn cp521_prove_unpack(buf) {
    cp521_unpack(buf+66,buf);
    return 0;
}

// Both moduli have a nine-bit top digit and a low digit greater than
// two. Their factors cancel the low digit modulo 2^32.
requires writable_bytes(m,136);
reads bytes(m,136);
modifies bytes(m,136);
ensures forall i in 0..16: load64(m+8*i)==0xffffffff;
ensures load64(m+128)==0x1ff;
ensures result==0xffffffff;
fn cp521_prove_field(m) {
    let inv=cp521_modulus(m,0);
    return cp384_factor(load64(m),inv);
}

requires writable_bytes(m,136);
reads bytes(m,136);
modifies bytes(m,136);
ensures load64(m)==0x91386409 && load64(m+8)==0xbb6fb71e;
ensures load64(m+16)==0x899c47ae && load64(m+24)==0x3bb5c9b8;
ensures load64(m+32)==0xf709a5d0 && load64(m+40)==0x7fcc0148;
ensures load64(m+48)==0xbf2f966b && load64(m+56)==0x51868783;
ensures load64(m+64)==0xfffffffa;
ensures forall i in 9..16: load64(m+8*i)==0xffffffff;
ensures load64(m+128)==0x1ff;
ensures result==0xffffffff;
fn cp521_prove_order(m) {
    let inv=cp521_modulus(m,1);
    return cp384_factor(load64(m),inv);
}

// Two reduced inputs cannot carry beyond the seventeenth digit.
requires x>=0 && x<=0x1ff && y>=0 && y<=0x1ff;
requires carry==0 || carry==1;
reads nothing;
modifies nothing;
ensures result>=0 && result<=0x3ff && (result>>32)==0;
ensures result==x+y+carry;
fn cp521_prove_sum_high(x,y,carry) {return cp384_add_digit(x,y,carry);}

// The top digit can contain 16 wire bits or a 10-bit intermediate.
// The sign of its difference propagates the final comparison.
requires x>=0 && x<=0xffff;
requires borrow==0 || borrow==-1;
reads nothing;
modifies nothing;
ensures result>=-0x200 && result<=0xffff;
ensures (result>>32)==-(x<0x1ff || (x==0x1ff && borrow==-1));
ensures (result&0xffffffff)+((result>>32)<<32)==x-(0x1ff-borrow);
fn cp521_prove_diff_high(x,borrow) {return cp384_sub_digit(x,0x1ff,borrow);}

// At j=128 the multiplicand is at most 0x1ff. Even with the largest
// digit and incoming carry, each final carry is at most 0x200. Their
// sum fits the single stored digit without dropping any bits.
requires product>=0 && product<=0x1fefffffe01;
requires digit>=0 && digit<=0xffffffff && carry>=0 && carry<=0xffffffff;
requires first>=0 && first<=0x200;
requires writable_bytes(d,8);
reads bytes(d,8);
modifies bytes(d,8);
ensures result>=first && result<=first+0x200 && result<=0x400;
ensures load64(d)>=0 && load64(d)<=0xffffffff;
ensures ((result-first)<<32)+load64(d)==product+digit+carry;
fn cp521_prove_last_carry(d,product,digit,carry,first) {
    return first+cp384_acc(d,product,digit,carry);
}

requires readable_bytes(a,136);
reads bytes(a,136);
modifies nothing;
ensures result==0 || result==1;
ensures (result==0)==(forall i in 0..17: load64(a+8*i)==0);
fn cp521_prove_nonzero(a) {
    let v=cp521_nonzero(a);
    if !v {
        assert forall i in 0..4: load64(a+8*i)==0;
        assert forall i in 4..8: load64(a+8*i)==0;
        assert forall i in 8..12: load64(a+8*i)==0;
        assert forall i in 12..17: load64(a+8*i)==0;
    }
    return v;
}

requires readable_bytes(a,136) && readable_bytes(b,136);
reads bytes(a,136),bytes(b,136);
modifies nothing;
ensures result==(forall i in 0..17: load64(a+8*i)==load64(b+8*i));
fn cp521_prove_equal(a,b) {
    let match=cp521_equal(a,b);
    if match {
        assert forall i in 0..4: load64(a+8*i)==load64(b+8*i);
        assert forall i in 4..8: load64(a+8*i)==load64(b+8*i);
        assert forall i in 8..12: load64(a+8*i)==load64(b+8*i);
        assert forall i in 12..17: load64(a+8*i)==load64(b+8*i);
    }
    return match;
}

// A two-bit window at bit 520 uses the implicit zero at bit 521.
requires readable_bytes(k,136);
requires bit>=0 && bit<=520;
requires width==1 || width==2;
requires (bit&(width-1))==0;
reads bytes(k,136);
modifies nothing;
ensures result>=0 && result<(1<<width);
ensures (bit&31)+width<=32;
fn cp521_prove_window(k,bit,width) {return cp384_window(k,bit,width);}

requires readable_bytes(k,136);
requires load64(k+128)>=0 && load64(k+128)<=0x1ff;
reads bytes(k,136);
modifies nothing;
ensures result==(load64(k+128)>>8) && result<=1;
fn cp521_prove_top_window(k) {return cp384_window(k,520,2);}

requires table>0 && table<=0x7fffffffffffffff-6528;
requires i>=0 && i<4 && j>=0 && j<4;
reads nothing;
modifies nothing;
ensures result>=table && result<=table+6120;
ensures result-table==408*i+1632*j;
fn cp521_prove_slot(table,i,j) {
    let offset=408*(i+4*j);
    assert offset>=0 && offset<=6120;
    return cp521_slot(table,i,j);
}
