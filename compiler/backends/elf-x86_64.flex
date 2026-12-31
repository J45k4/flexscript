// x86-64 ELF image writer and dynamic imports.
import "native-image.flex";

// Interpreter, names, symbols, hash and relocation records fit in the
// read-only header page. The loader only writes to the first RW page.
// Its GOT and dynamic table become read-only before control reaches us.
fn ffi_metadata(rw) {
    net_copy(output+512,"/lib64/ld-linux-x86-64.so.2",28);
    net_copy(output+544,"\0dlopen\0dlsym\0__libc_start_main\0libc.so.6\0",42);
    nx_symbols(output+592);
    nx_relocations(output+720,rw);
    nx_dynamic(output+rw);
    return 0;
}

fn elf_x64_finish() {
    let code_end=output_size;
    let size=nx_file_size(code_end,nx_used,ffi_dynamic,output_limit);
    if !size {fail("native ELF exceeds output limit");}
    let base=nx_data_base(code_end,ffi_dynamic);
    if !nx_patch_records(output+4096,code_end-4096,base,size,ffi_dynamic,nx_refs,nx_count) {
        fail("invalid native data relocation");
    }
    // Replay can leave dead instructions in the output arena. Never expose
    // them as linker padding or initialized data in the executable.
    while output_size<base {emit(0);}
    net_copy(output+base,nx_data,nx_used);
    if ffi_dynamic {ffi_metadata(base-4096);}
    nx_headers(output,nx_entry,code_end,size,ffi_dynamic);
    output_size=size;
    return 0;
}
