// Execute the production guard emitters against a bounded model of the
// successful byte writer. Each reference is resolved immediately using
// the same displacement writer as the final link pass. The model covers
// the emitted x86 instruction fields, with symbolic Linux syscall results.
import "../native-guard.flex";

global output_size=0;
global baremetal_target=0;
global nx_failure=0;
global nx_entry=0;
global elf_guard=0;
global elf_bad_ref=0;

fn emit(b) {store8(output_size,b);output_size=output_size+1;return 0;}
fn emit32(n) {emit(n);emit(n>>8);emit(n>>16);emit(n>>24);return 0;}
fn nx_ref(symbol) {
    if symbol!= -1 {elf_bad_ref=1;}
    nx_store_disp(output_size,output_size,elf_guard);
    output_size=output_size+4;
    return 0;
}
requires readable_bytes(p,4);
reads bytes(p,4);
pure;
fn elf_u32(p) {
    return load8(p)|(load8(p+1)<<8)|(load8(p+2)<<16)|(load8(p+3)<<24);
}
requires readable_bytes(p,4);
reads bytes(p,4);
pure;
fn elf_rip(p) {return p+4+((elf_u32(p)<<32)>>32);}

// Model 0F 84 (JE) and 0F 85 (JNE) after a comparison. Unexpected
// opcodes produce an invalid PC, so they cannot prove either outcome.
fn elf_branch(p,equal) {
    if load8(p)!=15 {return -1;}
    let op=load8(p+1);
    if op!=132 && op!=133 {return -1;}
    if (op==132)==equal {return elf_rip(p+2);}
    return p+6;
}

requires writable_bytes(4096,93);
requires page>=8192 && page<=268435456 && !(page&4095);
modifies output_size,baremetal_target,nx_failure,nx_entry,elf_guard,elf_bad_ref,bytes(4096,93);
ensures output_size==4189 && nx_failure==4096 && nx_entry==4110 && !elf_bad_ref;
ensures (result==4096+29)==(n== -4);
ensures (result==4096+93)==(n==8 && word!=0 && seal==0);
ensures (result==4096)==(n!= -4 && (n!=8 || !word || seal!=0));
fn elf_prove_guard_start(page,n,word,seal) {
    let p=4096;
    output_size=p;baremetal_target=0;elf_guard=page;elf_bad_ref=0;
    nx_start();
    // exit_group(127), then UD2. Preserve rtld_fini in rdx across startup.
    assert load8(p)==191 && elf_u32(p+1)==127 && load8(p+5)==184 && elf_u32(p+6)==231;
    assert elf_u32(p+10)==0x0b0f050f && load8(p+14)==82 && load8(p+92)==90;
    // LEA rdi,[rip+disp32], mov esi,8, xor edx,edx, getrandom.
    assert (elf_u32(p+15)&0xffffff)==0x3d8d48 && elf_rip(p+18)==page;
    assert load8(p+22)==190 && elf_u32(p+23)==8 && load8(p+27)==49 && load8(p+28)==210;
    assert load8(p+29)==184 && elf_u32(p+30)==318 && load8(p+34)==15 && load8(p+35)==5;
    // Compare rax with -EINTR and 8, then the saved word with zero.
    assert elf_u32(p+36)==0xfcf88348 && elf_u32(p+46)==0x08f88348 && elf_u32(p+56)==0x003f8348;
    // mprotect(rdi,4096,PROT_READ), followed by test rax,rax.
    assert load8(p+66)==190 && elf_u32(p+67)==4096 && load8(p+71)==186 && elf_u32(p+72)==1;
    assert load8(p+76)==184 && elf_u32(p+77)==10 && load8(p+81)==15 && load8(p+82)==5;
    assert (elf_u32(p+83)&0xffffff)==0xc08548;
    let next=elf_branch(p+40,n== -4);
    if next!=p+46 {return next;}
    next=elf_branch(p+50,n==8);
    if next!=p+56 {return next;}
    next=elf_branch(p+60,word==0);
    if next!=p+66 {return next;}
    next=elf_branch(p+86,seal==0);
    if next!=p+92 {return next;}
    return p+93;
}

requires writable_bytes(8192,29);
requires page>=12288 && page<=268435456 && !(page&4095);
modifies output_size,baremetal_target,nx_failure,elf_guard,elf_bad_ref,bytes(8192,29);
ensures output_size==8192+29 && !elf_bad_ref;
ensures (result==4096)==(saved!=guard);
ensures (result==8192+27)==(saved==guard);
fn elf_prove_guard_return(page,saved,guard) {
    let p=8192;
    output_size=p;baremetal_target=0;nx_failure=4096;elf_guard=page;elf_bad_ref=0;
    nx_prologue();nx_return();
    // Establish rbp, push [rip+guard], reload [rbp-8] and compare
    // against the same RIP-relative word before allowing LEAVE and RET.
    assert elf_u32(p)==0xe5894855 && load8(p+4)==255 && load8(p+5)==53 && elf_rip(p+6)==page;
    assert elf_u32(p+10)==0xf84d8b48 && (elf_u32(p+14)&0xffffff)==0x0d3b48;
    assert elf_rip(p+17)==page && load8(p+27)==201 && load8(p+28)==195;
    return elf_branch(p+21,saved==guard);
}
