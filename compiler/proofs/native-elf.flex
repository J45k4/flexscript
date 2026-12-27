// These roots call the production Linux x86-64 layout and relocation code.
// Addresses in an image are byte offsets, with an arbitrary common load bias.
import "../native-layout.flex";

requires n>=0 && n<=268435456;
ensures result>=n && result-n<4096 && (result&4095)==0;
ensures result<=268435456;
fn elf_prove_page(n) {return nx_page(n);}

// All four inputs are arbitrary signed words. In particular, oversized or
// negative lengths cannot wrap around and pass the file budget check.
ensures !result || (code_end>4096 && data_size>=8 && (dynamic==0 || dynamic==1));
ensures !result || (limit>=0 && limit<=268435456 && code_end<=limit && data_size<=limit);
fn elf_prove_size(code_end,data_size,dynamic,limit) {
    return nx_file_size(code_end,data_size,dynamic,limit);
}

// Check the guard separately on every accepted size, including a file
// whose final writable byte lies exactly at the end of a page.
requires size>=8200 && size<=limit && limit<=268435456;
ensures result>=size && result-size<4096 && !(result&4095);
ensures result+4096<=268439552;
fn elf_prove_guard_page(size,limit) {return nx_guard_address(size);}

// Completeness and page separation, including the last partial RX page,
// the optional sealed linkage page, mutable data and the zero-fill guard.
requires code_end>4096 && code_end<=268435456;
requires data_size>=8 && data_size<=268435456;
requires dynamic==0 || dynamic==1;
requires limit>=0 && limit<=268435456;
ensures result==0 || (result>=8200 && result<=limit);
fn elf_prove_partition(code_end,data_size,dynamic,limit) {
    let rw=nx_page(code_end);
    let data=nx_data_base(code_end,dynamic);
    assert rw>=code_end && rw-code_end<4096 && !(rw&4095);
    assert data==rw+dynamic*4096 && data>=code_end && data<code_end+8192 && !(data&4095);
    let size=data+data_size;
    assert size>=8200 && size<=536875008;
    let actual=nx_file_size(code_end,data_size,dynamic,limit);
    if size>limit {assert actual==0;return 0;}
    assert actual==size;
    elf_prove_guard_page(size,limit);
    return size;
}

// The maximum 256 MiB image can contain one additional zero-fill page.
// The loader's bias must leave the entire mapping representable.
requires bias>=0 && bias<=0x7fffffffffffffff-268439552;
requires lo>=0 && lo<hi && hi<=268439552;
ensures bias+lo>=0 && bias+lo<bias+hi;
lemma fn elf_bias_order(bias,lo,hi) {
    assert bias+lo>=0;
    assert bias+hi>=0;
    assert (bias+hi)-(bias+lo)==hi-lo;
    assert hi-lo>0;
}

// A page boundary strictly after the executable byte and at or before
// the writable byte rules out sharing even one virtual memory page.
requires x>=0 && x<boundary && boundary<=w && !(boundary&4095);
ensures (x&-4096)<boundary && (w&-4096)>=boundary;
ensures (x&-4096)!=(w&-4096);
lemma fn elf_distinct_pages(x,boundary,w) {
    assert (x&-4096)<=x;
    assert (x&-4096)<boundary;
    assert (w&-4096)>=boundary;
}

// Bias is supplied by the kernel. It is page-aligned and the complete
// mapping, including the guard page, must fit in the positive address range.
requires bias>=0 && bias<=0x7fffffffffffffff-268439552 && !(bias&4095);
requires end>4096 && end<=268435456;
requires dynamic==0 || dynamic==1;
requires size>=((end+4095)&-4096)+dynamic*4096+8 && size<=268435456;
requires x>=4096 && x<end;
requires w>=((end+4095)&-4096) && w<((size+4095)&-4096)+4096;
ensures result==1;
fn elf_prove_biased_pages(bias,end,size,dynamic,x,w) {
    let rw=nx_page(end);
    let data=nx_data_base(end,dynamic);
    let guard=nx_guard_address(size);
    assert rw>=end && !(rw&4095);
    assert data==rw+dynamic*4096 && size-data>=8;
    assert guard>=size && !(guard&4095);
    assert guard<=268435456 && w<268439552;
    assert ((bias+4096)&4095)==0 && ((bias+rw)&4095)==0;
    assert ((bias+data)&4095)==0 && ((bias+guard)&4095)==0;
    proof {
        elf_bias_order(bias,x,rw);
        if w>rw {elf_bias_order(bias,rw,w);}
        elf_distinct_pages(bias+x,bias+rw,bias+w);
    }
    return ((bias+x)&-4096)!=((bias+w)&-4096);
}

