import "../pin-protocol.flex";

// Each lane is the XOR of rotations by 1, 3 and 6 plus 05. In particular
// no neighboring bit or arithmetic sign extension can reach the result.
spec fn fpin_spec_inv_affine(v) {
    let b=v&255;
    return (5^(b<<1)^(b>>7)^(b<<3)^(b>>5)^(b<<6)^(b>>2))&255;
}
reads nothing;
modifies nothing;
ensures forall i in 0..8: ((result>>(8*i))&255)==fpin_spec_inv_affine(x>>(8*i));
fn fpin_prove_affine(x) {return fpin_inv_affine(x);}

reads nothing;
modifies nothing;
ensures result==a;
fn fpin_prove_rows(a,b) {
    return fpin_inv_rows(cr_aes_shift_rows(a,b),cr_aes_shift_rows(b,a));
}

// Check the square of MixColumns used as the inverse pre-processing
// step, in independent scalar byte arithmetic.
spec fn fpin_spec_double(v) {
    let x=(v&255)<<1;
    if x>=256 {return x^0x11b;}
    return x;
}
spec fn fpin_spec_premix(x,y) {
    return (x&255)^fpin_spec_double(fpin_spec_double(x^y));
}
reads nothing;
modifies nothing;
ensures forall i in 0..8: ((result>>(8*i))&255)==fpin_spec_premix(x>>(8*i),x>>(8*(i^2)));
fn fpin_prove_premix(x) {return fpin_premix(x);}

// The final forward matrix acts on the preprocessed columns above.
// Each row has coefficients 02,03,01,01 in cyclic order.
spec fn fpin_spec_mix_row(a,b,c,d) {
    return ((b^(c^d))&255)^fpin_spec_double(a^b);
}
reads nothing;
modifies nothing;
verify;
fn fpin_prove_inv_mix(word) {
    let x=fpin_premix(word);
    let r=fpin_inv_mix(word);
    assert (r&255)==fpin_spec_mix_row(x,x>>8,x>>16,x>>24);
    assert ((r>>8)&255)==fpin_spec_mix_row(x>>8,x>>16,x>>24,x);
    assert ((r>>16)&255)==fpin_spec_mix_row(x>>16,x>>24,x,x>>8);
    assert ((r>>24)&255)==fpin_spec_mix_row(x>>24,x,x>>8,x>>16);
    assert ((r>>32)&255)==fpin_spec_mix_row(x>>32,x>>40,x>>48,x>>56);
    assert ((r>>40)&255)==fpin_spec_mix_row(x>>40,x>>48,x>>56,x>>32);
    assert ((r>>48)&255)==fpin_spec_mix_row(x>>48,x>>56,x>>32,x>>40);
    assert ((r>>56)&255)==fpin_spec_mix_row(x>>56,x>>32,x>>40,x>>48);
    return r;
}

// Enumerate all 256 S-box values in groups of eight. Each row covers
// 32 consecutive input octets with no carries between lanes.
fn fpin_prove_sub_case(x) {return fpin_inv_sub(cr_aes_sub(x))==x;}
fn fpin_prove_sub_row(x) {
    return fpin_prove_sub_case(x) && fpin_prove_sub_case(x+0x0808080808080808)
        && fpin_prove_sub_case(x+0x1010101010101010) && fpin_prove_sub_case(x+0x1818181818181818);
}
reads nothing;
modifies nothing;
ensures result==1;
fn fpin_prove_sub() {
    return fpin_prove_sub_row(0x0706050403020100) && fpin_prove_sub_row(0x2726252423222120)
        && fpin_prove_sub_row(0x4746454443424140) && fpin_prove_sub_row(0x6766656463626160)
        && fpin_prove_sub_row(0x8786858483828180) && fpin_prove_sub_row(0xa7a6a5a4a3a2a1a0)
        && fpin_prove_sub_row(0xc7c6c5c4c3c2c1c0) && fpin_prove_sub_row(0xe7e6e5e4e3e2e1e0);
}

// For arbitrary old bytes and possibly aliased buffers, CBC combines
// exactly one full block with the previous ciphertext or the IV.
requires writable_bytes(dst,16) && readable_bytes(src,16);
requires chain!=0 && readable_bytes(chain,16);
reads bytes(dst,16),bytes(src,16),bytes(chain,16);
modifies bytes(dst,16);
ensures result==dst;
ensures load64(dst)==old(load64(src)^load64(chain));
ensures load64(dst+8)==old(load64(src+8)^load64(chain+8));
fn fpin_prove_chain(dst,src,chain) {return fpin_chain(dst,src,chain);}

requires writable_bytes(dst,16) && readable_bytes(src,16);
reads bytes(dst,16),bytes(src,16);
modifies bytes(dst,16);
ensures result==dst;
ensures load64(dst)==old(load64(src)) && load64(dst+8)==old(load64(src+8));
fn fpin_prove_zero_iv(dst,src) {return fpin_chain(dst,src,0);}

