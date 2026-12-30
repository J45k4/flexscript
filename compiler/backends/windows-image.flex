// PE32+ for x86-64 console applications. Use 4 KiB file and section
// alignment so every RVA is also a file offset. The first page of nx_data
// belongs to the loader. No writable program state shares its IAT page.
import "native-image.flex";

global pe_directory=0;
global pe_slots=0;
global pe_lookup=0;
global pe_kernel=0;
global pe_bcrypt=0;

fn pe_zero(p,n) {
    let i=0;
    while i<n {store8(p+i,0);i=i+1;}
    return 0;
}
fn pe_u16(p,n) {store8(p,n);store8(p+1,n>>8);return 0;}
fn pe_u32(p,n) {pe_u16(p,n);pe_u16(p+2,n>>16);return 0;}

// Each DLL's array ends in a null thunk. The lookup table mirrors the IAT.
fn pe_iat(index) {
    if index<0 || index>5 {fail("invalid Windows import index");}
    if index==5 {return pe_slots+48;}
    return pe_slots+index*8;
}
fn pe_import_name(index,name) {
    if nx_used&1 {nx_byte(0);}
    let hint=nx_used;
    nx_byte(0);nx_byte(0);
    nx_copy(name,length(name)+1);
    // Keep offsets relative to nx_data until code emission determines its RVA.
    store64(nx_data+pe_iat(index),hint);
    return 0;
}
fn pe_imports() {
    if nx_used!=8 {fail("Windows imports must precede program data");}
    // Two 20-byte descriptors plus the null descriptor, rounded up to 8.
    pe_directory=nx_reserve(64);
    pe_slots=nx_reserve(64);
    pe_lookup=nx_reserve(64);
    pe_zero(nx_data+pe_directory,192);
    pe_kernel=nx_copy("kernel32.dll",13);
    pe_bcrypt=nx_copy("bcrypt.dll",11);
    pe_import_name(0,"ExitProcess");
    pe_import_name(1,"LoadLibraryA");
    pe_import_name(2,"GetProcAddress");
    pe_import_name(3,"VirtualAlloc");
    pe_import_name(4,"VirtualProtect");
    pe_import_name(5,"BCryptGenRandom");
    if nx_used>4096 {fail("Windows import page overflow");}
    let padding=4096-nx_used;
    pe_zero(nx_data+nx_reserve(padding),padding);
    nx_word(0); // Keep .data nonempty even for programs without globals.
    return 0;
}
fn pe_descriptor(p,base,name,first) {
    let slot=pe_iat(first);
    pe_u32(p,base+pe_lookup+slot-pe_slots);
    pe_u32(p+12,base+name);
    pe_u32(p+16,base+slot);
    return 0;
}
fn pe_bind(base) {
    let p=output+base;
    pe_descriptor(p+pe_directory,base,pe_kernel,0);
    pe_descriptor(p+pe_directory+20,base,pe_bcrypt,5);
    let i=0;
    while i<6 {
        let slot=pe_iat(i);
        let rva=base+load64(p+slot);
        store64(p+slot,rva);
        store64(p+pe_lookup+slot-pe_slots,rva);
        i=i+1;
    }
    return 0;
}

fn pe_section(p,name,rva,memory,file,flags) {
    net_copy(p,name,length(name));
    pe_u32(p+8,memory);pe_u32(p+12,rva);
    pe_u32(p+16,file);pe_u32(p+20,rva);
    pe_u32(p+36,flags);
    return p+40;
}
fn pe_headers(code_end,base,guard) {
    let reloc=base-4096;
    let data=base+4096;
    pe_zero(output,4096);
    pe_u16(output,0x5a4d);pe_u32(output+60,128); // MZ, e_lfanew
    let coff=output+128;
    pe_u32(coff,0x4550);pe_u16(coff+4,0x8664);
    pe_u16(coff+6,4);pe_u16(coff+20,240);
    pe_u16(coff+22,0x22); // executable, large address aware
    let opt=coff+24;
    pe_u16(opt,0x20b);
    pe_u32(opt+4,reloc-4096);pe_u32(opt+8,guard-reloc);
    pe_u32(opt+16,nx_entry);pe_u32(opt+20,4096);
    store64(opt+24,0x140000000);
    pe_u32(opt+32,4096);pe_u32(opt+36,4096);
    pe_u16(opt+40,6);pe_u16(opt+48,6); // OS and subsystem versions
    pe_u32(opt+56,guard+4096);pe_u32(opt+60,4096);
    pe_u16(opt+68,3);pe_u16(opt+70,0x160); // console, high-entropy ASLR, DEP
    store64(opt+72,16777216);store64(opt+80,65536); // stack reserve and commit
    store64(opt+88,1048576);store64(opt+96,4096);   // heap reserve and commit
    pe_u32(opt+108,16);
    let dirs=opt+112;
    pe_u32(dirs+8,base+pe_directory);pe_u32(dirs+12,60);
    pe_u32(dirs+40,reloc);pe_u32(dirs+44,12);
    pe_u32(dirs+96,base+pe_slots);pe_u32(dirs+100,64);
    let p=opt+240;
    p=pe_section(p,".text",4096,code_end-4096,reloc-4096,0x60000020);
    p=pe_section(p,".reloc",reloc,12,4096,0x42000040);
    p=pe_section(p,".idata",base,4096,4096,0x40000040);
    pe_section(p,".data",data,guard+4096-data,guard-data,0xc0000040);
    // All code uses RIP-relative addresses. A relocation block with two
    // IMAGE_REL_BASED_ABSOLUTE padding entries permits rebasing without fixes.
    pe_u32(output+reloc,4096);pe_u32(output+reloc+4,12);
    return 0;
}

fn pe_finish() {
    let code_end=output_size;
    // Use the shared linker's extra page for .reloc. There are no ELF GOT
    // symbols. The guard follows the page-rounded contents of nx_data.
    let size=nx_file_size(code_end,nx_used,1,output_limit);
    if !size || nx_used<4104 || nx_entry<4096 || nx_entry>=code_end {
        fail("invalid or oversized Windows image");
    }
    let base=nx_data_base(code_end,1);
    let guard=nx_guard_address(size);
    if guard>output_limit {fail("Windows image exceeds output limit");}
    if !nx_patch_records(output+4096,code_end-4096,base,size,0,nx_refs,nx_count) {
        fail("invalid Windows data relocation");
    }
    pe_zero(output+code_end,base-code_end);
    net_copy(output+base,nx_data,nx_used);
    pe_zero(output+size,guard-size);
    pe_bind(base);
    pe_headers(code_end,base,guard);
    output_size=guard;
    return 0;
}
