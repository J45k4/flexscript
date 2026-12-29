// Selected functional properties of the executable RS256 implementation.
// These contracts do not establish the full modular exponentiation.
import "../rs256.flex";

requires m>0 && m<=0x7fffffffffffffff-256 && readable_bytes(m,256);
reads bytes(m,256);
modifies nothing;
ensures result==((load8(m)&128)!=0 && (load8(m+255)&1)!=0);
fn frs256_prove_profile(m) {return fido_rs256_valid(m);}

requires m<=0 || m>0x7fffffffffffffff-256;
reads nothing;
modifies nothing;
ensures result==0;
fn frs256_prove_bad_span(m) {return fido_rs256_valid(m);}

// The signed borrow is -1 exactly when the next comparison digit is
// smaller, or the digits agree and a lower digit already borrowed.
requires x>=0 && x<=0xffffffff && y>=0 && y<=0xffffffff;
requires borrow==0 || borrow==-1;
reads nothing;
modifies nothing;
ensures result>=-0x100000000 && result<=0xffffffff;
ensures (result>>32)==-(x<y || (x==y && borrow==-1));
ensures (result&0xffffffff)+((result>>32)<<32)==x-(y-borrow);
fn frs256_prove_diff(x,y,borrow) {return frs256_diff(x,y,borrow);}

// With an extra high bit and a value below twice the modulus, a borrow
// is guaranteed. In this case subtract even when the low digits compare
// less. Check the choice and the resulting most significant digit.
requires x>=0 && x<=0xffffffff && y>=0 && y<=0xffffffff;
requires borrow==0 || borrow==-1;
requires top==0 || (top==1 && x<y-borrow);
reads nothing;
modifies nothing;
ensures result>=0 && result<=0xffffffff;
ensures top!=0 || x>=y-borrow || result==x;
ensures (top==0 && x<y-borrow) || result==(top<<32)+x-(y-borrow);
fn frs256_prove_reduction(x,y,borrow,top) {
    let w=frs256_diff(x,y,borrow);
    if frs256_keep(top,w>>32) {return x;}
    return w&0xffffffff;
}

// product ranges from zero to (2^32-1)^2, including all unsigned
// values whose high bit is set up to and including 0xfffffffe00000001.
// The last equation computes the high half independently without wrap.
requires product>=0 || product<=-8589934591;
requires digit>=0 && digit<=0xffffffff && carry>=0 && carry<=0xffffffff;
requires writable_bytes(d,8);
reads bytes(d,8);
modifies bytes(d,8);
ensures result>=0 && result<=0xffffffff;
ensures load64(d)>=0 && load64(d)<=0xffffffff;
ensures (result<<32)+load64(d)==product+digit+carry;
ensures result==((product>>32)&0xffffffff)+(((product&0xffffffff)+digit+carry)>>32);
fn frs256_prove_acc(d,product,digit,carry) {
    return frs256_acc(d,product,digit,carry);
}

requires digit>=0 && digit<=0xffffffff && (carry==0 || carry==1);
requires writable_bytes(d,8);
reads bytes(d,8);
modifies bytes(d,8);
ensures result==0 || result==1;
ensures load64(d)>=0 && load64(d)<=0xffffffff;
ensures (result<<32)+load64(d)==2*digit+carry;
fn frs256_prove_double(d,digit,carry) {
    return frs256_acc(d,digit,digit,carry);
}

// The two inner-loop carries and the previous high bit yield one final
// digit and at most one extra bit to pass to the next Montgomery round.
requires top==0 || top==1;
requires first>=0 && first<=0xffffffff && last>=0 && last<=0xffffffff;
requires writable_bytes(d,8);
reads bytes(d,8);
modifies bytes(d,8);
ensures result==0 || result==1;
ensures load64(d)>=0 && load64(d)<=0xffffffff;
ensures (result<<32)+load64(d)==top+first+last;
fn frs256_prove_top(d,top,first,last) {
    return frs256_acc(d,top,first,last);
}

// Each of the 64 digit positions is checked symbolically. The wire
// and digit buffers have fixed model addresses and arbitrary contents.
requires i>=0 && i<64;
requires writable_bytes(4096,256) && writable_bytes(8192,512);
reads bytes(4096,256),bytes(8192,512);
modifies bytes(4096+252-4*i,4),bytes(8192+8*i,8);
ensures forall k in 0..4: load8(4096+252-4*i+k)==old(load8(4096+252-4*i+k));
ensures load64(8192+8*i)==
    ((load8(4096+252-4*i)<<24)|(load8(4096+253-4*i)<<16)|
    (load8(4096+254-4*i)<<8)|load8(4096+255-4*i));
fn frs256_prove_wire_digit(i) {
    frs256_unpack_digit(8192,4096,i);
    assert load64(8192+8*i)>=0 && load64(8192+8*i)<=0xffffffff;
    frs256_pack_digit(4096,8192,i);
    return 0;
}

// Each full 64-byte padding chunk yields -1 exactly for all FF bytes.
requires readable_bytes(p,64);
reads bytes(p,64);
modifies nothing;
ensures (result==-1)==(forall i in 0..64: load8(p+i)==255);
fn frs256_prove_pad(p) {return frs256_pad64(p);}

// At two fixed model addresses, check both acceptance and rejection
// for arbitrary remaining bytes and arbitrary results of the three
// padding chunks. Together they cover [4,196) of the encoded message.
requires readable_bytes(4096,256) && readable_bytes(8192,32);
reads bytes(4096,4),bytes(4292,60),bytes(8192,32);
modifies nothing;
ensures result==(load8(4096)==0 && load8(4097)==1 &&
    load8(4098)==255 && load8(4099)==255 && a==-1 && b==-1 && c==-1 &&
    (forall i in 196..204: load8(4096+i)==255) &&
    load8(4300)==0 && load8(4301)==0x30 && load8(4302)==0x31 && load8(4303)==0x30 &&
    load8(4304)==0x0d && load8(4305)==6 && load8(4306)==9 && load8(4307)==0x60 &&
    load8(4308)==0x86 && load8(4309)==0x48 && load8(4310)==1 && load8(4311)==0x65 &&
    load8(4312)==3 && load8(4313)==4 && load8(4314)==2 && load8(4315)==1 &&
    load8(4316)==5 && load8(4317)==0 && load8(4318)==4 && load8(4319)==32 &&
    (forall i in 0..32: load8(4320+i)==load8(8192+i)));
fn frs256_prove_match(a,b,c) {return frs256_match(4096,8192,a,b,c);}
