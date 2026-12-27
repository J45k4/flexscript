import "common.flex";

// BLAKE3, including the binary hash tree and extendable output. Hash and
// keyed hash default to 32 bytes. XOF and derive_key emit outlen bytes.
// Keys are exactly 32 readable bytes. Derivation contexts are public,
// application-specific byte strings, distinct for each use of the material.
// Supply readable inputs and disjoint writable output and context storage.
// Null is valid for an empty span. Calls return 1 on success, 0 on failure
// (except the size query). Rejected calls leave output and state untouched.
//
// The caller owns crypto_blake3_size() opaque bytes for incremental use.
// Init starts a fresh message. Update accepts bytes until the first squeeze
// or final, including up to 2^64-1 bytes total. Squeeze emits successive
// bytes (up to 2^64-1 in all). Even a zero-length squeeze ends input.
// Final emits the next bytes, then wipes the context. Wipe abandoned states
// explicitly, especially when keyed. Streaming uses no other allocation.
// One-shot calls allocate, wipe and release one context.

// Layout in bytes: tag, unsigned byte count, flags, root block length (4x8),
// key (32), current CV (32), pending block (64), 16 working words (16x8),
// output block (64), then one 32-byte chaining value per tree level.
fn crypto_blake3_size() {return 352+54*32;}

fn cr_b3_iv(p) {
    store64(p,0xbb67ae856a09e667);
    store64(p+8,0xa54ff53a3c6ef372);
    store64(p+16,0x9b05688c510e527f);
    store64(p+24,0x5be0cd191f83d9ab);
    return 0;
}
fn cr_b3_copy_cv(dst,src) {
    store64(dst,load64(src));
    store64(dst+8,load64(src+8));
    store64(dst+16,load64(src+16));
    store64(dst+24,load64(src+24));
    return 0;
}

