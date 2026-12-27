import "../base64.flex";

ensures forall x in 0..64: cr_b64_value(cr_b64_digit(x))==x;
fn cr_prove_b64_digit() {return 1;}

ensures result>=-1 && result<64;
ensures (result>=0)==((c>=48 && c<=57)||(c>=65 && c<=90)||(c>=97 && c<=122)||c==43||c==47);
fn cr_prove_b64_domain(c) {return cr_b64_value(c);}

requires value>=0 && value<64;
ensures result==(pad==0 || (pad==1 && ((value>>2)<<2)==value) || (pad==2 && ((value>>4)<<4)==value));
fn cr_prove_b64_canonical(value,pad) {return cr_b64_tail(value,pad);}

// For each possible one-, two- or three-byte group, the actual encoder
// produces exactly the required padding and the decoder recovers the bits.
requires writable_bytes(p,4);
requires v>=0 && v<0x1000000 && pad>=0 && pad<=2;
requires pad==0 || (v&255)==0;
requires pad!=2 || (v&65535)==0;
reads bytes(p,4);
modifies bytes(p,4);
ensures result==v;
ensures load8(p)!=61 && load8(p+1)!=61;
ensures (load8(p+2)==61)==(pad==2);
ensures (load8(p+3)==61)==(pad!=0);
fn cr_prove_b64_group(p,v,pad) {
    cr_b64_write_group(p,v,pad);
    let decoded=cr_b64_read_group(p,pad);
    assert (decoded>>18)==(v>>18);
    assert ((decoded>>12)&63)==((v>>12)&63);
    assert ((decoded>>6)&63)==((v>>6)&63);
    assert (decoded&63)==(v&63);
    return decoded;
}
