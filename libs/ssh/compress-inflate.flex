// RFC 1951 packet inflater. An SSH payload ends at a flush, never at
// BFINAL. A partial flush can leave up to seven zero bits for the next
// packet. Nothing else may be split across the authenticated boundary.
import "compress-common.flex";

fn sz_window(cmf,flg) {
    if (cmf&15)!=8 || cmf>0x78 || (flg&32) || (cmf*256+flg)%31 {return 0;}
    return 256<<(cmf>>4);
}
// At least 25 bits of lookahead if present. No padding is required of
// the caller. Each consumer checks the actual number of bits it uses.
fn sz_peek(p,n,bit) {
    let at=bit>>3;
    if at<0 || at>=n {return 0;}
    if at+3<n {return cr_load32le(p+at)>>(bit&7);}
    let x=load8(p+at);
    if at+1<n {x=x|(load8(p+at+1)<<8);}
    if at+2<n {x=x|(load8(p+at+2)<<16);}
    return x>>(bit&7);
}
// The encoder sends 010 (non-final fixed block) and a seven-bit zero
// EOB, then flushes only complete bytes. All three header bits arrive.
fn sz_tail(left,bits) {
    if left<3 || left>10 || bits!=2 {return -1;}
    return 10-left;
}
fn sz_prefix(pending,first) {
    return pending>=0 && pending<=7 && !(first&((1<<pending)-1));
}

// Each 2560-byte table holds 16 counts, 16 insertion cursors and up
// to 288 symbols sorted by length and then by symbol. No expansion
// into a 2^15 table for every dynamic block. Alphabet 0 is code length,
// 1 is literal/length and 2 is distance.
fn sz_tree(t,lens,n,alphabet) {
    cr_fill(t,0,128);
    let i=0;let max=0;
    while i<n {
        let b=load8(lens+i);
        if b>15 {return 0;}
        if b {
            let slot=t+8*b;store64(slot,load64(slot)+1);
            if b>max {max=b;}
        }
        i=i+1;
    }
    let left=1;let count=0;i=1;
    while i<=max {
        let k=load64(t+8*i);
        left=2*left-k;if left<0 {return 0;}
        store64(t+128+8*i,count);count=count+k;i=i+1;
    }
    // The only permitted incomplete trees are a single one-bit code
    // (literal/length or distance) and an unused distance alphabet.
    if !max {return alphabet==2;}
    if left && (!alphabet || max!=1) {return 0;}
    i=0;
    while i<n {
        let b=load8(lens+i);
        if b {
            let slot=t+128+8*b;let at=load64(slot);
            store64(t+256+8*at,(i<<4)|b);store64(slot,at+1);
        }
        i=i+1;
    }
    return 1;
}
fn sz_symbol(t,bits) {
    let code=0;let start=0;let b=1;
    while b<=15 {
        code=2*code+(bits&1);bits=bits>>1;
        let count=load64(t+8*b);
        if code<count {return load64(t+256+8*(start+code));}
        code=code-count;start=start+count;b=b+1;
    }
    return 0;
}
fn sz_order(i) {
    if i<3 {return 16+i;}
    if i==3 {return 0;}
    if i&1 {return 9-(i>>1);}
    return 6+(i>>1);
}
fn sz_dynamic(t,p,n,bit) {
    if bit+14>8*n {return -1;}
    let bits=sz_peek(p,n,bit);bit=bit+14;
    let nl=257+(bits&31);let nd=1+((bits>>5)&31);let nc=4+((bits>>10)&15);
    if nl>286 || nd>30 || bit+3*nc>8*n {return -1;}
    let cl=t+5120;let lens=t+7680;
    cr_fill(lens,0,19);
    let i=0;
    while i<nc {
        store8(lens+sz_order(i),sz_peek(p,n,bit)&7);
        bit=bit+3;i=i+1;
    }
    if !sz_tree(cl,lens,19,0) {return -1;}
    i=0;
    while i<nl+nd {
        bits=sz_peek(p,n,bit);
        let entry=sz_symbol(cl,bits);if !entry {return -1;}
        bit=bit+(entry&15);bits=bits>>(entry&15);
        let value=entry>>4;let run=1;
        if value==16 {
            if !i {return -1;}
            value=load8(lens+i-1);run=3+(bits&3);bit=bit+2;
        }else if value==17 {value=0;run=3+(bits&7);bit=bit+3;}
        else if value==18 {value=0;run=11+(bits&127);bit=bit+7;}
        if bit>8*n || run>nl+nd-i {return -1;}
        cr_fill(lens+i,value,run);i=i+run;
    }
    if !load8(lens+256) || !sz_tree(t,lens,nl,1)
        || !sz_tree(t+2560,lens+nl,nd,2) {return -1;}
    return bit;
}

