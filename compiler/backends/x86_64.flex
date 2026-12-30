// Native Linux x86-64 ELF startup, call relocation and System V FFI.
// Entry dispatch also selects the shared word-IR and freestanding paths.
import "native-image.flex";
import "windows-x86_64.flex";
import "../native-guard.flex";
import "../native-safety.flex";

fn initialize_output() {
    if vm_mode {return 0;}
    if baremetal_target {return baremetal_initialize();}
    if win_target {return win_initialize();}
    nx_begin();nx_start();
    if nm_checked {nm_start();}
    // Establish round-to-nearest, gradual underflow and masked FP exceptions.
    emit(104);emit32(8064);emit(15);emit(174);emit(20);emit(36);emit(72);emit(131);emit(196);emit(8);
    emit(233);nx_dispatch=output_size;emit32(0); // dynamic startup replaces fall-through
    emit(72); emit(139); emit(4); emit(36); emit(80);
    if nm_checked {emit(255);emit(53);nx_ref(nm_argv);}
    else {emit(72); emit(141); emit(68); emit(36); emit(16); emit(80);}
    emit(232); native_main_call=output_size; emit32(0);
    emit(72); emit(131); emit(196); emit(16);
    word_io_exit();
    emit(72); emit(137); emit(199);
    emit(184); emit32(60); emit(15); emit(5);
    return 0;
}

fn resolve() {
    lowering_validate();
    if ptx_target || sass_target || hip_target || cpu_cxx_target {vm_resolve();return 0;}
    let main_index = find(functions, function_count, "main", 4);
    if main_index < 0 { fail("missing main function"); }
    let entry = functions + main_index * 32;
    let count = load64(entry + 24);
    if count != 0 && count != 2 { fail("main must take zero or two parameters"); }
    if nm_checked && vm_mode {nm_check_imports();}
    if vm_mode {vm_resolve();return 0;}
    if baremetal_target && count != 0 {fail("bare-metal main must take zero parameters");}
    patch32(native_main_call, load64(entry + 16) - native_main_call - 4);
    if nm_checked {nm_callbacks();nm_finish_literals();}
    let i = 0;
    while i < call_count {
        let site = calls + i * 32;
        let index = find(functions, function_count, load64(site), load64(site + 8));
        let target = 0;
        if index < 0 {
            target = ffi_resolve(load64(site),load64(site+8),load64(site+24));
            if !target { locate_name(load64(site)); if baremetal_target {fail("undefined function; dynamic FFI is unavailable on bare metal");}fail("undefined function"); }
        } else {
            let function = functions + index * 32;
            if load64(function + 24) != load64(site + 24) {
                locate_name(load64(site)); fail("wrong function argument count");
            }
            target=load64(function+16);
        }
        let at = load64(site + 16);
        if at>=0 && (!nm_checked || at!=nm_callback_site()) {patch32(at, target - at - 4);}
        i = i + 1;
    }
    if win_target {return win_finish();}
    if ffi_dynamic { ffi_finish(load64(entry+16)); }
    if baremetal_target {baremetal_finish();}
    else {nx_finish();}
    return 0;
}

// FFI adapters bridge Flexscript's internal stack ABI to System V AMD64.
// Named Flexscript functions take precedence, allowing a frozen bootstrap shim.
fn ffi_argument(reg,offset) {
    emit(72); if reg>=8 { store8(output+output_size-1,76); }
    emit(139); emit(133|((reg&7)<<3)); emit32(offset); return 0;
}
fn ffi_indirect(symbol) {
    emit(255);emit(21);nx_ref(-2-symbol);return 0;
}
fn ffi_resolve(name,size,count) {
    let kind=-1; let arity=7;
    if equal(name,size,"ffi_open",8) {kind=0;arity=1;}
    else if equal(name,size,"ffi_symbol",10) {kind=1;arity=2;}
    else if equal(name,size,"ffi_call",8) {kind=2;}
    else if equal(name,size,"ffi_call_i32",12) {kind=3;}
    else if equal(name,size,"ffi_call_u32",12) {kind=4;}
    if kind<0 {return 0;}
    if baremetal_target && kind<2 {return 0;}
    if nm_checked && kind<2 {fail("dynamic FFI is unavailable with checked native safety");}
    if count!=arity {locate_name(name);fail("wrong FFI argument count");}
    let cached=load64(ffi_entries+kind*8); if cached {return cached;}
    let at=output_size;store64(ffi_entries+kind*8,at);
    if nm_checked {nm_adapter(kind);return at;}
    nx_prologue();
    if kind==0 {ffi_argument(7,16);emit(190);emit32(2);ffi_dynamic=1;}
    else if kind==1 {ffi_argument(7,24);ffi_argument(6,16);ffi_dynamic=1;}
    else {
        ffi_argument(0,64);ffi_argument(7,56);ffi_argument(6,48);
        ffi_argument(2,40);ffi_argument(1,32);ffi_argument(8,24);ffi_argument(9,16);
    }
    emit(72);emit(131);emit(228);emit(240); // and rsp,-16 before C call
    if kind<2 {ffi_indirect(kind);} else {emit(255);emit(208);}
    if kind==3 {emit(72);emit(152);} // sign extend C int
    else if kind==4 {emit(137);emit(192);} // zero extend C unsigned int
    nx_return();return at;
}
fn ffi_finish(main_address) {
    // C runtime startup initializes environ, TLS and libc before calling our
    // stack-ABI main, and returns through libc for orderly library cleanup.
    let main_bridge=output_size;
    nx_prologue();emit(87);emit(86);
    emit(232);emit32(nx_disp(output_size,main_address));
    word_io_exit();
    nx_return();
    patch32(nx_dispatch,nx_disp(nx_dispatch,output_size));
    emit(49);emit(237);emit(73);emit(137);emit(209); // rbp=0, r9=rtld_fini
    emit(94);emit(72);emit(137);emit(226); // argc -> rsi, argv -> rdx
    emit(72);emit(131);emit(228);emit(240);emit(80);emit(84);
    emit(69);emit(49);emit(192);emit(49);emit(201);
    emit(72);emit(141);emit(61);emit32(nx_disp(output_size,main_bridge));
    ffi_indirect(2);emit(244);
    return 0;
}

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
