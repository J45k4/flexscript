// Verify the production checked ABI. Negative controls change disposable
// copies of the byte encoders. Only the source verifier reads these copies.
import "lib/native-proofs.flex";

fn sp_roots() {
    let mark=h_mark();
    let out=tn_verify("compiler/proofs/native-safety.flex",0);
    h_print(1,out);
    let roots=h_args("sf_load8","sf_load64","sf_store8","sf_store64","sf_handle","sf_nonreuse");
    h_add(roots,"sf_span");h_add(roots,"sf_end_bound");h_add(roots,"sf_translation");
    h_add(roots,"sf_allocate");h_add(roots,"sf_publish");h_add(roots,"sf_retire");
    h_add(roots,"sf_alias");h_add(roots,"sf_interior");h_add(roots,"sf_recycle");
    h_add(roots,"sf_frame_offset");h_add(roots,"sf_enter");h_add(roots,"sf_leave");
    h_add(roots,"sf_dispatch");h_add(roots,"nx_store_disp");
    h_add(roots,"sf_fd");h_add(roots,"sf_fd_chain");h_add(roots,"sf_peer");h_add(roots,"sf_io_route");
    h_add(roots,"sf_io_address");h_add(roots,"sf_poll");h_add(roots,"sf_clock");h_add(roots,"sf_random");
    h_add(roots,"sf_static_range");h_add(roots,"sf_start_directory");h_add(roots,"sf_next_record");
    h_add(roots,"sf_start_literals");h_add(roots,"sf_start_argv");h_add(roots,"sf_arg_id");h_add(roots,"sf_arg_scan");
    tn_expect_roots(out,roots);
    let encoders=h_args("nm_span_code","nm_access_code","nm_publish_code","nm_alloc_code","nm_mmap","nm_retire_code");
    h_add(encoders,"nm_shadow_code");h_add(encoders,"nm_callback_case");
    h_add(encoders,"nm_fd_case");h_add(encoders,"nm_buffer_call");h_add(encoders,"nm_peer_code");
    h_add(encoders,"nm_poll_begin");h_add(encoders,"nm_poll_end");
    h_add(encoders,"nm_clock_code");h_add(encoders,"nm_random_code");
    h_add(encoders,"nm_static_range");h_add(encoders,"nm_start_directory");
    h_add(encoders,"nm_start_literals");h_add(encoders,"nm_start_argv");
    let i=0;
    while i<h_count(encoders) {
        let name=h_at(encoders,i);
        t_assert(h_has(out,h_cat(" ",name)),h_cat("production encoder missing from proof closure ",name));
        i=i+1;
    }
    h_reset(mark);return 0;
}

fn sp_change(profile,root,before,after) {
    let mark=h_mark();
    let module="native-safety-core.flex";
    if h_equal(profile,"native-safety-io.flex") || h_equal(profile,"native-safety-init.flex") {module=profile;}
    if h_equal(root,"sf_handle") || h_equal(root,"sf_static_range") {module="native-safety-objects.flex";}
    let source=h_read(h_join("compiler",module));
    let at=h_find(source,before);
    t_assert(at>=0 && h_find(source+at+h_len(before),before)<0,h_cat("expected one test site for ",before));
    let path=h_join(t_work,module);
    h_save(path,h_replace(source,before,after));
    h_save(t_fixture,h_replace(h_read(h_join("compiler/proofs",profile)),"../native-","native-"));
    let out=tn_verify(t_fixture,1);
    h_save(path,source);
    tn_reproduced(out,root);
    h_print(1,h_cat3("Replayed ",root,h_cat3(" (",before,")\n")));
    h_reset(mark);return 0;
}