// One process guard lives just below the saved rbp. Every local, caller
// spill, and cached operand home occupies eight bytes below that guard.
// The bound covers 4,096 locals, three spill homes and 65,536 operands.
requires count>=1 && count<=69635 && index>=0 && index<count;
ensures result<= -16 && (result&7)==0;
fn elf_prove_slot(count,index) {
    let bytes=nx_frame_bytes(count);
    let slot=nx_slot(index);
    assert bytes>=count*8 && bytes<count*8+16 && !(bytes&15);
    assert slot+8<= -8;
    assert -slot<=8+bytes;
    return slot;
}

requires index>=0 && index<69635;
ensures result==8;
fn elf_prove_slot_spacing(index) {
    let before=nx_slot(index-1);
    let slot=nx_slot(index);
    return before-slot;
}

requires site>=4096 && site<=268435456;
requires symbol>= -4 && symbol<268435456;
ensures result==symbol;
fn elf_prove_record(site,symbol) {
    let record=nx_record(site,symbol);
    let stored=nx_record_site(record);
    assert stored==site;
    return nx_record_symbol(record);
}

requires code_end>4096 && code_end<=268435456;
ensures result==(site>=4096 && site<=code_end-4);
ensures !result || (site+3<code_end && site+3>=site);
fn elf_prove_site(site,code_end) {return nx_site(site,code_end);}

requires base>=8192 && base<=size && size<=268435456;
requires dynamic==0 || dynamic==1;
requires symbol>=0;
ensures !result || (result>=base && result<size);
fn elf_prove_data(symbol,base,size,dynamic) {
    let actual=nx_target(symbol,base,size,dynamic);
    if symbol>=size {assert actual==0;return 0;}
    let target=base+symbol;
    if target>=size {assert actual==0;return 0;}
    assert actual==target;
    return target;
}

requires base>=8192 && base<=size && size<=268435456;
requires dynamic==0 || dynamic==1;
ensures result>=size && result-size<4096 && !(result&4095);
ensures result+8<=268439552;
fn elf_prove_guard(base,size,dynamic) {return nx_target(-1,base,size,dynamic);}

// GOT slots are disjoint from the dynamic table and fit entirely in RELRO.
requires rw>=8192 && rw<=268435456-4104 && !(rw&4095);
requires size>=rw+4104 && size<=268435456;
requires i>=0 && i<3;
ensures result==rw+256+i*8 && result>=rw+192 && result+8<=rw+4096;
fn elf_prove_got(i,rw,size) {return nx_target(-2-i,rw+4096,size,1);}

requires symbol< -1;
requires dynamic==0 || (dynamic==1 && symbol< -4);
ensures result==0;
fn elf_prove_reject(symbol,base,size,dynamic) {return nx_target(symbol,base,size,dynamic);}

// Write only the operand, then decode the four stored bytes as a signed
// x86 rel32 from the end of the instruction. This covers both directions
// and every load bias, including carries in the low 32 bits.
requires site>=4096 && site<=268435456-4;
requires target>=0 && target<=268435456;
requires writable_bytes(4096,4);
reads bytes(4096,4);
modifies bytes(4096,4);
ensures result==bias+target;
fn elf_prove_relocation(site,target,bias) {
    let disp=nx_disp(site,target);
    assert disp>= -2147483648 && disp<=2147483647;
    nx_store_disp(4096,site,target);
    let raw=load8(4096)|(load8(4097)<<8)|(load8(4098)<<16)|(load8(4099)<<24);
    let signed=(raw<<32)>>32;
    assert signed==disp;
    let next=site+4;
    let expected=target-next;
    assert signed==expected;
    assert next+expected==target;
    return bias+(next+expected);
}
