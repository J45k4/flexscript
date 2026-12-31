// Whole Linux and macOS programs use the resolved native word IR. Keep
// cpu-cxx's restricted kernel ABI and its pure-function checks separate.
// Clang chooses the inlining boundary, including for recursive functions.
// Store observable words directly so floating-point tags never escape.
fn lc_function_name(f) {
    // Identifiers in Flexscript source cannot contain line breaks.
    p_text("// ");let i=0;
    while i<load64(f+8) {emit(load8(load64(f)+i));i=i+1;}
    p_text("\n");return 0;
}
fn lc_builtin(kind,first) {
    if kind==5 {p_text("fs_alloc");}
    else if kind==6 {p_text("fs_syscall");}
    else if kind==7 {p_text("fs_open");}
    else if kind==8 {p_text("fs_symbol");}
    else if kind==9 {p_text("fs_call");}
    else if kind==10 {p_text("fs_i32");}
    else if kind==11 {p_text("fs_u32");}
    else {fail("unknown Linux C++ builtin");}
    let i=0;let count=ni_arity(17,kind);p_text("(");
    while i<count {if i {p_text(",");}hp_reg(first+i);i=i+1;}
    p_text(")");return 0;
}
fn lc_instruction(op,arg) {
    if op==5 {
        hp_reg(p_acc);p_text("=fs_globals[");p_num((arg-16)/8);p_text("];\n");
    }else if op==6 {
        p_text("fs_globals[");p_num((arg-16)/8);p_text("]=");hp_reg(p_acc);p_text(";\n");
    }else if op==28 {
        hp_reg(p_acc);p_text("=(U)fs_str");p_num(ni_literal_entry(arg));p_text(";\n");
    }else if op==29 {
        hp_reg(p_acc);p_text("=(U)flex_fn");p_num(arg);p_text(";\n");
    }else {fail("unsupported Linux C++ instruction");}
    return 0;
}
fn lc_data() {
    // Strings are initialized with byte values, including embedded zeros.
    // Keep distinct writable storage unless sharing was explicitly requested.
    p_text("static U fs_globals[]={");let i=0;
    while i<global_count {p_hex(load64(vm_heap+16+i*8));p_text("ULL,");i=i+1;}
    p_text("0};\n");
    ni_literals_prepare();let pc=0;
    while pc<ni_size {
        if load64(ni_code+pc)==28 {ni_literal_entry(load64(ni_code+pc+8));}
        pc=pc+16;
    }
    i=0;
    while i<ni_literal_count {
        let entry=ni_literal_entries+i*32;let start=vm_heap+load64(entry);
        let end=start+load64(entry+8);
        p_text("static unsigned char fs_str");p_num(i);p_text("[]={");
        while start<end {p_num(load8(start));p_text(",");start=start+1;}
        p_text("};\n");i=i+1;
    }
    return 0;
}
fn lc_finish() {
    vm_mode=0;ni_code=output;ni_size=output_size;
    ni_entries=alloc(function_count*8);ni_live=alloc(function_count*8);
    if ni_entries<0 || ni_live<0 {fail("cannot allocate Linux C++ function table");}
    let i=0;
    while i<function_count {
        store64(ni_entries+i*8,load64(functions+i*32+16));i=i+1;
    }
    ni_reachable();p_code=ni_code;p_size=ni_size;
    output=alloc(output_limit);output_size=0;
    if output<0 {fail("cannot allocate Linux C++ output");}
    cc_builtins();lc_builtins();lc_data();
    i=0;while i<function_count {if load64(ni_live+i*8) {cc_signature(i);p_text(";\n");}i=i+1;}
    i=0;while i<function_count {if load64(ni_live+i*8) {cc_function(i);}i=i+1;}
    let main=find(functions,function_count,"main",4);
    p_text("int main(int argc,char **argv){");
    if program_os==PLATFORM_LINUX {p_text("_mm_setcsr(0x1f80);");}
    p_text("return (int)flex_fn");p_num(main);p_text("(");
    if load64(functions+main*32+24) {p_text("argc,(U)argv");}
    p_text(");}\n");return 0;
}