fn suite(compiler) {
    tn_init(compiler);
    let timeout=tn_proof_timeout();
    sp_roots();
    let access="native-safety-access.flex";
    let allocator="native-safety-allocator.flex";
    let control="native-safety-control.flex";
    let io="native-safety-io.flex";
    let init="native-safety-init.flex";
    let writer="native-safety-writer.flex";
    h_save(h_join(t_work,writer),h_replace(h_read(h_join("compiler/proofs",writer)),"../native-","native-"));
    h_save(h_join(t_work,access),h_read(h_join("compiler/proofs",access)));
    h_save(h_join(t_work,"native-safety-core.flex"),h_read("compiler/native-safety-core.flex"));
    h_save(h_join(t_work,init),h_read(h_join("compiler",init)));
    h_save(h_join(t_work,"native-safety-objects.flex"),h_read("compiler/native-safety-objects.flex"));
    h_save(h_join(t_work,"native-guard.flex"),h_read("compiler/native-guard.flex"));
    h_save(h_join(t_work,"native-layout.flex"),h_read("compiler/native-layout.flex"));
    sp_change(access,"sf_load8","kind==1 || kind==3","kind==3");
    sp_change(access,"sf_store64","emit(72);emit(137);emit(6);","emit(64);emit(137);emit(6);");
    sp_change(access,"sf_handle","return id<<40;","return id<<39;");
    sp_change(access,"sf_span","emit(233);emit(40);","emit(233);emit(39);");
    sp_change(access,"sf_span","emit(68);emit(139);emit(89);emit(8);","emit(68);emit(139);emit(89);emit(12);");
    sp_change(access,"sf_span","emit(73);emit(57);emit(211);","emit(73);emit(57);emit(210);");
    sp_change(allocator,"sf_allocate","nm_branch(133,invalid);","nm_branch(132,invalid);");
    sp_change(allocator,"sf_allocate","emit(186);emit32(3);","emit(186);emit32(1);");
    sp_change(allocator,"sf_allocate","emit(238);emit(32);","emit(238);emit(31);");
    sp_change(allocator,"sf_publish","emit(255);emit(5);nx_ref(nm_next);","emit(255);emit(5);nx_ref(nm_depth);");
    sp_change(allocator,"sf_retire","emit(121);emit(12);emit(1);","emit(121);emit(12);emit(0);");
    sp_change(allocator,"sf_retire","emit(137);emit(1);emit(195);","emit(137);emit(9);emit(195);");
    sp_change(control,"sf_enter","emit(137);emit(81);emit(16);","emit(137);emit(81);emit(24);");
    sp_change(control,"sf_leave","emit(233);emit(1);","emit(233);emit(2);");
    sp_change(control,"sf_leave","emit(59);emit(81);emit(16);","emit(59);emit(81);emit(8);");
    sp_change(control,"sf_dispatch","emit(72);emit(61);emit32(nm_token(index));","emit(64);emit(61);emit32(nm_token(index));");
    sp_change(control,"sf_dispatch","emit(15);emit(132);emit32(nx_disp(output_size,target));","emit(15);emit(132);emit32(nx_disp(output_size,target+1));");
    sp_change(io,"sf_fd","13*left+5","13*left+4");
    sp_change(io,"sf_peer","emit32(~0x162)","emit32(~0x163)");
    sp_change(io,"sf_io_route","6+5);","6+4);");
    sp_change(io,"sf_poll","emit32(8);nm_call(span);","emit32(4);nm_call(span);");
    sp_change(io,"sf_poll","emit(250);emit(255);","emit(248);emit(255);");
    sp_change(io,"sf_clock","emit32(16);nm_call(span);","emit32(8);nm_call(span);");
    sp_change(io,"sf_random","emit(90);nm_sysret();","emit(89);nm_sysret();");
    sp_change(init,"sf_static_range","n>used-address","n>=used-address");
    sp_change(init,"sf_start_directory","emit32(nm_metadata_size());","emit32(nm_metadata_size()-8);");
    sp_change(init,"sf_start_literals","emit(116);emit(36);emit(4);","emit(116);emit(36);emit(0);");
    sp_change(init,"sf_start_argv","emit(52);emit(237);emit32(8);","emit(52);emit(237);emit32(16);");
    sp_change(init,"sf_start_argv","emit(55);emit(255);emit(0);","emit(55);emit(0);emit(0);");
    h_timeout=timeout;return tn_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
