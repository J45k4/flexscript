// Linux x86-64 PIE. File offsets are also virtual addresses relative to the
// load bias. These routines are shared with the source verification roots.
fn nx_page(n) {return (n+4095)&(-4096);}
fn nx_data_base(code_end,dynamic) {return nx_page(code_end)+dynamic*4096;}

// Return zero before performing any unbounded addition. The last, file-free
// page of the RW mapping holds the stack guard and is sealed at startup.
fn nx_file_size(code_end,data_size,dynamic,limit) {
    if limit<0 || limit>268435456 || code_end<=4096 || code_end>limit
        || data_size<8 || data_size>limit || (dynamic!=0 && dynamic!=1) {return 0;}
    // At most two 256 MiB spans and one linkage page after the checks above.
    let size=nx_data_base(code_end,dynamic)+data_size;
    if size>limit {return 0;}
    return size;
}
fn nx_guard_address(file_size) {return nx_page(file_size);}
fn nx_slot(index) {return -((index+2)*8);}
fn nx_frame_bytes(count) {return (count*8+15)&(-16);}

// Code uses signed RIP-relative displacements. The special symbols are the
// process guard (-1) and the three eager GOT slots (-2 through -4).
fn nx_target(symbol,base,file_size,dynamic) {
    if symbol>=0 {
        if symbol>=file_size {return 0;}
        let address=base+symbol;
        if address>=file_size {return 0;}
        return address;
    }
    if symbol== -1 {return nx_guard_address(file_size);}
    if !dynamic || symbol< -4 {return 0;}
    return base-4096+256+(-2-symbol)*8;
}
fn nx_disp(site,target) {return target-(site+4);}
fn nx_site(site,code_end) {return site>=4096 && site<=code_end-4;}
fn nx_record(site,symbol) {return site|(symbol<<32);}
fn nx_record_site(record) {return record&0xffffffff;}
fn nx_record_symbol(record) {return record>>32;}

// Patch exactly the four bytes owned by this reference, even at the end of
// the text segment. Negative rel32 values use the same low-byte encoding.
requires site>=4096 && site<=268435456-4;
requires target>=0 && target<=268435456;
requires writable_bytes(p,4);
reads bytes(p,4);
modifies bytes(p,4);
ensures result==0;
ensures target-(site+4)>= -2147483648 && target-(site+4)<=2147483647;
ensures load8(p)==((target-(site+4))&255);
ensures load8(p+1)==(((target-(site+4))>>8)&255);
ensures load8(p+2)==(((target-(site+4))>>16)&255);
ensures load8(p+3)==(((target-(site+4))>>24)&255);
fn nx_store_disp(p,site,target) {
    let d=nx_disp(site,target);
    store8(p,d);store8(p+1,d>>8);store8(p+2,d>>16);store8(p+3,d>>24);
    return 0;
}

// Header and program headers have no dependency on the writer's mutable
// cursor. Keep both virtual and physical addresses equal to the file offset.
fn nx_header(p,entry,count) {
    store64(p,0x10102464c457f);store64(p+8,0);
    store64(p+16,0x1003e0003);store64(p+24,entry);
    store64(p+32,64);store64(p+40,0);
    store64(p+48,(64<<32)|(56<<48));store64(p+56,count);
    return p+64;
}
fn nx_phdr(p,kind,flags,offset,file,memory,alignment) {
    store64(p,kind|(flags<<32));store64(p+8,offset);
    store64(p+16,offset);store64(p+24,offset);
    store64(p+32,file);store64(p+40,memory);store64(p+48,alignment);
    return p+56;
}
fn nx_headers(image,entry,code_end,file_size,dynamic) {
    let rw=nx_page(code_end);
    let extent=nx_guard_address(file_size)+4096;
    let p=nx_header(image,entry,4+4*dynamic);
    if dynamic {
        p=nx_phdr(p,6,4,64,448,448,8);          // PHDR precedes LOAD
        p=nx_phdr(p,3,4,512,28,28,1);           // INTERP
    }
    p=nx_phdr(p,1,4,0,4096,4096,4096);          // immutable metadata
    p=nx_phdr(p,1,5,4096,code_end-4096,code_end-4096,4096);
    p=nx_phdr(p,1,6,rw,file_size-rw,extent-rw,4096);
    if dynamic {
        p=nx_phdr(p,2,6,rw,192,192,8);          // DYNAMIC
        p=nx_phdr(p,0x6474e552,4,rw,4096,4096,1); // GNU_RELRO
    }
    return nx_phdr(p,0x6474e551,6,0,0,0,16);    // GNU_STACK
}

// Symbol zero is undefined. The three undefined global functions use
// offsets in the 42-byte string table. The SysV hash table has one
// bucket and four chain entries followed by four alignment bytes.
fn nx_symbol(p,name,info) {
    store64(p,name|(info<<32));store64(p+8,0);store64(p+16,0);
    return p+24;
}
fn nx_symbols(p) {
    p=nx_symbol(p,0,0);
    p=nx_symbol(p,1,18);p=nx_symbol(p,8,18);p=nx_symbol(p,14,18);
    store64(p,1|(4<<32));store64(p+8,1);
    store64(p+16,2|(3<<32));store64(p+24,0);
    return p+32;
}

// ELF64 Rela entries are immutable. R_X86_64_GLOB_DAT targets the same
// three GOT slots as the indirect calls in the FFI adapters.
fn nx_rela(p,slot,symbol) {
    store64(p,slot);store64(p+8,(symbol<<32)|6);store64(p+16,0);
    return p+24;
}
fn nx_relocations(p,rw) {
    p=nx_rela(p,rw+256,1);
    p=nx_rela(p,rw+264,2);
    return nx_rela(p,rw+272,3);
}
fn nx_tag(p,tag,value) {store64(p,tag);store64(p+8,value);return p+16;}
fn nx_dynamic(p) {
    p=nx_tag(p,1,32);                           // NEEDED libc.so.6
    p=nx_tag(p,4,688);                          // HASH
    p=nx_tag(p,5,544);p=nx_tag(p,10,42);        // STRTAB, STRSZ
    p=nx_tag(p,6,592);p=nx_tag(p,11,24);        // SYMTAB, SYMENT
    p=nx_tag(p,7,720);p=nx_tag(p,8,72);p=nx_tag(p,9,24); // RELA, RELASZ, RELAENT
    p=nx_tag(p,30,8);                           // DF_BIND_NOW
    p=nx_tag(p,0x6ffffffb,0x08000001);          // DF_1_PIE | DF_1_NOW
    return nx_tag(p,0,0);
}
