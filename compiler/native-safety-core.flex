// Linux x86-64 checked ABI. These encoders also run in the byte-level
// verification profiles. All state addressed by nx_ref is runtime-private.
import "native-layout.flex";
import "native-safety-objects.flex";

global nm_directory=0;
global nm_next=0;
global nm_depth=0;

fn nm_call(target) {emit(232);emit32(nx_disp(output_size,target));return 0;}
fn nm_jump(target) {emit(233);emit32(nx_disp(output_size,target));return 0;}
fn nm_branch(op,target) {emit(15);emit(op);emit32(nx_disp(output_size,target));return 0;}

// All three code generators place arguments on the word stack. A store
// preserves the source in RAX, including high bits for a byte store. The
// checked address returned in RSI is consumed immediately after the call.
fn nm_access_code(kind,span) {
    if kind>=3 {emit(88);}                        // pop rax
    emit(94);emit(186);                           // pop rsi; mov edx,width
    if kind==1 || kind==3 {emit32(1);}else {emit32(8);}
    nm_call(span);
    if kind==1 {emit(15);emit(182);emit(6);}      // movzx eax,byte [rsi]
    else if kind==2 {emit(72);emit(139);emit(6);}
    else if kind==3 {emit(136);emit(6);}
    else {emit(72);emit(137);emit(6);}
    return 0;
}

// Input RSI = logical address, RDX = byte count. Return RSI = translated
// address, RCX = its record. RAX and all other syscall arguments survive.
// Compare the width against a subtraction to avoid wrapping offset + width.
fn nm_span_code() {
    emit(72);emit(137);emit(241);                 // mov rcx,rsi
    emit(72);emit(193);emit(233);emit(40);        // shr rcx,40
    emit(72);emit(59);emit(13);nx_ref(nm_next);  // cmp rcx,[next]
    nx_abort_if(131);                             // jae
    emit(72);emit(193);emit(225);emit(4);         // shl rcx,4
    emit(72);emit(3);emit(13);nx_ref(nm_directory);
    emit(72);emit(131);emit(57);emit(0);          // cmp qword [rcx],0
    nx_abort_if(132);                             // je (null or retired)
    emit(68);emit(139);emit(89);emit(8);          // mov r11d,[rcx+8]
    emit(72);emit(193);emit(230);emit(24);        // shl rsi,24
    emit(72);emit(193);emit(238);emit(24);        // shr rsi,24 (low 40)
    emit(73);emit(41);emit(243);                  // sub r11,rsi
    nx_abort_if(130);                             // jb
    emit(73);emit(57);emit(211);                  // cmp r11,rdx
    nx_abort_if(130);                             // jb (unsigned width)
    emit(72);emit(3);emit(49);emit(195);          // add rsi,[rcx]; ret
    return 0;
}

// RDI = nonzero newly mapped base, RSI = length and kind. Publish the
// pointer only after both record fields have been initialized. No reuse.
fn nm_publish_code() {
    emit(72);emit(139);emit(5);nx_ref(nm_next);
    emit(72);emit(61);emit32(nm_limit());nx_abort_if(131);
    emit(72);emit(137);emit(193);                 // mov rcx,rax
    emit(72);emit(193);emit(225);emit(4);
    emit(72);emit(3);emit(13);nx_ref(nm_directory);
    emit(72);emit(137);emit(57);                  // mov [rcx],rdi
    emit(72);emit(137);emit(113);emit(8);         // mov [rcx+8],rsi
    emit(72);emit(255);emit(5);nx_ref(nm_next);  // inc qword [next]
    emit(72);emit(193);emit(224);emit(40);emit(195);
    return 0;
}

// Only the internal allocator and startup issue this syscall. The kernel
// filter independently checks all five fixed arguments. RSI holds the size.
fn nm_mmap() {
    emit(49);emit(255);emit(186);emit32(3);       // addr 0, PROT_READ|WRITE
    emit(65);emit(186);emit32(34);                // MAP_PRIVATE|MAP_ANONYMOUS
    emit(73);emit(199);emit(192);emit32(-1);      // fd -1
    emit(69);emit(49);emit(201);                  // offset 0
    emit(184);emit32(9);emit(15);emit(5);
    return 0;
}