fn lc_builtins() {
    if program_os==PLATFORM_LINUX {
        p_text("#ifndef __linux__\n");
        p_text("#error linux-cxx requires Linux\n");
        p_text("#endif\n");
    }
    p_text("#ifdef __FAST_MATH__\n");
    p_text("#error Flexscript requires strict floating-point operations\n");
    p_text("#endif\n");
    p_text("#include <dlfcn.h>\n");
    p_text("using U = uint64_t;\n");
    p_text("\n");
    if program_os==PLATFORM_MACOS {p_text("#include \"platform/macos/runtime.hpp\"\n");}
    else {lc_linux_abi();}
    p_text("static inline U fs_i32(U f,U a,U b,U c,U d,U e,U g){\n");
    p_text("  return U(int64_t(int32_t(fs_call(f,a,b,c,d,e,g))));\n");
    p_text("}\n");
    p_text("static inline U fs_u32(U f,U a,U b,U c,U d,U e,U g){\n");
    p_text("  return uint32_t(fs_call(f,a,b,c,d,e,g));\n");
    p_text("}\n");
    p_text("static inline U cc_op126(U p){__builtin_prefetch((const void*)p);return 0;}\n");
    p_text("static inline U cc_op127(U f,U a){");
    if program_os==PLATFORM_MACOS {
        // machine.call1 invokes x86-64 code. The SDK's signed FFI trampoline
        // is the only portable entry passed through this lowering on ARM64.
        p_text("\n#if defined(__aarch64__)\n  if(f!=U(fs_words))return 0;\n#endif\n");
    }
    p_text("return fs_call(f,a,0,0,0,0,0);}\n");
    return lc_atomics();
}
fn lc_linux_abi() {
    p_text("// Use the Linux syscall ABI directly. Flexscript observes negative errno,\n");
    p_text("// including for failed allocation, and can call the kernel without libc TLS.\n");
    p_text("static inline U fs_syscall(U nr,U a,U b,U c,U d,U e,U f){\n");
    p_text("  register U x asm(\"r10\") = d;\n");
    p_text("  register U y asm(\"r8\") = e;\n");
    p_text("  register U z asm(\"r9\") = f;\n");
    p_text("  asm volatile(\"syscall\" : \"+a\"(nr) : \"D\"(a),\"S\"(b),\"d\"(c),\"r\"(x),\"r\"(y),\"r\"(z)\n");
    p_text("               : \"rcx\",\"r11\",\"cc\",\"memory\");\n");
    p_text("  return nr;\n");
    p_text("}\n");
    p_text("// Prefault medium anonymous arenas in one syscall. Large reservations\n");
    p_text("// and very small allocations retain ordinary demand paging.\n");
    p_text("static inline U fs_alloc(U size){\n");
    p_text("  U flags=34; // MAP_PRIVATE | MAP_ANONYMOUS\n");
    p_text("  if(size>=65536 && size<=1048576) flags|=0x8000; // MAP_POPULATE\n");
    p_text("  return fs_syscall(9,0,size,3,flags,~U(0),0);\n");
    p_text("}\n");
    p_text("static inline U fs_open(U name){return U(dlopen((const char*)name,RTLD_NOW));}\n");
    p_text("static inline U fs_symbol(U lib,U name){return U(dlsym((void*)lib,(const char*)name));}\n");
    p_text("\n");
    p_text("// Pass raw words through the SysV ABI without invoking a C++ function\n");
    p_text("// through a mismatched prototype. The seventh word is on the stack.\n");
    p_text("// Leave the caller's return address in place for the tail jump.\n");
    p_text("extern \"C\" U fs_call(U,U,U,U,U,U,U);\n");
    p_text("asm(\".text\\n\"\n");
    p_text("    \".hidden fs_call\\n.type fs_call,@function\\nfs_call:\\n\"\n");
    p_text("    \"mov %rdi,%r10\\nmov %rsi,%rdi\\nmov %rdx,%rsi\\nmov %rcx,%rdx\\n\"\n");
    p_text("    \"mov %r8,%rcx\\nmov %r9,%r8\\nmov 8(%rsp),%r9\\nxor %eax,%eax\\njmp *%r10\\n\"\n");
    p_text("    \".size fs_call,.-fs_call\\n\");\n");
    p_text("static inline U cc_op128(){return 1;}\n");
    p_text("\n");
    p_text("// Match nt_clone. A child runs on the provided stack and exits via SYS_exit.\n");
    p_text("// The kernel sets and clears the TID at offset 16 of the launch record.\n");
    p_text("extern \"C\" U cc_op129(U,U);\n");
    p_text("asm(\".text\\n\"\n");
    p_text("    \".hidden cc_op129\\n.type cc_op129,@function\\ncc_op129:\\n\"\n");
    p_text("    \"sub $16,%rsi\\nmov %rdi,(%rsi)\\nlea 16(%rdi),%rdx\\nmov %rdx,%r10\\n\"\n");
    p_text("    \"xor %r8d,%r8d\\nmov $0x350f00,%edi\\nmov $56,%eax\\nsyscall\\n\"\n");
    p_text("    \"test %rax,%rax\\njnz 1f\\nxor %ebp,%ebp\\nmov (%rsp),%rax\\n\"\n");
    p_text("    \"mov 8(%rax),%rdi\\nxor %esi,%esi\\nxor %edx,%edx\\nxor %ecx,%ecx\\n\"\n");
    p_text("    \"xor %r8d,%r8d\\nxor %r9d,%r9d\\ncall *(%rax)\\nmov (%rsp),%rcx\\n\"\n");
    p_text("    \"mov %rax,24(%rcx)\\nmov $60,%eax\\nxor %edi,%edi\\nsyscall\\nud2\\n1: ret\\n\"\n");
    p_text("    \".size cc_op129,.-cc_op129\\n\");\n");
    return 0;
}
fn lc_atomics() {
    p_text("static inline U cc_op130(U p){return __atomic_load_n((uint32_t*)p,__ATOMIC_SEQ_CST);}\n");
    p_text("static inline U cc_op131(U p){return __atomic_load_n((U*)p,__ATOMIC_SEQ_CST);}\n");
    p_text("static inline U cc_op132(U p,U x){return __atomic_exchange_n((uint32_t*)p,uint32_t(x),__ATOMIC_SEQ_CST);}\n");
    p_text("static inline U cc_op133(U p,U x){return __atomic_exchange_n((U*)p,x,__ATOMIC_SEQ_CST);}\n");
    p_text("template<typename T> static inline U fs_compare(T* p,T old,T value){\n");
    p_text("  __atomic_compare_exchange_n(p,&old,value,false,__ATOMIC_SEQ_CST,__ATOMIC_SEQ_CST);\n");
    p_text("  return old;\n");
    p_text("}\n");
    p_text("static inline U cc_op134(U p,U a,U b){return fs_compare((uint32_t*)p,uint32_t(a),uint32_t(b));}\n");
    p_text("static inline U cc_op135(U p,U a,U b){return fs_compare((U*)p,a,b);}\n");
    p_text("static inline U cc_op136(U p,U x){return __atomic_fetch_add((uint32_t*)p,uint32_t(x),__ATOMIC_SEQ_CST);}\n");
    p_text("static inline U cc_op137(U p,U x){return __atomic_fetch_add((U*)p,x,__ATOMIC_SEQ_CST);}\n");
    return 0;
}
