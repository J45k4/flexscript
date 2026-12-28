// CTAP 2.1 sections 6.5.6 and 6.5.7. These helpers are private to the
// clientPIN exchange. CBC here has no padding or authentication and is
// restricted to the PIN hash and the protocol's one- or two-block token.
import "../crypto/p256.flex";
import "../crypto/aes.flex";

// Undo the FIPS 197 affine transform in eight lanes at once. Inverse
// SubBytes reuses the field inversion inside the portable forward S-box.
fn fpin_inv_affine(x) {
    return 0x0505050505050505
        ^ ((x<<1)&0xfefefefefefefefe) ^ ((x>>7)&0x0101010101010101)
        ^ ((x<<3)&0xf8f8f8f8f8f8f8f8) ^ ((x>>5)&0x0707070707070707)
        ^ ((x<<6)&0xc0c0c0c0c0c0c0c0) ^ ((x>>2)&0x3f3f3f3f3f3f3f3f);
}
fn fpin_inv_sub(x) {
    return fpin_inv_affine(cr_aes_sub(fpin_inv_affine(x)));
}

// Inverse and forward shifts differ by two columns for the odd rows.
fn fpin_inv_rows(a,b) {
    return (cr_aes_shift_rows(a,b)&0x00ff00ff00ff00ff)
         | (cr_aes_shift_rows(b,a)&0xff00ff00ff00ff00);
}
// MixColumns squared adds 04 times the difference of opposite rows.
// Applying MixColumns once more gives the inverse.
fn fpin_premix(x) {
    let opposite=((x>>16)&0x0000ffff0000ffff)|((x<<16)&0xffff0000ffff0000);
    return x^cr_aes_xtime(cr_aes_xtime(x^opposite));
}
fn fpin_inv_mix(x) {return cr_aes_mix(fpin_premix(x));}

// Use the original 240-byte AES-256 key schedule in reverse order.
fn fpin_decrypt_block(rk,input,out) {
    let lo=load64(input)^load64(rk+224);
    let hi=load64(input+8)^load64(rk+232);
    let r=13;
    while r>=0 {
        let a=fpin_inv_rows(lo,hi);
        let b=fpin_inv_rows(hi,lo);
        lo=fpin_inv_sub(a)^load64(rk+16*r);
        hi=fpin_inv_sub(b)^load64(rk+16*r+8);
        if r {
            lo=fpin_inv_mix(lo);
            hi=fpin_inv_mix(hi);
        }
        r=r-1;
    }
    store64(out,lo);
    store64(out+8,hi);
    return out;
}

// A null chain denotes the implicit all-zero IV in protocol one.
fn fpin_chain(dst,block,chain) {
    let a=load64(block);
    let b=load64(block+8);
    if chain {
        a=a^load64(chain);
        b=b^load64(chain+8);
    }
    store64(dst,a);
    store64(dst+8,b);
    return dst;
}

// Protocol two only needs the AES half of the shared secret for these
// commands. The final MAC is keyed by the decrypted token, never the
// shared secret. Omitted salt means 32 zero bytes per RFC 5869.
fn fpin_aes_key(protocol,z,key) {
    if protocol==1 {return crypto_sha256(z,32,key);}
    if protocol==2 {return crypto_hkdf_sha256(0,0,z,32,"CTAP2 AES key",13,key,32);}
    return 0;
}

// The caller supplies SHA-256(PIN) and, for protocol two, a fresh random
// IV in the first 16 bytes of out. Emit only one encrypted hash block.
fn fpin_seal_hash(protocol,rk,hash,out) {
    let block=out;
    if protocol==1 {fpin_chain(block,hash,0);}
    else if protocol==2 {
        block=out+16;
        fpin_chain(block,hash,out);
    } else {return 0;}
    cr_aes_encrypt(rk,14,block);
    return block+16-out;
}

// n includes the explicit protocol-two IV. Reject every other length
// before reading even the first ciphertext byte.
fn fpin_token_size(protocol,n) {
    if protocol==1 && (n==16 || n==32) {return n;}
    if protocol==2 && n==48 {return 32;}
    return 0;
}
fn fpin_open_token(protocol,rk,wire,n,token) {
    let size=fpin_token_size(protocol,n);
    if !size {return 0;}
    let chain=0;
    if protocol==2 {
        chain=wire;
        wire=wire+16;
    }
    let i=0;
    while i<size {
        fpin_decrypt_block(rk,wire+i,token+i);
        fpin_chain(token+i,token+i,chain);
        chain=wire+i;
        i=i+16;
    }
    return size;
}

// Copy only the protocol's MAC length. In particular do not expose the
// discarded half of a protocol-one HMAC in the caller's output buffer.
fn fpin_publish(protocol,mac,out) {
    if protocol!=1 && protocol!=2 {return 0;}
    cr_copy16(out,mac);
    if protocol==1 {cr_clear16(out+16);}
    else {cr_copy16(out+16,mac+16);}
    return protocol;
}
fn fpin_auth_param(protocol,rk,wire,n,client_hash,out,scratch) {
    let token=scratch;
    let mac=scratch+32;
    let size=fpin_open_token(protocol,rk,wire,n,token);
    if !size || !crypto_hmac_sha256(token,size,client_hash,32,mac) {return 0;}
    return fpin_publish(protocol,mac,out);
}