// Keep all failure exits before the entry so each jump has a resolved
// target. A failed syscall returns its negative errno without publishing.
fn nm_alloc_code(publish) {
    let invalid=output_size;
    emit(72);emit(199);emit(192);emit32(-22);emit(195);
    let exhausted=output_size;
    emit(72);emit(199);emit(192);emit32(-12);
    let error=output_size;emit(195);
    let entry=output_size;
    emit(137);emit(240);emit(133);emit(192);     // mov eax,esi; test eax,eax
    nm_branch(132,invalid);
    emit(72);emit(57);emit(240);nm_branch(133,invalid); // cmp rax,rsi
    emit(72);emit(139);emit(5);nx_ref(nm_next);
    emit(72);emit(61);emit32(nm_limit());nm_branch(131,exhausted);
    nm_mmap();
    emit(72);emit(133);emit(192);nm_branch(136,error);nx_abort_if(132);
    emit(72);emit(137);emit(199);                 // mov rdi,rax
    emit(72);emit(15);emit(186);emit(238);emit(32); // bts rsi,32
    nm_jump(publish);
    return entry;
}

// After the common range check, accept only the full, original heap
// allocation. A kernel error is fatal. Retire the record on success.
fn nm_retire_code() {
    emit(72);emit(59);emit(49);nx_abort_if(133);  // cmp rsi,[rcx]
    emit(59);emit(81);emit(8);nx_abort_if(133);   // cmp edx,[rcx+8]
    emit(131);emit(121);emit(12);emit(1);nx_abort_if(133); // heap flag
    emit(72);emit(137);emit(247);                 // mov rdi,rsi
    emit(72);emit(137);emit(214);                 // mov rsi,rdx
    emit(81);emit(184);emit32(11);emit(15);emit(5);emit(89);
    emit(72);emit(133);emit(192);nx_abort_if(133);
    emit(72);emit(137);emit(1);emit(195);         // clear base; ret
    return 0;
}

// A 32-byte shadow record stores the frame address, the saved frame pointer
// and the return PC. Check the index before touching the record on either
// path. The SUB underflow case is rejected by the same unsigned comparison.
// Only RCX and RDX are scratch, including when a return value is in RAX.
fn nm_shadow_code(leaving) {
    emit(72);emit(139);emit(13);nx_ref(nm_depth);
    if leaving {emit(72);emit(131);emit(233);emit(1);} // sub rcx,1
    emit(72);emit(129);emit(249);emit32(nm_frames());nx_abort_if(131);
    emit(72);emit(193);emit(225);emit(5);         // shl rcx,5
    emit(72);emit(3);emit(13);nx_ref(nm_directory);
    emit(72);emit(129);emit(193);emit32(nm_limit()*16);
    if leaving {
        emit(72);emit(59);emit(41);nx_abort_if(133); // cmp rbp,[rcx]
        emit(72);emit(139);emit(85);emit(0);
        emit(72);emit(59);emit(81);emit(8);nx_abort_if(133);
        emit(72);emit(139);emit(85);emit(8);
        emit(72);emit(59);emit(81);emit(16);nx_abort_if(133);
        emit(72);emit(255);emit(13);nx_ref(nm_depth);
    }else {
        emit(72);emit(137);emit(41);             // mov [rcx],rbp
        emit(72);emit(139);emit(85);emit(0);
        emit(72);emit(137);emit(81);emit(8);
        emit(72);emit(139);emit(85);emit(8);
        emit(72);emit(137);emit(81);emit(16);
        emit(72);emit(255);emit(5);nx_ref(nm_depth);
    }
    emit(195);
    return 0;
}

// One full-word comparison and direct tail jump per address-taken function
// site. No guest word is ever used as a machine instruction address.
fn nm_callback_case(index,target) {
    emit(72);emit(61);emit32(nm_token(index));
    emit(15);emit(132);emit32(nx_disp(output_size,target));
    return 0;
}
