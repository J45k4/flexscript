// Contracts for executable steps in public P-384 verification. These are
// local memory and arithmetic claims, not a proof of the complete ECDSA sum.
import "../../crypto/p384.flex";

// Each end pointer must be representable. Inputs are read-only and the
// three spans need not be disjoint.
reads nothing;
modifies nothing;
ensures result==(pub>0 && pub<=0x7fffffffffffffff-96 &&
    digest>0 && digest<=0x7fffffffffffffff-48 && sig>0 && sig<=0x7fffffffffffffff-96);
fn cp384_prove_spans(pub,digest,sig) {return cp384_spans(pub,digest,sig);}

// Every digit of any 48-byte input is decoded in big-endian wire order
// and zero extended. The adjacent source bytes are outside the write frame.
requires writable_bytes(buf,144);
reads bytes(buf,144);
modifies bytes(buf+48,96);
ensures forall i in 0..12: load64(buf+48+8*i)==
    ((old(load8(buf+44-4*i))<<24)|(old(load8(buf+45-4*i))<<16)|
    (old(load8(buf+46-4*i))<<8)|old(load8(buf+47-4*i)));
fn cp384_prove_unpack(buf) {
    cp384_unpack(buf+48,buf);
    return 0;
}

// Each input limb and the propagated signed borrow or carry fit the
// production digit operation, including the boundary x=0,y=2^32-1.
requires x>=0 && x<=0xffffffff && y>=0 && y<=0xffffffff;
requires carry==0 || carry==1;
reads nothing;
modifies nothing;
ensures result>=0 && result<=0x1ffffffff;
ensures (result>>32)==0 || (result>>32)==1;
ensures (result&0xffffffff)+((result>>32)<<32)==x+y+carry;
fn cp384_prove_add_digit(x,y,carry) {return cp384_add_digit(x,y,carry);}

requires x>=0 && x<=0xffffffff && y>=0 && y<=0xffffffff;
requires borrow==0 || borrow==-1;
reads nothing;
modifies nothing;
ensures result>=-0x100000000 && result<=0xffffffff;
ensures (result>>32)==-(x<y || (x==y && borrow==-1));
ensures (result&0xffffffff)+((result>>32)<<32)==x-(y-borrow);
fn cp384_prove_sub_digit(x,y,borrow) {return cp384_sub_digit(x,y,borrow);}

// Last digit of a one-subtraction reduction. The bound top*R+a<2m
// implies a borrow whenever top is one.
requires x>=0 && x<=0xffffffff && y>=0 && y<=0xffffffff;
requires borrow==0 || borrow==-1;
requires top==0 || (top==1 && x<y-borrow);
reads nothing;
modifies nothing;
ensures result>=0 && result<=0xffffffff;
ensures top!=0 || x>=y-borrow || result==x;
ensures (top==0 && x<y-borrow) || result==(top<<32)+x-(y-borrow);
fn cp384_prove_reduction(x,y,borrow,top) {
    let w=cp384_sub_digit(x,y,borrow);
    if cp384_keep(top,w>>32) {return x;}
    return w&0xffffffff;
}

// The signed spelling of the full unsigned interval [0,(2^32-1)^2].
// The second expression for the high half does not wrap.
requires product>=0 || product<=-8589934591;
requires digit>=0 && digit<=0xffffffff && carry>=0 && carry<=0xffffffff;
requires writable_bytes(d,8);
reads bytes(d,8);
modifies bytes(d,8);
ensures result>=0 && result<=0xffffffff;
ensures load64(d)>=0 && load64(d)<=0xffffffff;
ensures (result<<32)+load64(d)==product+digit+carry;
ensures result==((product>>32)&0xffffffff)+(((product&0xffffffff)+digit+carry)>>32);
fn cp384_prove_acc(d,product,digit,carry) {
    return cp384_acc(d,product,digit,carry);
}

// Combining both multiplication carries with the previous extra bit
// leaves at most one extra bit for the next round.
requires top==0 || top==1;
requires first>=0 && first<=0xffffffff && last>=0 && last<=0xffffffff;
requires writable_bytes(d,8);
reads bytes(d,8);
modifies bytes(d,8);
ensures result==0 || result==1;
ensures load64(d)>=0 && load64(d)<=0xffffffff;
ensures (result<<32)+load64(d)==top+first+last;
fn cp384_prove_top(d,top,first,last) {return cp384_acc(d,top,first,last);}

