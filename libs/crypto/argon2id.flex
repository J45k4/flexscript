// Argon2id v1.3, RFC 9106. Each block contains 128 little-endian words.
// The loops process all lanes in one slice before starting the next slice.
import "blake2b.flex";

// H0 contains the requested memory cost, even if the matrix will round down.
fn cr_argon2_le32(ctx,x) {
    cr_store32le(ctx+344,x);
    return cr_b2b_update(ctx,ctx+344,4);
}

fn cr_argon2_field(ctx,p,n) {
    cr_argon2_le32(ctx,n);
    return cr_b2b_update(ctx,p,n);
}

fn cr_argon2_initial(ctx,password,pn,salt,sn,secret,kn,ad,an,memory_kib,passes,lanes,outlen,h0) {
    cr_b2b_start(ctx,64);
    cr_argon2_le32(ctx,lanes);
    cr_argon2_le32(ctx,outlen);
    cr_argon2_le32(ctx,memory_kib);
    cr_argon2_le32(ctx,passes);
    cr_argon2_le32(ctx,0x13);
    cr_argon2_le32(ctx,2);
    cr_argon2_field(ctx,password,pn);
    cr_argon2_field(ctx,salt,sn);
    cr_argon2_field(ctx,secret,kn);
    cr_argon2_field(ctx,ad,an);
    return cr_b2b_final(ctx,h0);
}

fn cr_argon2_digest_size(left) {
    if left>64 {return 64;}
    return left;
}

// H' (RFC 9106 section 3.3). The 64-byte chaining buffer follows the
// 352-byte BLAKE2b context. Only intermediate digests lose their last half.
fn cr_argon2_hprime(ctx,p,n,out,left) {
    let v=ctx+352;
    cr_b2b_start(ctx,cr_argon2_digest_size(left));
    cr_argon2_le32(ctx,left);
    cr_b2b_update(ctx,p,n);
    cr_b2b_final(ctx,v);
    while left>64 {
        cr_copy(out,v,32);
        out=out+32;
        left=left-32;
        cr_b2b_start(ctx,cr_argon2_digest_size(left));
        cr_b2b_update(ctx,v,64);
        cr_b2b_final(ctx,v);
    }
    cr_copy(out,v,left);
    return 0;
}

fn cr_argon2_seed(ctx,matrix,lanes,lane_length,h0) {
    let lane=0;
    while lane<lanes {
        let p=matrix+lane*lane_length*1024;
        cr_store32le(h0+68,lane);
        cr_store32le(h0+64,0);
        cr_argon2_hprime(ctx,h0,72,p,1024);
        cr_store32le(h0+64,1);
        cr_argon2_hprime(ctx,h0,72,p+1024,1024);
        lane=lane+1;
    }
    return 0;
}

// BlaMka uses only the low halves for the product. All additions and
// multiplications use the language's wrapping 64-bit arithmetic.
fn cr_argon2_blamka(x,y) {
    return x+y+(((x&0xffffffff)*(y&0xffffffff))<<1);
}

fn cr_argon2_g(pa,pb,pc,pd) {
    let a=load64(pa);
    let b=load64(pb);
    let c=load64(pc);
    let d=load64(pd);
    a=cr_argon2_blamka(a,b);
    d=cr_rotr64(d^a,32);
    c=cr_argon2_blamka(c,d);
    b=cr_rotr64(b^c,24);
    a=cr_argon2_blamka(a,b);
    d=cr_rotr64(d^a,16);
    c=cr_argon2_blamka(c,d);
    b=cr_rotr64(b^c,63);
    store64(pa,a);
    store64(pb,b);
    store64(pc,c);
    store64(pd,d);
    return 0;
}

// P operates on eight pairs of adjacent words. Their spacing is 16 bytes
// across a row and 128 bytes down a column (RFC 9106 section 3.6).
fn cr_argon2_permute(p,stride) {
    let a=p;
    let b=a+stride;
    let c=b+stride;
    let d=c+stride;
    let e=d+stride;
    let f=e+stride;
    let g=f+stride;
    let h=g+stride;
    cr_argon2_g(a,c,e,g);
    cr_argon2_g(a+8,c+8,e+8,g+8);
    cr_argon2_g(b,d,f,h);
    cr_argon2_g(b+8,d+8,f+8,h+8);
    cr_argon2_g(a,c+8,f,h+8);
    cr_argon2_g(a+8,d,f+8,g);
    cr_argon2_g(b,d+8,e,g+8);
    cr_argon2_g(b+8,c,e+8,h);
    return 0;
}

