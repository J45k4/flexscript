// Run the real checked ARM64 emitters with the bounded proof writer. Each
// disposable mutation must yield a reproduced fault in its intended root.
import "lib/arm64-proofs.flex";

fn aq_roots() {
    let mark=h_mark();
    let out=tn_verify("compiler/proofs/arm64-checked.flex",0);h_print(1,out);
    let roots=h_args("ac_span","ac_load8","ac_load64","ac_store8","ac_store64","ac_publish");
    h_add(roots,"ac_alloc");h_add(roots,"ac_retire");h_add(roots,"ac_recycle");
    h_add(roots,"sf_alias");h_add(roots,"sf_interior");
    h_add(roots,"a64_patch_range");h_add(roots,"a64_store_pair");h_add(roots,"a64_patch_pair");
    h_add(roots,"ac_push");h_add(roots,"ac_pop");h_add(roots,"ac_callback");
    h_add(roots,"ac_descriptor");h_add(roots,"ac_descriptor_chain");h_add(roots,"ac_peer");
    h_add(roots,"ac_directory");h_add(roots,"ac_literals");h_add(roots,"ac_arguments");h_add(roots,"ac_seal");
    h_add(roots,"ac_buffer");h_add(roots,"ac_clock");h_add(roots,"ac_random");h_add(roots,"ac_fcntl");
    h_add(roots,"ac_ppoll_begin");h_add(roots,"ac_ppoll_end");
    h_add(roots,"ns_fd_choice");h_add(roots,"ns_fd_choices");
    h_add(roots,"ac_filter_prefix");h_add(roots,"ac_filter_mmap");h_add(roots,"ac_filter_read");
    h_add(roots,"ac_filter_write");h_add(roots,"ac_filter_close");h_add(roots,"ac_filter_shutdown");
    h_add(roots,"ac_filter_send");h_add(roots,"ac_filter_receive");h_add(roots,"ac_filter_fcntl");
    h_add(roots,"ac_filter_ppoll");h_add(roots,"ac_filter_default");h_add(roots,"ac_filter_length");
    tn_expect_roots(out,roots);
    let code=h_args("am_span","am_publish","am_access","am_alloc","am_retire","am_shadow");
    h_add(code,"am_callback_case");h_add(code,"am_fd_case");h_add(code,"am_peer");h_add(code,"am_directory");
    h_add(code,"am_literals");h_add(code,"am_args");h_add(code,"am_seal");h_add(code,"am_buffer");
    h_add(code,"am_clock_code");h_add(code,"am_random_code");h_add(code,"am_control");
    h_add(code,"am_ppoll_begin");h_add(code,"am_ppoll_end");h_add(code,"am_filter");h_add(code,"am_ppoll_rule");
    let i=0;
    while i<h_count(code) {
        let name=h_at(code,i);
        t_assert(h_has(out,h_cat(" ",name)),h_cat("production encoder missing from proof closure ",name));
        i=i+1;
    }
    h_reset(mark);return 0;
}
fn aq_module(name) {
    let s=h_read(h_join("compiler/backends",name));
    s=h_replace(s,"../../lib/","");s=h_replace(s,"../","");h_save(h_join(t_work,name),s);
    return 0;
}
fn suite(compiler) {
    tn_init(compiler);let timeout=ap_prepare();aq_roots();
    let mem="arm64-checked-memory.flex";let flow="arm64-checked-control.flex";
    let start="arm64-checked-start.flex";let io="arm64-checked-io.flex";
    let sec="arm64-seccomp.flex";let profile="arm64-checked-filter.flex";
    aq_module(mem);aq_module(flow);aq_module(start);aq_module(io);aq_module(sec);
    h_save(h_join(t_work,"native-safety-objects.flex"),h_read("compiler/native-safety-objects.flex"));
    h_save(h_join(t_work,"seccomp-filter.flex"),h_read("compiler/seccomp-filter.flex"));
    h_save(h_join(t_work,"seccomp-words.flex"),h_read("compiler/proofs/seccomp-words.flex"));
    h_save(h_join(t_work,"arm64-checked-words.flex"),
        h_replace(h_read("compiler/proofs/arm64-checked-words.flex"),"../backends/",""));
    ap_change(mem,mem,"0xd368fc09","0xd367fc09","ac_span");
    ap_change(mem,mem,"am_compare(10,width);am_fault(3)","am_compare(10,width);am_fault(8)","ac_span");
    ap_change(mem,mem,"0x39000001","0x39000401","ac_store8");
    ap_change(mem,mem,"0xd3585d20","0xd3595d20","ac_publish");
    ap_change(mem,mem,"arm64_word_movk(1,1,32)","arm64_word_movk(1,0,32)","ac_alloc");
    ap_change(mem,mem,"am_xy(1,31,12,0)","am_xy(1,31,12,8)","ac_retire");
    ap_change(flow,mem,"am_shadow_field(leaving,11,16)","am_shadow_field(leaving,11,8)","ac_push");
    ap_change(flow,mem,"0xd1000529","0xd1000929","ac_pop");
    ap_change(flow,flow,"arm64_word_cond(8,1)","arm64_word_cond(8,0)","ac_callback");
    ap_change(flow,flow,"(left-1)*16+8","(left-1)*16+4","ac_descriptor");
    ap_change(flow,flow,"0x4040","0x4041","ac_peer");
    ap_change(start,start,"am_wide(1,nm_metadata_size())","am_wide(1,nm_metadata_size()-8)","ac_directory");
    ap_change(start,start,"am_word(0,1,15,4)","am_word(0,1,15,0)","ac_literals");
    ap_change(start,start,"am_add(1,1,16,3)","am_add(1,1,16,2)","ac_arguments");
    ap_change(start,start,"am_imm(8,277)","am_imm(8,278)","ac_seal");
    ap_change(io,io,"am_imm(handle,0)","am_imm(handle,1)","ac_buffer");
    ap_change(io,io,"am_span(0,6)","am_span(1,6)","ac_ppoll_begin");
    ap_change(io,io,"am_wide(10,1000000000)","am_wide(10,1000000001)","ac_ppoll_end");
    ap_change(profile,sec,"0xc00000b7","0xc000003e","ac_filter_prefix");
    ap_change(profile,sec,"ns_arg(p,4,8)","ns_arg(p,4,4)","ac_filter_ppoll");
    ap_change(profile,sec,"store64(q,ns_ret(0))","store64(q,ns_ret(1))","ac_filter_default");
    h_timeout=timeout;return tn_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
