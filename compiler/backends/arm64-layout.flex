// Linux AArch64 static PIE. Image offsets are relative to the load bias.
// Align mappings for 4, 16 and 64 KiB kernels. ADRP itself always uses 4 KiB.
fn a64_page(n) {return (n+65535)&(-65536);}
fn a64_image_size(end,data,limit) {
    if limit<0 || limit>268435456 || end<=65536 || end>limit
        || (end&3) || data<16 || data>limit {return 0;}
    let size=a64_page(end)+data;
    if size>limit {return 0;}
    return size;
}

// The frame record occupies [fp,fp+16). Only the Linux executable reserves
// fp-8 for the guard. Android objects retain the original local offsets.
fn a64_slot_bytes(slot,object) {return (slot+2-object)*8;}
fn a64_frame_bytes(slots,object) {return ((slots+1-object)*8+15)&(-16);}

// Resolve a pair of instructions with no run-time relocations. The only
// special symbol is -1, the guard on the last zero-fill page of the RW load.
// Both data and guard are after text and within the 256 MiB image budget.
fn a64_address_pair(site,target,reg) {
    let pages=(target>>12)-(site>>12);
    let adrp=0x90000000|((pages&3)<<29)|((pages>>2)<<5)|reg;
    let add=0x91000000|((target&4095)<<10)|(reg<<5)|reg;
    return adrp|(add<<32);
}
fn a64_link_pair(site,reg,symbol,end,size) {
    if site<65536 || site>end-8 || (site&3) {return 0;}
    let base=a64_page(end);
    if reg==9 {
        if symbol!= -1 {return 0;}
        return a64_address_pair(site,a64_page(size),reg);
    }
    if (reg!=0 && reg!=10) || symbol<0 || symbol>=size {return 0;}
    let target=base+symbol;
    if target>=size {return 0;}
    return a64_address_pair(site,target,reg);
}
requires n>0 && n<=268435456-65536;
requires site>=65536 && site<=n+65536-8;
ensures n>=8 && site-65536>=0 && site-65536<=n-8;
lemma fn a64_patch_range(site,n) {}

requires writable_bytes(p,8);
reads bytes(p,8);
modifies bytes(p,8);
ensures load64(p)==pair;
fn a64_store_pair(p,pair) {store64(p,pair);return 0;}

// The supplied buffer starts at the first byte of RX, not the ELF header.
requires n>0 && n<=268435456-65536;
requires size>=((n+65536+65535)&-65536)+16 && size<=268435456;
requires writable_bytes(code,n);
reads bytes(code,n);
modifies bytes(code,n);
ensures result==0 || result==1;
ensures !result || (site>=65536 && site<=n+65536-8 && !(site&3));
fn a64_patch_pair(code,n,site,reg,symbol,size) {
    let pair=a64_link_pair(site,reg,symbol,n+65536,size);
    if !pair {return 0;}
    proof {a64_patch_range(site,n);}
    a64_store_pair(code+(site-65536),pair);
    proof {assert load64(code+(site-65536))==pair;}
    return 1;
}

fn a64_phdr(p,kind,flags,offset,file,memory,alignment) {
    store64(p,kind|(flags<<32));store64(p+8,offset);
    store64(p+16,offset);store64(p+24,offset);
    store64(p+32,file);store64(p+40,memory);store64(p+48,alignment);
    return p+56;
}
fn a64_headers(p,entry,end,size) {
    // ELF64 LE ET_DYN, EM_AARCH64. Four program headers, five sections.
    store64(p,0x10102464c457f);store64(p+8,0);
    store64(p+16,0x100b70003);store64(p+24,entry);
    store64(p+32,64);store64(p+40,320);
    store64(p+48,(64<<32)|(56<<48));
    store64(p+56,4|(64<<16)|(5<<32)|(4<<48));
    let data=a64_page(end);
    let extent=a64_page(size)+65536;
    p=a64_phdr(p+64,1,4,0,65536,65536,65536);       // read-only metadata
    p=a64_phdr(p,1,5,65536,end-65536,end-65536,65536);
    p=a64_phdr(p,1,6,data,size-data,extent-data,65536);
    return a64_phdr(p,0x6474e551,6,0,0,0,16);      // PT_GNU_STACK
}