fn cr_argon2_xor(dst,src) {
    let i=0;
    while i<1024 {
        store64(dst+i,load64(dst+i)^load64(src+i));
        i=i+8;
    }
    return 0;
}

// G(x,y) = R XOR P_columns(P_rows(R)), where R = x XOR y. Save R
// directly to dst, including its previous contents only on passes after
// the first. y may equal dst during address generation. z is disjoint.
fn cr_argon2_compress(x,y,dst,z,with_xor) {
    let i=0;
    while i<1024 {
        let r=load64(x+i)^load64(y+i);
        store64(z+i,r);
        if with_xor {r=r^load64(dst+i);}
        store64(dst+i,r);
        i=i+8;
    }
    i=0;
    while i<8 {
        cr_argon2_permute(z+i*128,16);
        i=i+1;
    }
    i=0;
    while i<8 {
        cr_argon2_permute(z+i*16,128);
        i=i+1;
    }
    return cr_argon2_xor(dst,z);
}

// The reference area excludes the immediately preceding block. A
// different lane contributes only completed slices.
fn cr_argon2_area(prior,pos,same) {
    if same {return prior+pos-1;}
    return prior-(pos==0);
}

// RFC 9106 section 3.4.2. The square can have its top bit set. The second
// product fits a signed word because area is bounded by the matrix size.
fn cr_argon2_relative(random,area) {
    let j1=random&0xffffffff;
    let square_high=cr_shr64(j1*j1,32);
    return area-1-((area*square_high)>>32);
}

fn cr_argon2_column(start,lane_length,relative) {
    let column=start+relative;
    if column>=lane_length {column=column-lane_length;}
    return column;
}

fn cr_argon2_previous(column,lane_length) {
    if column==0 {return lane_length-1;}
    return column-1;
}

// First pass, slices 0..1 use G(0,G(0,input)). Blocks 0 and 1 already
// exist in the first segment, so its initial address is entry 2 of page 1.
// Scratch blocks are z, zero, input (zero tail) and the address page.
fn cr_argon2_addresses(scratch,lane,slice,blocks,passes,pos) {
    let zero=scratch+1024;
    let input=scratch+2048;
    let page=scratch+3072;
    store64(input,0);
    store64(input+8,lane);
    store64(input+16,slice);
    store64(input+24,blocks);
    store64(input+32,passes);
    store64(input+40,2);
    store64(input+48,1+(pos>>7));
    cr_argon2_compress(zero,input,page,scratch,0);
    return cr_argon2_compress(zero,page,page,scratch,0);
}

fn cr_argon2_segment(matrix,scratch,passes,lanes,segment,pass,slice,lane) {
    let lane_length=4*segment;
    let row=matrix+lane*lane_length*1024;
    let begin=slice*segment;
    // Count completed slices before adding any available prefix of this
    // lane's current segment. Later passes use all three in cyclic order.
    let prior=begin;
    let start=0;
    if pass!=0 {
        prior=lane_length-segment;
        start=begin+segment;
    }
    let independent=pass==0 && slice<2;
    let first=0;
    if pass==0 && slice==0 {first=2;}
    let pos=first;
    while pos<segment {
        let column=begin+pos;
        let prev=row+cr_argon2_previous(column,lane_length)*1024;
        let random=0;
        if independent {
            if pos==first || (pos&127)==0 {
                cr_argon2_addresses(scratch,lane,slice,lanes*lane_length,passes,pos);
            }
            random=load64(scratch+3072+8*(pos&127));
        } else {
            random=load64(prev);
        }
        let other=lane;
        if pass!=0 || slice!=0 {other=cr_shr64(random,32)%lanes;}
        let area=cr_argon2_area(prior,pos,other==lane);
        let relative=cr_argon2_relative(random,area);
        let index=cr_argon2_column(start,lane_length,relative);
        let ref=matrix+(other*lane_length+index)*1024;
        cr_argon2_compress(prev,ref,row+column*1024,scratch,pass!=0);
        pos=pos+1;
    }
    return 0;
}

