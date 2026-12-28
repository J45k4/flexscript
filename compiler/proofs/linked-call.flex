// Compose the linked caller, callee and continuation in the same machine
// state. Frame offsets are rebased at a call. The same byte memory holds
// both frames, the caller's live local and the outgoing stack arguments.
import "native-semantics/validate.flex";
import "arm64-semantics/validate.flex";

global nc_site=0;
global nc_target=0;

// Resolve just the linear prefix preceding the first ordinary CALL or BL.
// Every proposed successor and the final argument placement are proved.
fn nc_prefix(out,arm) {
    let pc=nt_first;let end=nt_end;
    if arm {pc=av_first;end=av_end;}
    while pc<end {
        let next=0;
        if arm {
            if ae_word(av_image+pc)>>26==37 {
                nc_site=pc;nc_target=ae_branch(ae_word(av_image+pc),pc);
                return 0;
            }
            let op=ae_decode(av_image,pc,end,av_row);
            h_assert(op && op!=9 && op!=10 && op!=11,"expected linear ARM64 caller");
            next=ae_next;h_text(out,av_step_text);h_text(out,"assert ok==1;\n");av_pc(out,next);
        }else {
            if load8(nt_image+pc)==232 {
                nc_site=pc;nc_target=nt_target(nt_image,pc+1);
                return 0;
            }
            let op=ns_decode(nt_image,pc,nt_seal);
            h_assert(op && op!=0xc9 && op!=0xeb && !(op>=0x70 && op<=0x7f),"expected linear x86-64 caller");
            next=ns_next;h_text(out,nt_step_text);h_text(out,"assert ok==1;\n");nt_known_pc(out,next);
        }
        h_assert(next>pc && next<end,"missing linked call");pc=next;
    }
    h_die("missing ordinary call");
}

fn nc_x86() {
    nt_trace_begin(1);
    let out=h_buffer();
    if nt_safe {h_text(out,"    assert ns_depth_ok;assert ns_level==2;assert ns_height==depth+2;\n");}
    nc_prefix(out,0);
    h_assert(nc_target>nc_site+9 && nc_target<nt_end-14,"invalid nested call extent");
    // All six words have been pushed. The continuation and saved RBP
    // are the next two stack slots. Keep the parent floor across LEAVE.
    h_text(out,"    let opcode=ns_fetch8(ns_pc);assert opcode==232;\n");
    h_text(out,"    let dest=ns_pc+5+ns_i32(ns_fetch64(ns_pc+1));assert dest==");
    h_text(out,h_int(nc_target));h_text(out,";\n");
    h_text(out,"    assert ns_bp==0 && !ns_guard_checked && ns_sp>= -240 && ns_sp+48<=ns_floor;\n");
    h_text(out,"    let keep_bx=ns_rbx;let keep12=ns_r12;let keep13=ns_r13;let keep14=ns_r14;let keep15=ns_r15;\n");
    h_text(out,"    let parent=ns_floor;let delta=ns_sp-16;let inner=");
    if nt_safe {h_text(out,"16384");}else {h_text(out,"8192");}
    h_text(out,"+delta;ns_bp= -delta;\n");
    h_text(out,"    assert load64(inner+56)==a;assert load64(inner+48)==z;\n");
    h_text(out,"    assert load64(inner+40)==c;assert load64(inner+32)==y;\n");
    h_text(out,"    assert load64(inner+24)==b;assert load64(inner+16)==x;\n");
    let entry=nc_target;let sub=entry+10;
    if nt_safe {sub=sub+5;}
    let first=sub+4;
    if (load64(nt_image+sub)&0xffffff)==0xec8148 {first=sub+7;}
    let bounds=h_cat3(h_int(nt_end),",",h_int(nt_seal));
    if nt_safe {
        h_text(out,"    ok=ns_safe_enter(0,dest,");h_text(out,bounds);
        h_text(out,",");h_text(out,h_int(nt_shadow));h_text(out,",inner,guard,ns_pc+5);assert ok;\n");
        h_text(out,"    assert ns_depth_ok;assert ns_height==depth+3;assert ns_level==3;\n");
        h_text(out,"    ns_rcx=enter_cx;ns_rdx=enter_dx;\n");
    }else {
        h_text(out,"    ok=ns_enter(0,dest,");h_text(out,bounds);
        h_text(out,",inner,guard,ns_pc+5);assert ok;\n");
    }
    nt_known_pc(out,first);
    let args=h_cat3(h_int(first),",",bounds);
    if nt_safe {nt_step_text=h_cat3("    ok=ns_checked_step(0,",args,",inner,guard,3);");}
    else {nt_step_text=h_cat3("    ok=ns_step(0,",args,",inner,guard);");}
    nt_resume_text="";nt_schedule(out,first,0);
    h_assert(nt_paths==1,"expected one return from nested x86-64 callee");
    nt_known_pc(out,nc_site+5);
    h_text(out,"    assert ns_rax==fold(a,z,c,y,b,x);\n");
    h_text(out,"    assert ns_rbx==keep_bx && ns_r12==keep12 && ns_r13==keep13;\n");
    h_text(out,"    assert ns_r14==keep14 && ns_r15==keep15;\n");
    h_text(out,"    assert ns_bp== -delta && ns_sp==16 && ns_guard_checked;\n");
    if nt_safe {
        h_text(out,"    assert ns_depth_ok;assert ns_height==depth+2;assert ns_level==2;\n");
        h_text(out,"    ns_rcx=leave_cx;ns_rdx=leave_dx;\n");
    }
    h_text(out,"    ns_bp=ns_bp+delta;ns_sp=ns_sp+delta;ns_floor=parent;ns_guard_checked=0;\n");
    h_text(out,"    let cleanup=ns_fetch64(ns_pc)&0xffffffff;assert cleanup==0x30c48348;\n");
    h_text(out,"    ns_sp=ns_sp+(cleanup>>24);ns_pc=ns_pc+4;ns_flags= -1;\n");
    nt_known_pc(out,nc_site+9);
    nt_trace_begin(1);nt_schedule(out,nc_site+9,0);
    return h_data(out);
}

