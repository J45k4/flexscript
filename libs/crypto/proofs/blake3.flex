import "../blake3.flex";

// Bias by the sign bit to compare unsigned 64-bit totals. No valid input
// or output count may wrap, even when crossing the signed-word boundary.
reads nothing;
modifies nothing;
ensures result==(n>=0 && ((total+n)^0x8000000000000000)>=(total^0x8000000000000000));
fn proof_b3_fits(total,n) {return cr_b3_fits(total,n);}

// Every possible byte count splits into <2^54 completed chunks, a pending
// chunk, and a pending final block within that chunk. In particular a full
// last block stays in the chunk even at 1024-byte boundaries.
reads nothing;
modifies nothing;
fn proof_b3_lengths(total) {
    let chunks=cr_b3_chunks(total);
    let filled=cr_b3_chunk_len(total);
    let used=cr_b3_block_len(total);
    assert chunks>=0 && chunks<(1<<54);
    assert filled>=0 && filled<=1024 && (filled==0)==(total==0);
    assert used>=0 && used<=64 && (used==0)==(total==0);
    assert (chunks<<10)+filled==total;
    assert used<=filled && ((filled-used)&63)==0;
    assert filled!=1024 || (used==64 && chunks+1<(1<<54));
    return 0;
}

// CHUNK_START is set for the first block, including the empty message.
// CHUNK_END is independent. Neither PARENT nor ROOT can be set here.
requires filled>=0 && filled<=1024 && (last==0 || last==1);
ensures (result&1)==(filled<=64);
ensures (result&2)==2*last;
ensures (result&(~3))==0;
fn proof_b3_leaf_flags(filled,last) {return cr_b3_chunk_flags(filled,last);}

// Pending input and cached root output use the same byte bound.
requires used>=0 && used<64 && n>=0;
ensures result>=0 && result<=n && (result==0)==(n==0);
ensures used+result<=64 && (result==n || used+result==64);
fn proof_b3_take(used,n) {return cr_b3_take(used,n);}

// Both kinds of compression must preserve the counter across the 32-bit
// boundary. The last two working words contain length and domain flags.
requires writable_bytes(p,32);
requires counter>=0 && counter<(1<<58);
reads bytes(p,32);
modifies bytes(p,32);
ensures load64(p)>=0 && load64(p)<=0xffffffff;
ensures load64(p+8)>=0 && load64(p+8)<(1<<26);
ensures (load64(p)|(load64(p+8)<<32))==counter;
ensures load64(p+16)==len && load64(p+24)==flags;
fn proof_b3_header(p,counter,len,flags) {return cr_b3_header(p,counter,len,flags);}

// Check the complete G function against independent 32-bit shift/rotate
// expressions, with arbitrary message words and four writable working slots.
requires writable_bytes(s,32);
reads bytes(s,32);
modifies bytes(s,32);
fn proof_b3_g(s,x,y) {
    let a=load64(s)&0xffffffff;
    let b=load64(s+8)&0xffffffff;
    let c=load64(s+16)&0xffffffff;
    let d=load64(s+24)&0xffffffff;
    a=(a+b+x)&0xffffffff;
    d=((d^a)>>16)|(((d^a)<<16)&0xffffffff);
    c=(c+d)&0xffffffff;
    b=((b^c)>>12)|(((b^c)<<20)&0xffffffff);
    a=(a+b+y)&0xffffffff;
    d=((d^a)>>8)|(((d^a)<<24)&0xffffffff);
    c=(c+d)&0xffffffff;
    b=((b^c)>>7)|(((b^c)<<25)&0xffffffff);
    cr_b3_g(s,s+8,s+16,s+24,x,y);
    assert load64(s)==a && load64(s+8)==b;
    assert load64(s+16)==c && load64(s+24)==d;
    return 0;
}

// Each 64-bit slice of the tree parent must restore its original key and
// concatenate the two children in order. The right CV slot becomes the key.
requires writable_bytes(ctx,136);
requires readable_bytes(left,8) && disjoint_bytes(ctx,136,left,8);
reads bytes(ctx+32,8), bytes(ctx+64,8), bytes(ctx+96,8), bytes(ctx+128,8), bytes(left,8);
modifies bytes(ctx+64,8), bytes(ctx+96,8), bytes(ctx+128,8);
ensures load64(ctx+64)==old(load64(ctx+32));
ensures load64(ctx+96)==old(load64(left));
ensures load64(ctx+128)==old(load64(ctx+64));
fn proof_b3_parent_word(ctx,left) {return cr_b3_parent_word(ctx,left);}
