// Linux x86-64 Flexscript release images, after signature and digest checks.
// Keep this module usable by the original bootstrap tools. All offsets used
// for reads are derived from the checked file size or the bounded RX length.
fn nv_segment(ph,kind,flags,offset,address,filesz,memsz,alignment) {
    return load64(ph)==(kind|(flags<<32)) && load64(ph+8)==offset
        && load64(ph+16)==address && load64(ph+24)==address
        && load64(ph+32)==filesz && load64(ph+40)==memsz && load64(ph+48)==alignment;
}

fn nv_interp(p) {
    let path="/lib64/ld-linux-x86-64.so.2";
    // The last word overlaps by four bytes to include exactly the final NUL.
    return load64(p)==load64(path) && load64(p+8)==load64(path+8)
        && load64(p+16)==load64(path+16) && load64(p+20)==load64(path+20);
}

fn nv_tag(p,tag,value) {return load64(p)==tag && load64(p+8)==value;}

fn nv_names(p) {
    let names="\0dlopen\0dlsym\0__libc_start_main\0libc.so.6\0";
    return load64(p)==load64(names) && load64(p+8)==load64(names+8)
        && load64(p+16)==load64(names+16) && load64(p+24)==load64(names+24)
        && load64(p+32)==load64(names+32) && load64(p+34)==load64(names+34);
}
fn nv_symbol(p,name,info) {
    return load64(p)==(name|(info<<32)) && !load64(p+8) && !load64(p+16);
}
fn nv_symbols(p) {
    return nv_symbol(p,0,0) && nv_symbol(p+24,1,18) && nv_symbol(p+48,8,18)
        && nv_symbol(p+72,14,18) && load64(p+96)==0x400000001
        && load64(p+104)==1 && load64(p+112)==0x300000002 && !load64(p+120);
}

// Both generations import the same three libc symbols. No lazy bindings,
// extra dependencies, text relocations or alternate relocation targets.
fn nv_tables(p,strings,symbols,hash,rela) {
    return nv_tag(p,1,32) && nv_tag(p+16,4,hash) && nv_tag(p+32,5,strings)
        && nv_tag(p+48,10,42) && nv_tag(p+64,6,symbols) && nv_tag(p+80,11,24)
        && nv_tag(p+96,7,rela) && nv_tag(p+112,8,72) && nv_tag(p+128,9,24);
}

fn nv_relocation(p,target,symbol) {
    return load64(p)==target && load64(p+8)==((symbol<<32)|6) && !load64(p+16);
}

fn nv_relocations(p,got) {
    return nv_relocation(p,got,1) && nv_relocation(p+24,got+8,2)
        && nv_relocation(p+48,got+16,3);
}

// ET_EXEC is compatibility-only. The released static image has one LOAD.
// The dynamic image has a fixed 688-byte trailer, ending in four headers.
// Never use a candidate's e_phoff or a segment address as a read pointer.
fn nv_legacy(bytes,size,count,entry) {
    let base=4194304;
    if count==1 {
        return load64(bytes+32)==64 && entry==base+120
            && nv_segment(bytes+64,1,7,0,base,size,size,4096);
    }
    if count!=4 || size<120+688 || (size&7) || load64(bytes+32)!=size-224 {return 0;}
    let ph=bytes+size-224;
    let got=base+size-688;
    // 34-byte startup stub followed by at most seven bytes of alignment.
    if entry<base+120 || entry<got-41 || entry>got-34 {return 0;}
    return nv_segment(ph,6,4,size-224,base+size-224,224,224,8)
        && nv_segment(ph+56,3,4,size-256,base+size-256,28,28,1)
        && nv_segment(ph+112,1,7,0,base,size,size,4096)
        && nv_segment(ph+168,2,6,size-416,base+size-416,160,160,8)
        && nv_interp(ph-32) && nv_names(bytes+size-664) && nv_symbols(bytes+size-616)
        && nv_tables(ph-192,got+24,got+72,got+168,got+200)
        && nv_tag(ph-48,0,0) && nv_relocations(ph-264,got);
}

// Return the first page after the RX file range, or zero on rejection.
// Bound n before rounding so even a forged 64-bit length cannot wrap.
fn nv_rw_offset(size,n,entry) {
    if n<=0 || n>size-4096 || entry<4096 || entry>=4096+n {return 0;}
    let rw=(4096+n+4095)&-4096;
    if rw>size-8 {return 0;}
    return rw;
}

// Complete the last file-backed page, then reserve a zero-filled guard page.
fn nv_rw_memory(data) {return ((data+4095)&-4096)+4096;}

fn nv_loads(ph,size,entry) {
    let n=load64(ph+56+32);
    let rw=nv_rw_offset(size,n,entry);
    if !rw {return 0;}
    let data=size-rw;
    if !nv_segment(ph,1,4,0,0,4096,4096,4096)
        || !nv_segment(ph+56,1,5,4096,4096,n,n,4096)
        || !nv_segment(ph+112,1,6,rw,rw,data,nv_rw_memory(data),4096) {return 0;}
    return rw;
}

fn nv_stack(ph) {return nv_segment(ph,0x6474e551,6,0,0,0,0,16);}

// DT_FLAGS must request eager binding. DT_FLAGS_1 must carry NOW and PIE.
fn nv_pie_tables(tags) {
    return nv_tables(tags,544,592,688,720)
        && nv_tag(tags+144,30,8) && nv_tag(tags+160,0x6ffffffb,0x08000001)
        && nv_tag(tags+176,0,0);
}

fn nv_relro(ph,rw) {
    return nv_segment(ph,2,6,rw,rw,192,192,8)
        && nv_segment(ph+56,0x6474e552,4,rw,rw,4096,4096,1);
}

// ET_DYN layout v1. The dynamic variant has a full RELRO page before
// mutable data. The 28-byte SysV hash table at 688 ends before Rela at 720.
fn nv_pie(bytes,size,count,entry) {
    if size<8200 || load64(bytes+32)!=64 {return 0;}
    if count==4 {
        return nv_loads(bytes+64,size,entry) && nv_stack(bytes+232);
    }
    if count!=8 {return 0;}
    let rw=nv_loads(bytes+176,size,entry);
    if !rw || rw>size-4096-8 {return 0;}
    return nv_segment(bytes+64,6,4,64,64,448,448,8)
        && nv_segment(bytes+120,3,4,512,512,28,28,1)
        && nv_relro(bytes+344,rw)
        && nv_stack(bytes+456) && nv_interp(bytes+512) && nv_names(bytes+544) && nv_symbols(bytes+592)
        && nv_pie_tables(bytes+rw) && nv_relocations(bytes+720,rw+256);
}

fn nv_type(bytes,size) {
    // The upgrader caps downloads at 64 MiB. Check the full ELF64 ident,
    // version, machine, reserved bytes and absence of a section table.
    if bytes<=0 || size<121 || size>67108864 {return 0;}
    if load64(bytes)!=0x00010102464c457f || load64(bytes+8) || load64(bytes+40)
        || load64(bytes+48)!=((64<<32)|(56<<48)) {return 0;}
    let kind=load64(bytes+16);
    if kind==((1<<32)|(62<<16)|3) {return 3;}
    if kind==((1<<32)|(62<<16)|2) {return 2;}
    return 0;
}

fn nv_native(bytes,size) {
    let kind=nv_type(bytes,size);
    if !kind {return 0;}
    let entry=load64(bytes+24);
    let count=load64(bytes+56); // e_phnum followed by three zero section fields
    if kind==3 {return nv_pie(bytes,size,count,entry);}
    return nv_legacy(bytes,size,count,entry);
}