fn cr_argon2_fill(matrix,scratch,passes,lanes,segment) {
    let pass=0;
    while pass<passes {
        let slice=0;
        while slice<4 {
            let lane=0;
            while lane<lanes {
                cr_argon2_segment(matrix,scratch,passes,lanes,segment,pass,slice,lane);
                lane=lane+1;
            }
            slice=slice+1;
        }
        pass=pass+1;
    }
    return 0;
}

// Bound the inputs before doing any cost multiplication or allocation.
fn cr_argon2_costs(memory_kib,passes,lanes,outlen) {
    if lanes<1 || lanes>64 || passes<1 || passes>16 {return 0;}
    if memory_kib<8*lanes || memory_kib>262144 {return 0;}
    if outlen<4 || outlen>65536 {return 0;}
    return memory_kib*passes<=1048576;
}

fn cr_argon2_input(p,n,out,outlen) {
    return n<=1048576 && cr_span(p,n) && !cr_overlap(p,n,out,outlen);
}

// Derive a raw Argon2id v1.3 tag, optionally with secret and associated
// data. Readable input buffers are caller-owned, each at most 1 MiB.
// Salt requires at least 8 bytes. Empty inputs may be null. Supply a
// disjoint writable output of 4..65536 bytes. Costs are 1..64 lanes,
// 1..16 passes and 8*lanes..262144 KiB, with memory_kib*passes<=1048576.
// Applications should choose their own costs and cap untrusted requests.
// Argon2id uses data-dependent memory access after the first two slices.
//
// One private zeroed allocation holds the rounded matrix, four scratch
// blocks and 512 bytes for BLAKE2b, the chaining buffer and H0 with its
// block/lane suffix. The entire allocation is wiped and released here.
// The caller remains responsible for wiping password and secret buffers.
// Return 1 on success or 0 without writing out on rejection/alloc failure.
fn crypto_argon2id_ext(password,pn,salt,sn,secret,kn,ad,an,memory_kib,passes,lanes,out,outlen) {
    if !cr_argon2_costs(memory_kib,passes,lanes,outlen) || sn<8 || !cr_span(out,outlen) {return 0;}
    if !cr_argon2_input(password,pn,out,outlen) || !cr_argon2_input(salt,sn,out,outlen) {return 0;}
    if !cr_argon2_input(secret,kn,out,outlen) || !cr_argon2_input(ad,an,out,outlen) {return 0;}
    let segment=memory_kib/(4*lanes);
    let lane_length=4*segment;
    let matrix_size=lanes*lane_length*1024;
    let matrix=cr_alloc(matrix_size+4608);
    if !matrix {return 0;}
    let scratch=matrix+matrix_size;
    let ctx=scratch+4096;
    let h0=ctx+416;
    cr_argon2_initial(ctx,password,pn,salt,sn,secret,kn,ad,an,memory_kib,passes,lanes,outlen,h0);
    cr_argon2_seed(ctx,matrix,lanes,lane_length,h0);
    cr_argon2_fill(matrix,scratch,passes,lanes,segment);

    // At the barrier after the last slice the first lane's final block
    // can serve as the accumulator without affecting any future reference.
    let last=matrix+(lane_length-1)*1024;
    let lane=1;
    while lane<lanes {
        cr_argon2_xor(last,last+lane*lane_length*1024);
        lane=lane+1;
    }
    cr_argon2_hprime(ctx,last,1024,out,outlen);
    cr_free(matrix,matrix_size+4608);
    return 1;
}

// Password storage without a secret or associated data. Same costs, buffer
// requirements and return values as crypto_argon2id_ext. Generate a fresh
// random salt (16 bytes recommended). Store the salt, version and costs
// with the tag and compare recomputed tags using crypto_equal.
fn crypto_argon2id(password,pn,salt,sn,memory_kib,passes,lanes,out,outlen) {
    return crypto_argon2id_ext(password,pn,salt,sn,0,0,0,0,memory_kib,passes,lanes,out,outlen);
}