// Exact P-384 moduli, sufficient top and low digits for single-subtraction
// digest reduction and m-2, and the negative inverse modulo 2^32.
requires writable_bytes(m,96);
reads bytes(m,96);
modifies bytes(m,96);
ensures load64(m)==0xffffffff && load64(m+8)==0 && load64(m+16)==0;
ensures load64(m+24)==0xffffffff && load64(m+32)==0xfffffffe && load64(m+40)==0xffffffff;
ensures forall i in 6..12: load64(m+8*i)==0xffffffff;
ensures result==0xffffffff;
fn cp384_prove_field(m) {
    let inv=cp384_modulus(m,0);
    return cp384_factor(load64(m),inv);
}

requires writable_bytes(m,96);
reads bytes(m,96);
modifies bytes(m,96);
ensures load64(m)==0xccc52973 && load64(m+8)==0xecec196a && load64(m+16)==0x48b0a77a;
ensures load64(m+24)==0x581a0db2 && load64(m+32)==0xf4372ddf && load64(m+40)==0xc7634d81;
ensures forall i in 6..12: load64(m+8*i)==0xffffffff;
ensures result==0xffffffff;
fn cp384_prove_order(m) {
    let inv=cp384_modulus(m,1);
    return cp384_factor(load64(m),inv);
}

reads nothing;
modifies nothing;
ensures result>=0 && result<=0xffffffff;
ensures ((low+result*0xffffffff)&0xffffffff)==0;
fn cp384_prove_field_cancel(low) {return cp384_factor(low,1);}

reads nothing;
modifies nothing;
ensures result>=0 && result<=0xffffffff;
ensures result==((low*0xe88fdc45)&0xffffffff);
fn cp384_prove_order_factor(low) {return cp384_factor(low,0xe88fdc45);}

// The zero test covers every digit of each scalar and projective Z.
requires readable_bytes(a,96);
reads bytes(a,96);
modifies nothing;
ensures result==0 || result==1;
ensures (result==0)==(forall i in 0..12: load64(a+8*i)==0);
fn cp384_prove_nonzero(a) {
    let v=cp384_nonzero(a);
    if !v {
        assert forall i in 0..4: load64(a+8*i)==0;
        assert forall i in 4..8: load64(a+8*i)==0;
        assert forall i in 8..12: load64(a+8*i)==0;
    }
    return v;
}

// Both the curve equation and the final reduced x-coordinate use this
// comparison. Check arbitrary digit buffers, including aliasing.
requires readable_bytes(a,96) && readable_bytes(b,96);
reads bytes(a,96),bytes(b,96);
modifies nothing;
ensures result==(forall i in 0..12: load64(a+8*i)==load64(b+8*i));
fn cp384_prove_equal(a,b) {
    let match=cp384_equal(a,b);
    if match {
        assert forall i in 0..4: load64(a+8*i)==load64(b+8*i);
        assert forall i in 4..8: load64(a+8*i)==load64(b+8*i);
        assert forall i in 8..12: load64(a+8*i)==load64(b+8*i);
    }
    return match;
}

// Every aligned exponent bit or two-bit scalar window fits one digit.
requires readable_bytes(k,96);
requires bit>=0 && bit<384;
requires width==1 || width==2;
requires (bit&(width-1))==0;
reads bytes(k,96);
modifies nothing;
ensures result>=0 && result<(1<<width);
ensures (bit&31)+width<=32;
fn cp384_prove_window(k,bit,width) {return cp384_window(k,bit,width);}

// All 16 choices address one complete projective point inside the table.
requires table>0 && table<=0x7fffffffffffffff-4608;
requires i>=0 && i<4 && j>=0 && j<4;
reads nothing;
modifies nothing;
ensures result>=table && result+288<=table+4608;
ensures result-table==288*i+1152*j;
fn cp384_prove_slot(table,i,j) {return cp384_slot(table,i,j);}
