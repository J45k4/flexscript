// Production AArch64 PIE sizing, program headers, frame and address encoding.
// The header specification is independent of the emitter's word packing.
import "../backends/arm64-layout.flex";
import "program-headers.flex";

requires n>=0 && n<=268435456;
ensures result>=n && result-n<65536 && (result&65535)==0;
ensures result<=268435456;
fn arm64_prove_page(n) {return a64_page(n);}

// Reject malformed and unrepresentable sizes before computing their sum.
// Conversely, every well-formed image that fits the file budget is accepted.
ensures !result || (end>65536 && end<=limit && !(end&3) && data>=16 && data<=limit);
ensures !result || (limit<=268435456 && result<=limit && result>=131088);
fn arm64_prove_size(end,data,limit) {
    let size=a64_image_size(end,data,limit);
    if limit<0 || limit>268435456 || end<=65536 || end>limit
        || (end&3) || data<16 || data>limit {assert !size;return 0;}
    let base=(end+65535)&-65536;
    assert base>=end && base>=131072 && base<=268435456;
    let sum=base+data;
    assert sum>=131088 && sum<=536870912;
    if sum>limit {assert !size;return 0;}
    assert size==sum;
    let guard=arm64_prove_page(sum);
    assert guard+65536<=268500992;
    return sum;
}

requires bias>=0 && bias<=0x7fffffffffffffff-268500992;
requires lo>=0 && lo<hi && hi<=268500992;
ensures bias+lo>=0 && bias+lo<bias+hi;
lemma fn arm64_order(bias,lo,hi) {
    assert bias+lo>=0;
    assert bias+hi>=0;
    assert (bias+hi)-(bias+lo)==hi-lo;
    assert hi-lo>0;
}

requires x>=0 && x<cut && cut<=w && !(cut&mask);
requires mask==4095 || mask==16383 || mask==65535;
ensures (x&(~mask))!=(w&(~mask));
lemma fn arm64_distinct(x,cut,w,mask) {
    assert (x&(~mask))<=x;
    assert (x&(~mask))<cut;
    assert (w&(~mask))>=cut;
}

// A 64 KiB boundary separates any two bytes across R/RX, RX/RW or RW/guard.
// The load bias need only be aligned to the kernel page size being checked.
requires bias>=0 && bias<=0x7fffffffffffffff-268500992;
requires 0<=x && x<boundary && boundary<=w && w<268500992;
requires !(boundary&65535);
requires mask==4095 || mask==16383 || mask==65535;
requires !(bias&mask);
ensures result==1;
fn arm64_prove_separation(bias,boundary,x,w,mask) {
    let cut=bias+boundary;
    assert !(cut&mask);
    proof {
        arm64_order(bias,x,boundary);
        if w>boundary {arm64_order(bias,boundary,w);}
        arm64_distinct(bias+x,cut,bias+w,mask);
    }
    return ((bias+x)&(~mask))!=((bias+w)&(~mask));
}

requires writable_bytes(4096,288);
requires entry>=65536 && entry<end && end<=268435456;
requires size>=((end+65535)&-65536)+16 && size<=268435456;
reads bytes(4096,288);
modifies bytes(4096,288);
ensures result==4096+288;
fn arm64_prove_headers(entry,end,size) {
    let p=4096;
    let after=a64_headers(p,entry,end,size);
    assert load64(p)==0x00010102464c457f && !load64(p+8);
    assert load64(p+16)==0x0000000100b70003 && load64(p+24)==entry;
    assert load64(p+32)==64 && load64(p+40)==320;
    assert load64(p+48)==0x0038004000000000 && load64(p+56)==0x0004000500400004;
    let data=(end+65535)&-65536;
    let guard=(size+65535)&-65536;
    let ro=elf_segment_matches(p+64,1,4,0,65536,65536,65536);
    let rx=elf_segment_matches(p+120,1,5,65536,end-65536,end-65536,65536);
    let rw=elf_segment_matches(p+176,1,6,data,size-data,guard+65536-data,65536);
    let stack=elf_segment_matches(p+232,0x6474e551,6,0,0,0,16);
    assert ro && rx && rw && stack;
    return after;
}

// Even if every 16-byte IR instruction adds an operand, the 256 MiB IR
// limit plus 4,096 locals leaves all frame byte counts encodable by MOVZ/K.
requires slots>=0 && slots<=16781312;
requires object==0 || object==1;
ensures result>=0 && result<4294967296 && !(result&15);
ensures object || result>=16;
fn arm64_prove_frame(slots,object) {
    let bytes=a64_frame_bytes(slots,object);
    let needed=slots*8;
    if !object {needed=needed+8;}
    assert bytes>=needed && bytes-needed<16;
    return bytes;
}

requires slots>=1 && slots<=16781312;
requires index>=0 && index<slots;
ensures result>=16 && !(result&7);
fn arm64_prove_slot(slots,index) {
    let bytes=a64_frame_bytes(slots,0);
    let slot=a64_slot_bytes(index,0);
    assert bytes>=(slots+1)*8;
    assert slot<=(slots+1)*8;
    assert slot<=bytes;
    let previous=a64_slot_bytes(index-1,0);
    assert slot-previous==8;
    return slot;
}

requires slots>=1 && slots<=16781312;
requires index>=0 && index<slots;
ensures result==(index+1)*8;
fn arm64_prove_object_slot(slots,index) {
    let bytes=a64_frame_bytes(slots,1);
    let slot=a64_slot_bytes(index,1);
    assert bytes>=slots*8 && slot<=slots*8 && slot<=bytes;
    return slot;
}