reads nothing;
modifies nothing;
ensures (result==16)==(protocol==1 && n==16);
ensures (result==32)==((protocol==1 && n==32) || (protocol==2 && n==48));
ensures !result || (result==16 || result==32);
ensures !result || (result+16*(protocol-1)==n && n<=48);
fn fpin_prove_size(protocol,n) {return fpin_token_size(protocol,n);}

requires writable_bytes(4096,32) && readable_bytes(8192,32);
reads bytes(4096,32),bytes(8192,32);
modifies bytes(4096,32);
ensures (result==0)==(protocol!=1 && protocol!=2);
ensures result==0 || result==protocol;
ensures result || (forall i in 0..32: load8(4096+i)==old(load8(4096+i)));
ensures !result || (forall i in 0..16: load8(4096+i)==old(load8(8192+i)));
ensures result!=1 || (forall i in 16..32: load8(4096+i)==0);
ensures result!=2 || (forall i in 16..32: load8(4096+i)==old(load8(8192+i)));
fn fpin_prove_publish(protocol) {return fpin_publish(protocol,8192,4096);}

// Protocol negotiation and command dispatch for arbitrary input words.
// No selected subcommand sets or changes a PIN. A scoped token cannot
// silently become a legacy one when permission support was advertised.
reads nothing;
modifies nothing;
ensures (result==1)==(mask==1 || mask==5);
ensures (result==2)==(mask==2 || mask==3 || mask==6 || mask==7);
ensures result==0 || result==1 || result==2;
fn fpin_prove_protocol(mask) {return fpin_protocol(mask);}

reads nothing;
modifies nothing;
ensures result==0 || result==5 || result==9;
ensures (result==5)==(mask>=1 && mask<=3 && (permission==1 || permission==2));
ensures (result==9)==(mask>=5 && mask<=7 && (permission==1 || permission==2));
fn fpin_prove_command(mask,permission) {return fpin_token_command(mask,permission);}

reads nothing;
modifies nothing;
ensures result==(count==5 && kty==2 && alg== -25 && curve==1);
fn fpin_prove_key_fields(count,kty,alg,curve) {return fpin_key_fields(count,kty,alg,curve);}

// Five bytes are sufficient for the entire getKeyAgreement body and for
// the map header, protocol and subcommand of either token request.
requires protocol==1 || protocol==2;
requires writable_bytes(4096,24) && writable_bytes(8192,5);
reads bytes(4096,24),bytes(8192,5);
modifies bytes(4096,24),bytes(8192,5);
ensures result==5 && load8(8192)==0xa2 && load8(8193)==1;
ensures load8(8194)==protocol && load8(8195)==2 && load8(8196)==2;
fn fpin_prove_key_request(protocol) {
    fc_writer(4096,8192,5);
    return fpin_key_request(4096,protocol);
}

requires protocol!=1 && protocol!=2;
reads nothing;
modifies nothing;
ensures result== -1;
fn fpin_prove_refuse_key_request(protocol,w) {return fpin_key_request(w,protocol);}

requires writable_bytes(4096,24) && writable_bytes(8192,5);
reads bytes(4096,24),bytes(8192,5);
modifies bytes(4096,24),bytes(8192,5);
ensures (result!=0)==((permission==1 || permission==2)
    && (((mask==1 || mask==5) && n==16) || ((mask==2 || mask==3 || mask==6 || mask==7) && n==32)));
ensures result || load64(4112)==0;
ensures !result || (load64(4112)==5 && load8(8193)==1 && load8(8195)==2 && load8(8196)==result);
ensures !result || ((n==16 && load8(8194)==1) || (n==32 && load8(8194)==2));
ensures !result || ((mask<4 && result==5 && load8(8192)==0xa4) || (mask>4 && result==9 && load8(8192)==0xa6));
fn fpin_prove_token_header(mask,permission,n) {
    fc_writer(4096,8192,5);
    return fpin_token_header(4096,mask,permission,n);
}

// No memory access for PIN byte counts outside the allowed range.
requires n<4 || n>63;
reads nothing;
modifies nothing;
ensures result==0;
fn fpin_prove_pin_length(pin,n) {return fpin_pin_bytes(pin,n);}

requires n>=4 && n<=63 && readable_bytes(4096,63);
reads bytes(4096,63);
modifies nothing;
ensures result==(load8(4096+n-1)!=0);
fn fpin_prove_pin_suffix(n) {return fpin_pin_bytes(4096,n);}

// The full MAC entry point must reject malformed wire lengths without
// touching even the private schedule, scratch or caller's destination.
requires !(protocol==1 && (n==16 || n==32)) && !(protocol==2 && n==48);
reads nothing;
modifies nothing;
ensures result==0;
fn fpin_prove_bad_token(protocol,n,rk,wire,hash,out,tmp) {
    return fpin_auth_param(protocol,rk,wire,n,hash,out,tmp);
}