// Working words are zero-extended 32-bit values in 64-bit slots. Chaining
// values, keys, message blocks and output use packed little-endian bytes.
fn cr_b3_g(pa,pb,pc,pd,x,y) {
    let a=load64(pa);
    let b=load64(pb);
    let c=load64(pc);
    let d=load64(pd);
    a=(a+b+x)&0xffffffff;
    d=cr_rotr32(d^a,16);
    c=(c+d)&0xffffffff;
    b=cr_rotr32(b^c,12);
    a=(a+b+y)&0xffffffff;
    d=cr_rotr32(d^a,8);
    c=(c+d)&0xffffffff;
    b=cr_rotr32(b^c,7);
    store64(pa,a);
    store64(pb,b);
    store64(pc,c);
    store64(pd,d);
    return 0;
}
fn cr_b3_round(s,m0,m1,m2,m3,m4,m5,m6,m7,m8,m9,m10,m11,m12,m13,m14,m15) {
    // Columns followed by diagonals.
    cr_b3_g(s,s+32,s+64,s+96,m0,m1);
    cr_b3_g(s+8,s+40,s+72,s+104,m2,m3);
    cr_b3_g(s+16,s+48,s+80,s+112,m4,m5);
    cr_b3_g(s+24,s+56,s+88,s+120,m6,m7);
    cr_b3_g(s,s+40,s+80,s+120,m8,m9);
    cr_b3_g(s+8,s+48,s+88,s+96,m10,m11);
    cr_b3_g(s+16,s+56,s+64,s+104,m12,m13);
    cr_b3_g(s+24,s+32,s+72,s+112,m14,m15);
    return 0;
}
// The chunk counter is at most 54 bits, the output-block counter 58 bits.
fn cr_b3_header(p,counter,len,flags) {
    store64(p,counter&0xffffffff);
    store64(p+8,counter>>32);
    store64(p+16,len);
    store64(p+24,flags);
    return 0;
}
fn cr_b3_compress(ctx,block,counter,len,flags) {
    let cv=ctx+64;
    let s=ctx+160;
    let i=0;
    while i<8 {
        store64(s+i*8,cr_load32le(cv+i*4));
        i=i+1;
    }
    store64(s+64,0x6a09e667);
    store64(s+72,0xbb67ae85);
    store64(s+80,0x3c6ef372);
    store64(s+88,0xa54ff53a);
    cr_b3_header(s+96,counter,len,flags);

    // Load each word once. Successive argument lists apply MSG_PERMUTATION.
    let m0=cr_load32le(block);
    let m1=cr_load32le(block+4);
    let m2=cr_load32le(block+8);
    let m3=cr_load32le(block+12);
    let m4=cr_load32le(block+16);
    let m5=cr_load32le(block+20);
    let m6=cr_load32le(block+24);
    let m7=cr_load32le(block+28);
    let m8=cr_load32le(block+32);
    let m9=cr_load32le(block+36);
    let m10=cr_load32le(block+40);
    let m11=cr_load32le(block+44);
    let m12=cr_load32le(block+48);
    let m13=cr_load32le(block+52);
    let m14=cr_load32le(block+56);
    let m15=cr_load32le(block+60);
    cr_b3_round(s,m0,m1,m2,m3,m4,m5,m6,m7,m8,m9,m10,m11,m12,m13,m14,m15);
    cr_b3_round(s,m2,m6,m3,m10,m7,m0,m4,m13,m1,m11,m12,m5,m9,m14,m15,m8);
    cr_b3_round(s,m3,m4,m10,m12,m13,m2,m7,m14,m6,m5,m9,m0,m11,m15,m8,m1);
    cr_b3_round(s,m10,m7,m12,m9,m14,m3,m13,m15,m4,m0,m11,m2,m5,m8,m1,m6);
    cr_b3_round(s,m12,m13,m9,m11,m15,m10,m14,m8,m7,m2,m5,m3,m0,m1,m6,m4);
    cr_b3_round(s,m9,m14,m11,m5,m8,m12,m15,m1,m13,m3,m0,m10,m2,m6,m4,m7);
    cr_b3_round(s,m11,m15,m5,m0,m1,m9,m8,m6,m14,m10,m2,m12,m3,m4,m7,m13);

    // Root output preserves its input CV for subsequent output counters.
    // A non-root only needs the low half, which becomes the next CV.
    let out=cv;
    if flags&8 {out=ctx+288;}
    i=0;
    while i<8 {
        let high=load64(s+64+8*i);
        cr_store32le(out+4*i,load64(s+8*i)^high);
        if flags&8 {cr_store32le(out+32+4*i,high^cr_load32le(cv+4*i));}
        i=i+1;
    }
    return 0;
}

// The key at offset 32 is supplied by the initializer. Modes: hash = 0,
// KEYED_HASH = 16, DERIVE_KEY_CONTEXT = 32, DERIVE_KEY_MATERIAL = 64.
fn cr_b3_start(ctx,mode) {
    store64(ctx,0x424c414b45330001);
    store64(ctx+8,0);
    store64(ctx+16,mode);
    store64(ctx+24,0);
    cr_b3_copy_cv(ctx+64,ctx+32);
    cr_fill(ctx+96,0,crypto_blake3_size()-96);
    return 1;
}
fn crypto_blake3_init(ctx) {
    if !cr_span(ctx,crypto_blake3_size()) {return 0;}
    cr_b3_iv(ctx+32);
    return cr_b3_start(ctx,0);
}
fn crypto_blake3_init_keyed(ctx,key) {
    if !cr_span(ctx,crypto_blake3_size()) || !cr_span(key,32)
        || cr_overlap(ctx,crypto_blake3_size(),key,32) {return 0;}
    cr_b3_copy_cv(ctx+32,key);
    return cr_b3_start(ctx,16);
}
fn cr_b3_valid(ctx,output) {
    if !cr_span(ctx,crypto_blake3_size()) || load64(ctx)!=0x424c414b45330001 {return 0;}
    let flags=load64(ctx+16);
    let mode=flags&(~15);
    if mode!=0 && mode!=16 && mode!=32 && mode!=64 {return 0;}
    let kind=flags&15;
    let len=load64(ctx+24);
    if kind==0 {return len==0;}
    if !output || len<0 || len>64 {return 0;}
    return kind==11 || (kind==10 && len>0) || (kind==12 && len==64);
}

