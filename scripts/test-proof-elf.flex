// A rejected edit must produce a concrete witness at the intended proof
// root. A parse error, timeout or unresolved solver query cannot pass.
// Only the verifier reads these disposable copies. Never execute them.
import "lib/native-harness.flex";
import "../compiler/native-relocate.flex";

// Exercise the real record loop with both endpoint operands and sentinel
// words around the code. A rejected record must leave its destination alone.
fn pe_records() {
    let code=h_take(32)+8;
    let refs=h_take(24);
    let i= -8;
    while i<24 {store64(code+i,-1);i=i+8;}
    t_assert(nx_grow_capacity(0,16384)==4096 && !nx_grow_capacity(0,16383),"first relocation table");
    t_assert(nx_grow_capacity(33554432,268435456)==67108864 && !nx_grow_capacity(67108864,268435456),
        "maximum relocation table");
    t_assert(!nx_grow_capacity(0x7fffffffffffffff,268435456) && !nx_grow_capacity(-1,268435456),
        "invalid relocation capacity");
    t_assert(nx_patch_records(code,16,8192,8200,0,0,0),"empty relocation table");
    store64(refs+16,42);
    let count=nx_put_record(refs,2,0,4096,7);
    count=nx_put_record(refs,2,count,4108,-1);
    t_assert(count==2 && load64(refs+16)==42,"record insertion overflow");
    t_assert(nx_patch_records(code,16,8192,8200,0,refs,2),"valid endpoint operands");
    t_assert((load64(code)&0xffffffff)+4100==8199 && (load64(code+12)&0xffffffff)+4112==12288,
        "data or guard displacement");
    t_assert(load64(code-8)== -1 && load64(code+4)== -1 && load64(code+16)== -1,"patch escaped operand");
    i=0;
    while i<3 {store64(refs+i*8,nx_record(4096+i*4,-2-i));i=i+1;}
    t_assert(nx_patch_records(code,16,12288,12296,1,refs,3),"dynamic relocation table");
    i=0;
    while i<3 {
        t_assert((load64(code+i*4)&0xffffffff)+4100+i*4==8192+256+i*8,"wrong GOT slot");
        i=i+1;
    }
    let invalid=h_args(nx_record(4095,0),nx_record(4109,0),nx_record(4096,8),
        nx_record(4096,-2),nx_record(4096,-5),nx_record(4096,0x7fffffff));
    let first=load64(code);let second=load64(code+8);
    i=0;
    while i<h_count(invalid) {
        store64(refs,h_at(invalid,i));
        t_assert(!nx_patch_records(code,16,8192,8200,0,refs,1),"accepted invalid relocation");
        t_assert(load64(code-8)== -1 && load64(code)==first && load64(code+8)==second &&
            load64(code+16)== -1,"rejected operand was patched");
        i=i+1;
    }
    return 0;
}

fn pe_verify(file,status) {
    let args=h_args(t_compiler,"verify",file,"--no-trusted","--defer-memory-aliases","--circuit-gates=524287");
    h_add(args,"--circuit-words=131072");
    let p=h_run(args);
    let out=h_out(p);
    if h_status(p)!=status {h_print(2,out);}
    h_check(p,status,0);
    t_assert(h_has(out,"trusted external assumptions: none"),out);
    return out;
}

// Keep the checked entry points in the gate. A smaller import closure
// could otherwise return success after losing an entire category of proofs.
fn pe_roots() {
    let mark=h_mark();
    let out=pe_verify("compiler/proofs/all.flex",0);
    h_print(1,out);
    t_assert(h_has(out,"Verified roots: 53/53;"),"unexpected ELF proof count");
    let names=h_args("elf_prove_biased_pages","elf_prove_relocation","elf_prove_resolution",
        "nx_patch_records","elf_prove_static_headers","elf_prove_dynamic_headers");
    h_add(names,"elf_prove_guard_start");h_add(names,"elf_prove_guard_return");
    h_add(names,"elf_prove_load_geometry");h_add(names,"elf_prove_load_decision");
    h_add(names,"nv_check_loads");
    let i=0;
    while i<h_count(names) {
        let name=h_at(names,i);
        t_assert(h_has(out,h_cat3("RESULT ",name,"\nPROVED:")),h_cat("missing checked root ",name));
        i=i+1;
    }
    h_reset(mark);
    return 0;
}