// A checked enter may return early on a bad depth. After it succeeds,
// re-establish literal frame offsets and the exact shadow helper address.
// The assertions are obligations, including on the nested return path.
fn nc_arm_frame(out,entry) {
    let size=h_int((ae_word(av_image+entry+8)>>5)&65535);
    h_text(out,"    assert ae_sp== -");h_text(out,size);
    h_text(out,";ae_sp= -");h_text(out,size);h_text(out,";\n");
    if av_row {
        let leave=h_int(av_shadow+68);
        h_text(out,"    assert ae_leave==");h_text(out,leave);
        h_text(out,";ae_leave=");h_text(out,leave);h_text(out,";\n");
    }
    return 0;
}

fn nc_arm() {
    av_trace_begin();
    let out=h_buffer();
    nc_arm_frame(out,av_entry);
    nc_prefix(out,1);
    h_assert(nc_target>=nc_site+56 && nc_target<av_end-32,"invalid nested BL extent");
    h_text(out,"    let called=ae_call(0,ae_pc,");h_text(out,h_int(nc_target));h_text(out,");assert called;\n");
    h_text(out,"    assert ae_x0==a;assert ae_x1==z;assert ae_x2==c;\n");
    h_text(out,"    assert ae_x3==y;assert ae_x4==b;assert ae_x5==x;\n");
    h_text(out,"    assert ae_bp==0 && ae_sp>= -256 && ae_sp<= -64 && !(ae_sp&15);\n");
    h_text(out,"    let delta=ae_sp-16;let inner=16384+delta;ae_bp= -delta;\n");
    let first=nc_target+32;let row=0;
    if av_row {
        first=first+4;row=av_row+32;
        h_text(out,"    assert ae_depth==depth+1;\n");
    }
    let bounds=h_cat3(h_int(av_end),",",h_int(av_seal));
    let frame=h_cat3(",inner,",h_int(row),",guard");
    h_text(out,"    ok=ae_enter(0,");h_text(out,h_int(nc_target));h_text(out,",");
    h_text(out,bounds);h_text(out,frame);h_text(out,",ae_pc+4,ae_depth);assert ok;\n");
    if av_row {h_text(out,"    assert ae_depth==depth+2;\n");}
    nc_arm_frame(out,nc_target);
    av_pc(out,first);
    let args=h_cat3(h_int(first),",",bounds);
    av_step_text=h_cat3("    ok=ae_step(0,",args,h_cat(frame,");"));
    av_path(out,first,0,0);
    h_assert(av_paths==1,"expected one ARM64 callee return");
    h_text(out,"    assert ae_x0==fold(a,z,c,y,b,x);\n");
    av_pc(out,nc_site+4);
    h_text(out,"    assert ae_bp== -delta && ae_sp==16;\n");
    if av_row {h_text(out,"    assert ae_depth==depth+1;\n");}
    h_text(out,"    ae_bp=ae_bp+delta;ae_sp=ae_sp+delta;\n");
    nc_arm_frame(out,av_entry);
    av_trace_begin();av_schedule(out,nc_site+4,0);
    return h_data(out);
}