// total is unsigned. Each supplied span length is nonnegative and signed.
fn cr_b3_fits(total,n) {return n>=0 && (total>=0 || n<=~total);}

// Keep the last block of the last chunk pending, even when full. A complete
// block is only known to be non-final once another byte arrives.
fn cr_b3_chunks(total) {
    if !total {return 0;}
    return cr_shr64(total-1,10);
}
fn cr_b3_chunk_len(total) {
    if !total {return 0;}
    return ((total-1)&1023)+1;
}
fn cr_b3_block_len(total) {
    if !total {return 0;}
    return ((total-1)&63)+1;
}
fn cr_b3_take(used,n) {
    if n<64-used {return n;}
    return 64-used;
}
fn cr_b3_chunk_flags(filled,last) {return (filled<=64)|(last<<1);}

// A parent block is left CV || right CV and starts from the original key.
// Copy the right child before reusing its slot for the key.
fn cr_b3_parent_word(ctx,left) {
    store64(ctx+96,load64(left));
    store64(ctx+128,load64(ctx+64));
    store64(ctx+64,load64(ctx+32));
    return 0;
}
fn cr_b3_parent(ctx,left) {
    cr_b3_parent_word(ctx,left);
    cr_b3_parent_word(ctx+8,left+8);
    cr_b3_parent_word(ctx+16,left+16);
    cr_b3_parent_word(ctx+24,left+24);
    return 0;
}

// Bit k of the number of completed chunks indicates that slot k holds a
// subtree of 2^k chunks. Propagate carries, always taking the older subtree
// on the left. With a subsequent byte, the new count is strictly below 2^54.
fn cr_b3_push(ctx,chunks,mode) {
    let slot=ctx+352;
    while chunks&1 {
        cr_b3_parent(ctx,slot);
        cr_b3_compress(ctx,ctx+96,0,64,mode|4);
        slot=slot+32;
        chunks=chunks>>1;
    }
    cr_b3_copy_cv(slot,ctx+64);
    cr_b3_copy_cv(ctx+64,ctx+32);
    return 0;
}

fn crypto_blake3_update(ctx,data,n) {
    if !cr_b3_valid(ctx,0) || !cr_span(data,n) || cr_overlap(ctx,crypto_blake3_size(),data,n) {return 0;}
    let total=load64(ctx+8);
    if !cr_b3_fits(total,n) {return 0;}
    let chunks=cr_b3_chunks(total);
    let filled=cr_b3_chunk_len(total);
    let used=cr_b3_block_len(total);
    let mode=load64(ctx+16);
    store64(ctx+8,total+n);
    while n {
        if used==64 || (used==0 && n>64) {
            let block=ctx+96;
            if !used {
                // A whole non-final block can be read directly from input.
                block=data;
                data=data+64;
                n=n-64;
                filled=filled+64;
            }
            let end=filled==1024;
            cr_b3_compress(ctx,block,chunks,64,mode|cr_b3_chunk_flags(filled,end));
            if end {
                cr_b3_push(ctx,chunks,mode);
                chunks=chunks+1;
                filled=0;
            }
            used=0;
        } else {
            let take=cr_b3_take(used,n);
            cr_copy(ctx+96+used,data,take);
            data=data+take;
            n=n-take;
            used=used+take;
            filled=filled+take;
        }
    }
    return 1;
}

