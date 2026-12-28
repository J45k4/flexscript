// One non-final fixed-Huffman block, or stored blocks if those are
// shorter. End every packet with a byte-aligned Z_SYNC_FLUSH marker.
import "compress-common.flex";

// Each field spans at most four bytes. Preserve the previous field's
// low bits and clear unused high bits, including the final alignment.
fn sz_put(out,cap,bit,value,width) {
    if width<1 || width>18 || !sw_fits(bit,width,cap*8) {return -1;}
    let p=out+(bit>>3);let shift=bit&7;
    let x=(value&((1<<width)-1))<<shift;
    if shift {x=x|(load8(p)&((1<<shift)-1));}
    store8(p,x);
    if shift+width>8 {store8(p+1,x>>8);}
    if shift+width>16 {store8(p+2,x>>16);}
    if shift+width>24 {store8(p+3,x>>24);}
    return bit+width;
}

// Returned code occupies the upper bits, width the low nibble.
fn sz_fixed_code(s) {
    if s<144 {return (sz_reverse(48+s,8)<<4)|8;}
    if s<256 {return (sz_reverse(256+s,9)<<4)|9;}
    if s<280 {return (sz_reverse(s-256,7)<<4)|7;}
    return (sz_reverse(s-88,8)<<4)|8;
}
fn sz_high(x) {
    let b=0;
    if x>=256 {b=8;x=x>>8;}
    if x>=16 {b=b+4;x=x>>4;}
    if x>=4 {b=b+2;x=x>>2;}
    return b+(x>=2);
}
fn sz_length_code(n) {
    if n<=10 {return n+254;}
    if n==258 {return 285;}
    let b=sz_high(n-3)-2;
    return 257+4*b+((n-3)>>b);
}
fn sz_distance_code(d) {
    if d<=4 {return d-1;}
    let b=sz_high(d-1)-1;
    return 2*b+((d-1)>>b);
}
fn sz_put_match(out,cap,bit,n,d) {
    let s=sz_length_code(n);let code=sz_fixed_code(s);
    // The low extra bits are exactly the suffix of length-3 or distance-1.
    // sz_put masks away all higher bits, including for zero-width suffixes.
    let bits=(code>>4)|((n-3)<<(code&15));
    bit=sz_put(out,cap,bit,bits,(code&15)+sz_length_bits(s));
    s=sz_distance_code(d);
    bits=sz_reverse(s,5)|((d-1)<<5);
    return sz_put(out,cap,bit,bits,5+sz_distance_bits(s));
}

// One candidate per three-byte hash. A stale ring index can only
// nominate a distance. Verify every byte against actual history before
// emitting a match, including matches extending into the current packet.
fn sz_recent(work,p,at) {
    let key=load8(p)|(load8(p+1)<<8)|(load8(p+2)<<16);
    let slot=work+(((key*2654435761)>>17)&32767)*2;
    let prev=load8(slot)|(load8(slot+1)<<8);
    store8(slot,at);store8(slot+1,(at&32767)>>8);
    return 1+((at-prev-1)&32767);
}
fn sz_match(ring,head,p,i,n,d) {
    let limit=n-i;if limit>258 {limit=258;}
    let k=0;
    while k<limit && i+k<d {
        if load8(ring+((head+i+k-d)&32767))!=load8(p+i+k) {return k;}
        k=k+1;
    }
    while k<limit && load8(p+i+k-d)==load8(p+i+k) {k=k+1;}
    return k;
}
fn sz_fixed_block(z,p,n,out,cap) {
    let bit=sz_put(out,cap,0,2,3);
    let head=load64(z+8);let have=load64(z+16);
    let i=0;
    while i<n && bit>=0 {
        let length=0;let d=0;
        if n-i>=3 {
            d=sz_recent(sz_work(z),p+i,head+i);
            if d<=have+i {length=sz_match(sz_ring(z),head,p,i,n,d);}
        }
        if length>=4 || (length==3 && d<=4096) {
            bit=sz_put_match(out,cap,bit,length,d);
            i=i+length;
            // Index the end of long runs as well as their beginning.
            if n-i>=2 {sz_recent(sz_work(z),p+i-1,head+i-1);}
        }else {
            let code=sz_fixed_code(load8(p+i));
            bit=sz_put(out,cap,bit,code>>4,code&15);i=i+1;
        }
    }
    // On incompressible input the fixed budget can run out before the
    // last literal. The stored block still contributes all its history.
    while i+2<n {sz_recent(sz_work(z),p+i,head+i);i=i+1;}
    // Seven-bit EOB and the three zero header bits of an empty stored block.
    bit=sz_put(out,cap,bit,0,10);
    if bit<0 || ((bit+7)>>3)>cap-4 {return -1;}
    let at=(bit+7)>>3;
    cr_store32le(out+at,0xffff0000);
    return at+4;
}

fn sz_stored_size(n) {return n+10+5*((n-1)/65535);}
fn sz_stored(p,n,out,cap) {
    let size=sz_stored_size(n);if size>cap {return -1;}
    let i=0;let at=0;
    while i<n {
        let count=n-i;if count>65535 {count=65535;}
        store8(out+at,0);cr_store32le(out+at+1,count|((65535-count)<<16));
        cr_copy(out+at+5,p+i,count);
        at=at+5+count;i=i+count;
    }
    store8(out+at,0);cr_store32le(out+at+1,0xffff0000);
    return size;
}

fn sz_encode(z,input,n,out,cap) {
    if !sz_begin(z,input,n,out,cap,1) {return -1;}
    let prefix=0;
    if !load64(z+16) {
        if cap<2 {return -1;}
        store8(out,0x78);store8(out+1,1);prefix=2;
    }
    let limit=sz_stored_size(n);
    if limit>cap-prefix {limit=cap-prefix;}
    let count=sz_fixed_block(z,input,n,out+prefix,limit);
    if count<0 {count=sz_stored(input,n,out+prefix,limit);}
    if count<0 {return -1;}
    sz_commit(z,1,input,n);
    return prefix+count;
}
