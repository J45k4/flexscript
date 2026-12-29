import "../native-relocate.flex";

// A growth that succeeds accommodates the complete existing table and
// the next record, and stays within the maximum possible relocation count.
ensures !result || (cap>=0 && result>cap && result<=67108864 && result*4<=limit);
ensures !result || (cap*8>=0 && cap*8+8<=result*8 && result*8<=536870912);
fn elf_prove_growth(cap,limit) {
    let next=nx_grow_capacity(cap,limit);
    if cap>=0 && cap<=67108864 && limit>=0 && limit<=268435456 {
        let expected=2*cap;
        if cap==0 {expected=4096;}
        if expected*4<=limit {assert next==expected;}
        else {assert next==0;}
    }else {assert next==0;}
    return next;
}

// Every byte of a writable or RELRO region follows RX and precedes
// the sealed guard page. Use this independently of symbol arithmetic.
requires end>4096 && end<=start;
requires start<=address && address<stop && stop<=size && size<=268435456;
ensures address>=end && address<=((size+4095)&-4096);
lemma fn elf_address_span(end,start,address,stop,size) {
    assert ((size+4095)&-4096)>=size;
}

// Check the production decision against an independent specification for
// every 64-bit record. The site must fit entirely inside RX. The symbol
// must designate a file-backed data byte, the guard, or an active GOT slot.
requires end>4096 && end<=268435456;
requires dynamic==0 || dynamic==1;
requires base>=8192 && base>=end+dynamic*4096 && base<=268435456;
requires size>=base+8 && size<=268435456;
ensures !result || (result>=end && result<=((size+4095)&-4096));
fn elf_prove_resolution(record,end,base,size,dynamic) {
    assert end<=base && base<=size;
    if dynamic {assert end<=base-4096;}
    let target=nx_resolve_record(record,end,base,size,dynamic);
    let at=record&0xffffffff;
    let symbol=record>>32;
    if at<4096 || at>end-4 {assert target==0;return target;}
    if symbol>=0 {
        assert symbol<=2147483647;
        if base+symbol>=size {assert target==0;return target;}
        // Establish the low bytes incrementally before the full-width sum.
        let expected=base+symbol;
        assert (target&0xff)==(expected&0xff);
        assert (target&0xffff)==(expected&0xffff);
        assert (target&0xffffff)==(expected&0xffffff);
        assert (target&0xffffffff)==(expected&0xffffffff);
        assert target==base+symbol;
        assert target>=base && target<size;
        proof {elf_address_span(end,base,target,size,size);}
        return target;
    }
    if symbol== -1 {
        assert target==((size+4095)&-4096) && target>=size;
        return target;
    }
    if dynamic && symbol>= -4 {
        assert target==base-4096+256+(-2-symbol)*8;
        assert target>=base-4096 && target<base;
        proof {elf_address_span(end,base-4096,target,base,size);}
        return target;
    }
    assert target==0;
    return target;
}
