// Use the same functions as the release compiler without importing the
// entire compiler's unrelated proof roots. A changed delimiter is an error.
// The selected paths keep their executable statements. See nt_writer for
// the loop annotations and the excluded negative patch handle.
fn nt_slice(source,first,after) {
    let start=h_find(source,first);
    t_assert(start>=0,h_cat("missing production definition ",first));
    let end=h_find(source+start,after);
    t_assert(end>0,h_cat("missing production delimiter ",after));
    return h_slice(source+start,end);
}

fn nt_include(buf,file) {
    h_text(buf,"import \"");h_text(buf,h_absolute(file));h_text(buf,"\";\n");
}

fn nt_writer(source,patching) {
    let body=0;
    let buf=h_buffer();
    if patching {
        body=h_cat(nt_slice(source,"fn patch32(at, value)","\n}\n"),"\n}\n");
        // Exclude the recursive replay path. The patch32 contract requires
        // the nonnegative site of the near jump and forbids this effect.
        let replay="return native_branch_patch(at,at+4+value);";
        t_assert(h_has(body,replay),"missing branch replay path");
        body=h_replace(body,replay,"return ns_outside();");
    }else {
        body=nt_slice(source,"fn emit32(value)","fn emit64(value)");
        h_text(buf,"    invariant output_size==5+i;\n");
    }
    let loop="    while i < 4 {";
    t_assert(h_has(body,loop),"missing production 32-bit writer loop");
    h_text(buf,"    invariant i>=0 && i<=4;\n");
    h_text(buf,"    invariant i<1 || load8(4101)==(value&255);\n");
    h_text(buf,"    invariant i<2 || load8(4102)==((value>>8)&255);\n");
    h_text(buf,"    invariant i<3 || load8(4103)==((value>>16)&255);\n");
    h_text(buf,"    invariant i<4 || load8(4104)==((value>>24)&255);\n");
    h_text(buf,"    decreases 4-i;\n");
    return h_replace(body,loop,h_cat(h_data(buf),loop));
}

fn nt_operand_source() {
    let buf=h_buffer();
    nt_include(buf,"compiler/program-state.flex");
    nt_include(buf,"compiler/native-branches.flex");
    nt_include(buf,"compiler/proofs/native-semantics/memory.flex");
    let source=h_read("compiler/main.flex");
    let x86=h_read("compiler/backends/x86-code.flex");
    let ops=h_read("compiler/native-operands.flex");
    let profile=h_read("compiler/proofs/native-semantics/operands.flex");
    profile=h_replace(profile,"fn emit32(value) {return ns_outside();}",nt_writer(source,0));
    profile=h_replace(profile,"fn patch32(at,value) {return ns_outside();}",nt_writer(source,1));
    let functions=h_find(profile,"fn ns_outside()");
    t_assert(functions>0,"missing native operand proof boundary");
    h_append(buf,profile,functions);
    h_text(buf,nt_slice(ops,"global no_stack = ","fn no_rex("));
    // Keep emit and the x86 globals. Model the fatal diagnostic as a
    // sticky error, so the solver must prove the short displacement guard
    // never fails. Diagnostics themselves use unsupported host syscalls.
    let emitter=h_read("compiler/x86-emission.flex");
    let start=h_find(emitter,"global output_limit = ");
    t_assert(start>0,"missing x86 emission globals");
    h_text(buf,emitter+start);
    h_text(buf,nt_slice(h_read("compiler/native-layout.flex"),"fn nx_slot(","fn nx_frame_bytes("));
    h_text(buf,nt_slice(x86,"fn native_rbp(","fn native_reg_pushes("));
    h_text(buf,nt_slice(ops,"fn no_rex(","fn no_arguments("));
    h_text(buf,nt_slice(x86,"fn jump(opcode)","fn patch_jump("));
    h_text(buf,nt_slice(x86,"fn test_rax()","fn immediate("));
    h_text(buf,nt_slice(x86,"fn condition_jump(truth,discard)","fn binary(op)"));
    h_text(buf,profile+functions);
    return h_data(buf);
}

fn nt_projection_fault(source,before,after,root,label) {
    let mark=h_mark();
    t_assert(h_has(source,before),h_cat("missing production instruction for ",label));
    t_program(h_replace(source,before,after));
    let out=tn_verify_image(t_fixture,1);
    t_assert(h_has(out,h_cat3("COUNTEREXAMPLE: postcondition in ",root," at ")) &&
        h_has(out,h_cat("concrete replay: call ",root)) && h_has(out,"Verified roots: 7/8;"),out);
    h_print(1,h_cat3("  replayed ",label,"\n"));
    h_reset(mark);
}

fn nt_operands() {
    let mark=h_mark();
    let source=nt_operand_source();
    t_program(source);
    let out=tn_verify_image(t_fixture,0);
    t_assert(h_has(out,"Verified roots: 8/8;") && !h_has(out,"ns_outside"),out);
    let names=h_args("ns_ir_nested","ns_ir_extended_boolean","ns_ir_arithmetic","ns_ir_signed_branch",
        "ns_ir_spilled","ns_ir_near_branch");
    h_add(names,"emit32");h_add(names,"patch32");
    let i=0;
    while i<h_count(names) {
        t_assert(h_has(out,h_cat3("RESULT ",h_at(names,i),"\nPROVED:")),out);i=i+1;
    }
    t_assert(h_has(out,"no_push no_pop") && h_has(out,"no_alu") && h_has(out,"condition_jump") &&
        h_has(out,"native_branch_emit native_branch_patch") && h_has(out,"ns_execute ns_step") &&
        h_has(out,"nx_slot native_rbp") && h_has(out,"no_spill no_push") && h_has(out,"emit32 patch32") &&
        h_has(out,"termination by checked loop measures and checked calls"),out);
    h_print(1,"Verified register composition, spills, SETcc in R11B and signed short and near branches\n");
    nt_projection_fault(source,"no_0f(182, 0, reg, reg);","no_0f(182, 0, 0, reg);",
        "ns_ir_extended_boolean","wrong production MOVZX destination");
    nt_projection_fault(source,"return native_rbp(139, reg, no_spill_offset(value));",
        "return native_rbp(139, reg, no_spill_offset(0));","ns_ir_spilled","wrong production spill reload");
    h_reset(mark);
}