// Fold occupied slots from small to large. Leave the final node uncompressed:
// ROOT uses its own output-block counter, starting at zero, even for one leaf.
fn cr_b3_root(ctx) {
    let total=load64(ctx+8);
    let mode=load64(ctx+16);
    let count=cr_b3_chunks(total);
    let counter=count;
    let len=cr_b3_block_len(total);
    let flags=mode|cr_b3_chunk_flags(cr_b3_chunk_len(total),1);
    cr_fill(ctx+96+len,0,64-len);
    let slot=ctx+352;
    while count {
        if count&1 {
            cr_b3_compress(ctx,ctx+96,counter,len,flags);
            cr_b3_parent(ctx,slot);
            flags=mode|4;
            len=64;
            counter=0;
        }
        slot=slot+32;
        count=count>>1;
    }
    store64(ctx+8,0);
    store64(ctx+16,flags|8);
    store64(ctx+24,len);
    return 0;
}
fn cr_b3_output_block(ctx,counter) {
    return cr_b3_compress(ctx,ctx+96,counter,load64(ctx+24),load64(ctx+16));
}
fn crypto_blake3_squeeze(ctx,out,n) {
    if !cr_b3_valid(ctx,1) || !cr_span(out,n) || cr_overlap(ctx,crypto_blake3_size(),out,n) {return 0;}
    if !(load64(ctx+16)&8) {cr_b3_root(ctx);}
    let total=load64(ctx+8);
    if !cr_b3_fits(total,n) {return 0;}
    while n {
        let used=total&63;
        if !used {cr_b3_output_block(ctx,cr_shr64(total,6));}
        let take=cr_b3_take(used,n);
        cr_copy(out,ctx+288+used,take);
        total=total+take;
        out=out+take;
        n=n-take;
    }
    store64(ctx+8,total);
    return 1;
}
fn crypto_blake3_final_xof(ctx,out,outlen) {
    if !crypto_blake3_squeeze(ctx,out,outlen) {return 0;}
    return crypto_wipe(ctx,crypto_blake3_size());
}
fn crypto_blake3_final(ctx,out) {return crypto_blake3_final_xof(ctx,out,32);}

// Derivation first hashes the context with the IV, then hashes the material
// with that 32-byte result as its key. Each stage has its own domain flag.
fn crypto_blake3_init_derive_key(ctx,context,cn) {
    if !cr_span(ctx,crypto_blake3_size()) || !cr_span(context,cn)
        || cr_overlap(ctx,crypto_blake3_size(),context,cn) {return 0;}
    cr_b3_iv(ctx+32);
    cr_b3_start(ctx,32);
    crypto_blake3_update(ctx,context,cn);
    cr_b3_root(ctx);
    cr_b3_output_block(ctx,0);
    cr_b3_copy_cv(ctx+32,ctx+288);
    return cr_b3_start(ctx,64);
}
fn cr_b3_hash(mode,aux,an,data,n,out,outlen) {
    if !cr_span(aux,an) || !cr_span(data,n) || !cr_span(out,outlen)
        || cr_overlap(aux,an,out,outlen) || cr_overlap(data,n,out,outlen) {return 0;}
    let ctx=cr_alloc(crypto_blake3_size());
    if !ctx {return 0;}
    let ok=0;
    if mode==16 {ok=crypto_blake3_init_keyed(ctx,aux);}
    else if mode==64 {ok=crypto_blake3_init_derive_key(ctx,aux,an);}
    else {ok=crypto_blake3_init(ctx);}
    ok=ok && crypto_blake3_update(ctx,data,n) && crypto_blake3_squeeze(ctx,out,outlen);
    cr_free(ctx,crypto_blake3_size());
    return ok;
}
fn crypto_blake3_xof(data,n,out,outlen) {return cr_b3_hash(0,0,0,data,n,out,outlen);}
fn crypto_blake3(data,n,out) {return crypto_blake3_xof(data,n,out,32);}
fn crypto_blake3_keyed_xof(key,data,n,out,outlen) {return cr_b3_hash(16,key,32,data,n,out,outlen);}
fn crypto_blake3_keyed(key,data,n,out) {return crypto_blake3_keyed_xof(key,data,n,out,32);}
fn crypto_blake3_derive_key(context,cn,material,n,out,outlen) {
    return cr_b3_hash(64,context,cn,material,n,out,outlen);
}