fn sz_fixed_symbol(bits) {
    let x=sz_reverse(bits,9);
    if x<96 {return ((256+(x>>2))<<4)|7;}
    if x<384 {return (((x>>1)-48)<<4)|8;}
    if x<400 {return ((88+(x>>1))<<4)|8;}
    return ((x-256)<<4)|9;
}
fn sz_can_copy(have,window,pos,cap,length,d) {
    return length>=3 && length<=258 && d>=1 && d<=window
        && d<=have+pos && sw_fits(pos,length,cap);
}
// A match may start before this packet and finish by repeating its own
// output. Each source byte must precede the byte currently being written.
fn sz_copy_byte(ring,head,out,i,d) {
    let src=i-d;
    if src<0 {store8(out+i,load8(ring+((head+src)&32767)));}
    else {store8(out+i,load8(out+src));}
    return i+1;
}
fn sz_copy_match(ring,head,out,pos,end,d) {
    while pos<end {pos=sz_copy_byte(ring,head,out,pos,d);}
    return pos;
}
fn sz_codes(z,p,n,bit,out,cap,dynamic) {
    let pos=load64(z+40);let table=sz_work(z);
    while bit<8*n {
        let bits=sz_peek(p,n,bit);let entry=0;
        if dynamic {entry=sz_symbol(table,bits);}
        else {entry=sz_fixed_symbol(bits);}
        bit=bit+(entry&15);let s=entry>>4;
        if !entry || bit>8*n || s>285 {return -1;}
        if s<256 {
            if pos>=cap {return -1;}
            store8(out+pos,s);pos=pos+1;
        }else if s==256 {
            store64(z+40,pos);return bit;
        }else {
            let length=sz_length(s,bits>>(entry&15));
            bit=bit+sz_length_bits(s);if bit>=8*n {return -1;}
            bits=sz_peek(p,n,bit);
            if dynamic {entry=sz_symbol(table+2560,bits);}
            else {entry=(sz_reverse(bits,5)<<4)|5;}
            bit=bit+(entry&15);s=entry>>4;
            if !entry || s>29 || bit+sz_distance_bits(s)>8*n {return -1;}
            let d=sz_distance(s,sz_peek(p,n,bit));bit=bit+sz_distance_bits(s);
            if !sz_can_copy(load64(z+16),load64(z+24),pos,cap,length,d) {return -1;}
            pos=sz_copy_match(sz_ring(z),load64(z+8),out,pos,pos+length,d);
        }
    }
    return -1;
}

fn sz_stored_length(word,at,n,pos,cap) {
    let length=word&65535;
    if (word>>16)!=65535-length || !sw_fits(at,length,n)
        || !sw_fits(pos,length,cap) {return -1;}
    return length;
}
fn sz_finish(z,out,pending) {
    let count=load64(z+40);if !count {return -1;}
    store64(z+32,pending);
    return sz_commit(z,2,out,count);
}
fn sz_decode(z,input,n,out,cap) {
    if !sz_begin(z,input,n,out,cap,2) {return -1;}
    let bit=load64(z+32);
    if !load64(z+16) {
        if n<2 {return -1;}
        let window=sz_window(load8(input),load8(input+1));
        if !window {return -1;}
        store64(z+24,window);bit=16;
    }else if !sz_prefix(bit,load8(input)) {return -1;}
    store64(z+40,0);
    while bit+3<=8*n {
        let bits=sz_peek(input,n,bit);
        let tail=sz_tail(8*n-bit,bits);
        if tail>=0 {return sz_finish(z,out,tail);}
        let tag=bits&7;bit=bit+3;
        if !tag {
            let at=(bit+7)>>3;if at+4>n {return -1;}
            let pos=load64(z+40);
            let count=sz_stored_length(cr_load32le(input+at),at+4,n,pos,cap);
            if count<0 {return -1;}
            if !count && at+4==n {return sz_finish(z,out,0);}
            cr_copy(out+pos,input+at+4,count);store64(z+40,pos+count);
            bit=(at+4+count)*8;
        }else {
            if tag!=2 && tag!=4 {return -1;}
            if tag==4 {
                bit=sz_dynamic(sz_work(z),input,n,bit);
                if bit<0 {return -1;}
            }
            bit=sz_codes(z,input,n,bit,out,cap,tag==4);
            if bit<0 {return -1;}
        }
    }
    return -1;
}
