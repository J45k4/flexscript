// Flexscript functions use the same word stack on every x64 target.
// The selected foreign ABI owns register assignment, stack probes,
// outgoing home space, native callbacks and short/long FFI calls.
import "../program-target.flex";

global win_words_address=0;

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
    if program_abi==ABI_WIN64 {win_ffi(kind);return at;}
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
fn x64_abi_start() {
    if program_abi!=ABI_WIN64 {return 0;}
    // The runtime must still be able to call Win32 when an application
    // defines its own function named ffi_open, ffi_call, etc.
    let kind=0;
    while kind<5 {
        store64(ffi_entries+kind*8,output_size);
        win_ffi(kind);kind=kind+1;
    }
    // The SDK's long-call adapter takes a descriptor via native_call1.
    // Place it in the RX section instead of generating code at run time.
    win_words_address=output_size;
    bm_hex("49 89 CA 48 83 EC 68"); // r10=rcx, align and reserve 32+64 bytes
    let i=4;
    while i<12 {
        bm_hex("49 8B 42");emit(8+i*8);  // rax = descriptor[i+1]
        bm_hex("48 89 44 24");emit(i*8); // stack slots after shadow space
        i=i+1;
    }
    bm_hex("49 8B 4A 08 49 8B 52 10 4D 8B 42 18 4D 8B 4A 20");
    bm_hex("41 FF 12 48 83 C4 68 C3");
    return 0;
}
fn x64_foreign_call(kind) {
    if program_abi!=ABI_WIN64 {
        let name="ffi_open";
        if kind==8 {name="ffi_symbol";}else if kind==9 {name="ffi_call";}
        else if kind==10 {name="ffi_call_i32";}else if kind==11 {name="ffi_call_u32";}
        return x64_call(name,length(name),ni_arity(17,kind));
    }
    let target=load64(ffi_entries+(kind-7)*8);
    native_temp_epoch=native_temp_epoch+1;native_reg_spill(1);
    emit(232);emit32(nx_disp(output_size,target));
    native_stack_drop(ni_arity(17,kind)*8);native_reg_spill(0);
    return 0;
}
fn x64_abi_probe(bytes) {
    if program_abi!=ABI_WIN64 {return 0;}
    // Touch every intervening stack page before a large frame can jump
    // over the Windows guard page. The final replay knows the exact size.
    let distance=4096;
    while distance<=bytes {
        bm_hex("F6 84 24");emit32(-distance);emit(0);
        distance=distance+4096;
    }
    return 0;
}
fn win_ffi(kind) {
    nx_prologue();
    bm_hex("48 83 E4 F0 48 83 EC 40");
    if kind==0 {ffi_argument(1,16);win_api(1);} // LoadLibraryA
    else if kind==1 {ffi_argument(1,24);ffi_argument(2,16);win_api(2);} // GetProcAddress
    else {
        // RCX, RDX, R8, R9, then two words above the 32-byte home area.
        // Zero optional tail arguments for CreateFileW and WideCharToMultiByte.
        ffi_argument(1,56);ffi_argument(2,48);ffi_argument(8,40);ffi_argument(9,32);
        bm_hex("48 8B 45 18 48 89 44 24 20 48 8B 45 10 48 89 44 24 28");
        bm_hex("31 C0 48 89 44 24 30 48 89 44 24 38 FF 55 40");
        if kind==3 {bm_hex("48 98");}
        if kind==4 {bm_hex("89 C0");}
    }
    nx_return();return 0;
}
fn x64_abi_words() {
    bm_hex("48 8D 05");emit32(nx_disp(output_size,win_words_address));return 0;
}
fn x64_abi_call1() {
    if program_abi==ABI_WIN64 {
        // Pop the argument into RCX and provide 32 bytes of home space.
        bm_hex("59 58 55 48 89 E5 48 83 E4 F0 48 83 EC 20 FF D0 C9");return 0;
    }
    // Caller spills volatile locals before entering this operation. The
    // machine function follows System V, including preserving RBP.
    lowering_bytes("5f58554889e54883e4f0ffd04889ec5d");return 0;
}
// A six-word callback into a Flexscript function. Push the C arguments in
// source order for Flexscript's stack ABI.
fn parse_native_callback() {
    if vm_mode && !native_ir_target && !tx_recording && !(arm64_target && nm_checked) {
        fail("native_callback requires native x86-64 code or checked Linux ARM64");
    }
    expect(40);if token!=256 {fail("native_callback expects a function name");}
    let name=source+token_start;let size=token_size;next();expect(41);
    if call_count>=source_call_capacity {fail("too many calls");}
    if vm_mode {
        // Native-only address producer. Semantic transforms may inspect this
        // instruction in a source snapshot; it is never a callable VM pointer.
        // The ordinary native resolver validates the six-word target.
        let site=calls+call_count*32;store64(site,name);store64(site+8,size);
        store64(site+16,vm_emit(29,0)+8);store64(site+24,6);call_count=call_count+1;return 0;
    }
    return native_callback_address(name,size);
}
fn native_callback_address(name,size) {
    if call_count>=source_call_capacity {fail("too many calls");}
    if nm_checked {return nm_callback(name,size);}
    let skip=jump(233);let address=output_size;
    nx_prologue();
    if program_abi==ABI_WIN64 {
        // RDI and RSI are nonvolatile on Win64. The final two arguments
        // follow the caller's 32-byte home space at rbp+48 and rbp+56.
        bm_hex("57 56 51 52 41 50 41 51 FF 75 30 FF 75 38 E8");
    }else {bm_hex("57 56 52 51 41 50 41 51 E8");}
    let site=calls+call_count*32;store64(site,name);store64(site+8,size);
    store64(site+16,output_size);store64(site+24,6);call_count=call_count+1;emit32(0);
    // This trampoline has its own frame, independent of the enclosing
    // function's register allocation and saved-register epilogue.
    if program_abi==ABI_WIN64 {bm_hex("48 83 C4 30 5E 5F");}
    nx_return();patch_jump(skip);bm_hex("48 8D 05");emit32(address-output_size-4);return 0;
}