fn pe_change(profile,module,before,after,root) {
    let mark=h_mark();
    let source=h_read(h_join("compiler",module));
    t_assert(h_has(source,before),h_cat("missing test site in ",module));
    let path=h_join(t_work,module);
    h_save(path,h_replace(source,before,after));
    // Keep the original proofs intact with their imports beside the copies.
    h_save(t_fixture,h_replace(h_read(h_join("compiler/proofs",profile)),"../native-","native-"));
    let out=pe_verify(t_fixture,1);
    h_save(path,source);
    t_assert(h_has(out,h_cat3("COUNTEREXAMPLE: assertion in ",root," at ")) ||
        h_has(out,h_cat3("COUNTEREXAMPLE: postcondition in ",root," at ")),out);
    t_assert(h_has(out,h_cat("concrete replay: call ",root)) && !h_has(out,"did not reproduce"),out);
    h_print(1,h_cat3("Replayed ",root,"\n"));
    h_reset(mark);
    return 0;
}

fn suite(compiler) {
    tn_init(compiler);
    pe_records();
    let timeout=h_timeout;h_timeout=900000;
    // As in the VM suite, allow slower hosts extra wall time per verifier
    // process without changing the solver budget or accepting partial results.
    let runner_timeout=h_getenv("FLEXSCRIPT_PROOF_TIMEOUT_MS");
    if runner_timeout {
        let milliseconds=h_number(runner_timeout);
        if h_timeout<milliseconds {h_timeout=milliseconds;}
    }
    pe_roots();
    let layout="native-layout.flex";
    let guard="native-guard.flex";
    let records="native-relocate.flex";
    let headers="native-headers.flex";
    let proof="native-elf.flex";
    h_save(h_join(t_work,layout),h_read(h_join("compiler",layout)));
    h_save(h_join(t_work,guard),h_read(h_join("compiler",guard)));
    h_save(h_join(t_work,records),h_read(h_join("compiler",records)));
    h_save(h_join(t_work,"native-validate.flex"),h_read("compiler/native-validate.flex"));
    h_save(h_join(t_work,"program-headers.flex"),h_read("compiler/proofs/program-headers.flex"));
    pe_change(headers,layout,"nx_phdr(p,1,5,4096,","nx_phdr(p,1,7,4096,","elf_prove_static_headers");
    pe_change(headers,layout,"0x6474e551,6,0","0x6474e551,7,0","elf_prove_dynamic_headers");
    pe_change(headers,layout,"0x6474e552,4,rw,4096,4096","0x6474e552,4,rw,2048,2048","elf_prove_dynamic_headers");
    pe_change(headers,layout,"nx_rela(p,rw+264,2)","nx_rela(p,rw+272,2)","elf_prove_loader_targets");
    pe_change(headers,layout,"nx_tag(p,30,8)","nx_tag(p,30,0)","elf_prove_binding");
    pe_change(headers,layout,"store64(p+8,1);","store64(p+8,2);","elf_prove_import_symbols");
    pe_change(proof,layout,"(n+4095)&(-4096)","(n+2047)&(-4096)","elf_prove_page");
    pe_change("elf-validator.flex","native-validate.flex","((data+4095)&-4096)+4096",
        "((data+4095)&-4096)+8192","elf_prove_load_geometry");
    // A one-page text segment is legal. Rejecting it would satisfy checks
    // that only constrain images the reader already accepts.
    pe_change("elf-validator.flex","native-validate.flex","if !rw {return 0;}",
        "if !rw || rw==8192 {return 0;}","elf_prove_load_decision");
    pe_change(proof,layout,"index+2","index+1","elf_prove_slot");
    pe_change(proof,layout,"site<=code_end-4","site<=code_end-3","elf_prove_site");
    pe_change(proof,layout,"let d=nx_disp(site,target);","let d=nx_disp(site,target)+1;","nx_store_disp");
    pe_change("relocation-records.flex",records,"next>limit/4","next>=limit/4","elf_prove_growth");
    pe_change("relocation-records.flex",records,"nx_record(site,symbol)","nx_record(site+1,symbol)","nx_put_record");
    pe_change("relocation-records.flex",records,"nx_record_symbol(record),base,size,dynamic",
        "nx_record_symbol(record),base,size,0","elf_prove_resolution");
    pe_change(guard,guard,"emit(0xC0);nx_abort_if(133)","emit(0xC0);nx_abort_if(132)","elf_prove_guard_start");
    pe_change(guard,guard,"emit(0x4D);emit(0xF8)","emit(0x4D);emit(0xF0)","elf_prove_guard_return");
    h_timeout=timeout;
    return tn_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
