// Host-side translation validation of four memory operations. The linked
// instructions and the source body are independent inputs to the proof.
import "../native-semantics/validate.flex";
import "../arm64-semantics/validate.flex";

global lm_site=0;
global lm_helper=0;
global lm_after=0;

fn lm_constants(out,a,b,c) {
    h_text(out,h_int(a));h_text(out,",");h_text(out,h_int(b));
    h_text(out,",");h_text(out,h_int(c));return 0;
}
fn lm_header(out,source,width,arm,checked) {
    let target="x86.flex";if arm {target="arm64.flex";}
    h_text(out,"import \"");h_text(out,h_absolute(h_join("compiler/proofs/linked-memory",target)));
    h_text(out,"\";\n");
    if arm {h_text(out,"global ae_missing=0;\n");}else {h_text(out,"global ns_bad_code=0;\n");}
    h_text(out,"requires writable_bytes(x,");h_text(out,h_int(width));h_text(out,");\n");
    h_text(out,source);
    nt_grant(out,20480,10);nt_grant(out,24576,10);
    if arm {
        nt_grant(out,16128,272);
        if checked {nt_grant(out,18432,32);}
    }else if checked {nt_grant(out,16120,408);nt_grant(out,17408,64);}
    else {nt_grant(out,7936,344);}
    if checked {
        h_text(out,"\nrequires id>0 && id<next && next<=4194304;\n");
        h_text(out,"requires length>=1 && length<=0xffffffff && offset>=0 && offset<=length && length-offset>=");
        h_text(out,h_int(width));h_text(out,";\n");
        if arm {h_text(out,"requires depth>=0 && depth<65536;\n");}
        else {h_text(out,"requires depth>=0 && depth<=65534;\n");}
    }
    if arm {
        h_text(out,"\nensures !ae_missing && ae_sp==16 && ae_bp==old(ae_bp) && ae_pc==ret && ae_depth==depth;\n");
    }else {
        h_text(out,"\nensures !ns_bad_code;\n");
        if checked {h_text(out,"ensures ns_height==depth && ns_depth_ok && !ns_level;\n");}
        h_text(out,"ensures ns_pc==ret && ns_sp==88 && ns_bp==old(ns_bp);\n");
        h_text(out,"ensures ns_rbx==old(ns_rbx) && ns_r12==old(ns_r12) && ns_r13==old(ns_r13);\n");
        h_text(out,"ensures ns_r14==old(ns_r14) && ns_r15==old(ns_r15);\n");
    }
    h_text(out,"ensures lm_count==1 && result==lm_expected;\n");
    h_text(out,"ensures load64(20481)==load64(24577) && load8(20480)==load8(24576) && load8(20489)==load8(24585);\n");
    h_text(out,"fn lm_equivalent(initial,y,z,a,b,c,id,next,offset,length,guard,ret,depth) {\n");
    h_text(out,"    lm_seed(initial,a,b);lm_expected=subject(24577,y,z,a,b,c);\n");
    if checked {
        h_text(out,"    let x=(id<<40)|offset;\n");
        h_text(out,"    assert ((x>>40)&0xffffff)==id;assert (x&0xffffffffff)==offset;\n");
    }
    else {h_text(out,"    let x=20481;\n");}
    return 0;
}

fn lm_x86_begin(out) {
    if !nt_safe {
        h_text(out,"    ns_bad_code=0;ns_rdi=x;ns_rsi=y;ns_rdx=z;ns_rcx=a;ns_r8=b;ns_r9=c;\n");
        h_text(out,"    let ok=ns_call(0,");lm_constants(out,nt_bridge,nt_entry,nt_end);
        h_text(out,",");h_text(out,h_int(nt_seal));h_text(out,",8192,guard,ret);assert ok;\n");
        return nt_known_pc(out,nt_first);
    }
    h_text(out,"    ns_bad_code=0;let token=ns_token(0,");h_text(out,h_int(nt_token_site));
    h_text(out,");assert token==0x40000000;\n");
    h_text(out,"    store64(16520,token);store64(16512,x);store64(16504,y);store64(16496,z);\n");
    h_text(out,"    store64(16488,a);store64(16480,b);store64(16472,c);\n");
    h_text(out,"    let ok=ns_safe_call(0,");lm_constants(out,nt_bridge,nt_entry,nt_end);
    h_text(out,",");h_text(out,h_int(nt_seal));h_text(out,",");h_text(out,h_int(nt_data));
    h_text(out,",16384,17408,guard,ret,depth);assert ok;\n");
    nt_known_pc(out,nt_first);
    h_text(out,"    assert !ns_bad_code;assert ns_height==depth+2;assert ns_depth_ok;assert ns_level==2;\n");
    h_text(out,"    assert ns_leave_pc==");h_text(out,h_int(nt_shadow+65));
    h_text(out,";ns_leave_pc=");h_text(out,h_int(nt_shadow+65));h_text(out,";\n");
    h_text(out,"    assert load64(16440)==x;store64(16440,x);\n");
    h_text(out,"    assert load64(16432)==y;store64(16432,y);\n");
    return 0;
}
fn lm_x86_step(out) {
    if !nt_safe {
        h_text(out,"    ok=ns_step(0,");lm_constants(out,nt_first,nt_end,nt_seal);
        h_text(out,",8192,guard);");return 0;
    }
    h_text(out,"    ok=ns_safe_step(0,");lm_constants(out,nt_first,nt_end,nt_seal);
    h_text(out,",16384,guard);");return 0;
}
fn lm_x86_raw_trace() {
    let out=h_buffer();let pc=nt_first;let found=0;
    while pc<nt_end {
        let op=ns_decode(nt_image,pc,nt_seal);
        if op==0xc9 {
            h_assert(found,"missing x86-64 memory operation");
            lm_x86_step(out);h_text(out,"assert ok==2;\n");
            h_text(out,"    ok=ns_resume(0,");h_text(out,h_int(nt_bridge));h_text(out,",");
            h_text(out,h_int(nt_seal));h_text(out,",8192,guard);assert ok;return ns_rax;\n}\n");
            return h_data(out);
        }
        if !op && !found {
            lm_site=pc;lm_helper=pc;found=1;
            let size=3;
            if load8(nt_image+pc)==136 {size=2;}
            else if (load64(nt_image+pc)&65535)==0x0f40 {size=4;}
            pc=pc+size;lm_after=pc;
            h_text(out,"    ok=lm_raw_access();assert ok;\n");
        }else {
            h_assert(op==0x8b || op==0x50 || op==0x58 || op==0x3b,"unexpected raw memory instruction");
            pc=ns_next;lm_x86_step(out);h_text(out,"assert ok==1;\n");
        }
        nt_known_pc(out,pc);
    }
    h_die("missing raw leaf return");
}
fn lm_x86_trace() {
    if !nt_safe {return lm_x86_raw_trace();}
    let out=h_buffer();let pc=nt_first;
    while pc<nt_end && load8(nt_image+pc)!=232 {
        let op=ns_decode(nt_image,pc,nt_seal);
        h_assert(op==0x8b || op==0x50 || op==0x58 || op==0x89,"unsupported memory leaf setup");
        pc=ns_next;
        lm_x86_step(out);h_text(out,"assert ok==1;\n");nt_known_pc(out,pc);
    }
    h_assert(pc+7<nt_end,"missing x86-64 span call");
    lm_site=pc;lm_helper=nt_target(nt_image,pc+1);
    h_assert(lm_helper>=4100 && lm_helper+88<nt_shadow,"span outside the runtime prefix");
    lm_after=pc+8;if load8(nt_image+pc+5)==0x88 {lm_after=pc+7;}
    h_text(out,"    assert ns_rsi==x;ns_rsi=x;\n");
    h_text(out,"    ok=lm_x86_access(");h_text(out,h_int(nt_data));
    h_text(out,",id,next,offset,length);assert ok;\n");nt_known_pc(out,lm_after);
    // The guard, shadow return and LEAVE/RET must immediately follow.
    h_assert(ns_decode(nt_image,lm_after,nt_seal)==0x3b && lm_after+24<=nt_end,"expected x86-64 return");
    lm_x86_step(out);h_text(out,"assert ok==1 && ns_guard_checked;\n");nt_known_pc(out,lm_after+17);
    lm_x86_step(out);h_text(out,"assert ok==1;\n");nt_known_pc(out,lm_after+22);
    h_text(out,"    assert ns_depth_ok;assert ns_height==depth+1;assert ns_level==1;\n");
    lm_x86_step(out);h_text(out,"assert ok==2;\n");
    h_text(out,"    ok=ns_safe_resume(0,");h_text(out,h_int(nt_bridge));h_text(out,",");h_text(out,h_int(nt_seal));
    h_text(out,",16384,guard);assert ok;assert ns_depth_ok;assert ns_height==depth;return ns_rax;\n}\n");
    return h_data(out);
}
fn lm_arm_begin(out) {
    h_text(out,"    ae_missing=0;ae_x0=x;ae_x1=y;ae_x2=z;ae_x3=a;ae_x4=b;ae_x5=c;\n");
    h_text(out,"    let linked=ae_call(0,");h_text(out,h_int(av_call));h_text(out,",");
    h_text(out,h_int(av_entry));h_text(out,");assert linked;\n");
    h_text(out,"    let ok=ae_enter(0,");lm_constants(out,av_entry,av_end,av_seal);
    h_text(out,",16384,");h_text(out,h_int(av_row));h_text(out,",guard,ret,depth);assert ok;\n");
    av_pc(out,av_first);
    if av_row {
        h_text(out,"    assert ae_leave==");h_text(out,h_int(av_shadow+68));
        h_text(out,";ae_leave=");h_text(out,h_int(av_shadow+68));h_text(out,";\n");
    }
    return 0;
}
fn lm_arm_step(out) {
    h_text(out,"    ok=ae_step(0,");lm_constants(out,av_first,av_end,av_seal);
    h_text(out,",16384,");h_text(out,h_int(av_row));h_text(out,",guard);");return 0;
}
fn lm_arm_trace() {
    let out=h_buffer();let pc=av_first;
    while pc<av_end && (ae_word(av_image+pc)&0xffe0001f)==0xd2800009 {
        let op=ae_decode(av_image,pc,av_end,av_row);
        h_assert(op==1 || op==2,"unsupported ARM64 memory leaf setup");
        pc=ae_next;
        lm_arm_step(out);h_text(out,"assert ok==1;\n");av_pc(out,pc);
    }
    h_assert(pc+4<av_end,"missing ARM64 memory instruction");
    lm_site=pc;lm_helper=pc;lm_after=pc+4;
    if av_row {
        lm_helper=ae_branch(ae_word(av_image+pc),pc);
        h_assert(lm_helper>=65536 && lm_helper+76<=av_shadow,"ARM64 access outside runtime prefix");
    }else if ae_word(av_image+pc+4)==0xaa0103e0 {lm_after=pc+8;}
    h_text(out,"    assert ae_x0==x;ae_x0=x;\n");
    h_text(out,"    ok=lm_arm_access(");h_text(out,h_int(av_row!=0));
    h_text(out,",id,next,offset,length);assert ok;\n");av_pc(out,lm_after);
    lm_arm_step(out);h_text(out,"assert ok==2;return ae_x0;\n}\n");
    return h_data(out);
}
// A second theorem uses the same linked helper, but has no valid-access
// precondition. The only directory invariant is the reserved null entry.
fn lm_policy(out,width,arm) {
    h_text(out,"requires next>=1 && next<=4194304;\n");
    h_text(out,"requires ((pointer>>40)&0xffffff)!=0 || base==0;\n");
    h_text(out,"ensures result==(base!=0 && ((pointer>>40)&0xffffff)<next && ");
    h_text(out,h_int(width));h_text(out,"<=(tag&0xffffffff)-(pointer&0xffffffffff));\n");
    if arm {h_text(out,"ensures !ae_missing;\n");}
    else {h_text(out,"ensures !ns_bad_code;\n");}
    h_text(out,"fn lm_permitted(pointer,next,base,tag) {\n");
    if arm {
        h_text(out,"    ae_missing=0;let start=ae_failure(0);assert start;\n");
        h_text(out,"    let linked=ae_call(0,");h_text(out,h_int(lm_site));h_text(out,",");
        h_text(out,h_int(lm_helper));h_text(out,");assert linked;\n");
        h_text(out,"    let width=lm_arm_width(");h_text(out,h_int(lm_helper));h_text(out,");\n");
    }else {
        h_text(out,"    ns_bad_code=0;let width=lm_x86_width(");h_text(out,h_int(lm_site));
        h_text(out,",");h_text(out,h_int(nt_data));h_text(out,");\n");
    }
    h_text(out,"    assert width==");h_text(out,h_int(width));
    h_text(out,";return lm_allowed(pointer,width,next,base,tag);\n}\n");
}
fn lm_proof(source,width,arm,trace) {
    let checked=(arm && av_row) || (!arm && nt_safe);
    let out=h_buffer();lm_header(out,source,width,arm,checked);
    if arm {lm_arm_begin(out);}else {lm_x86_begin(out);}
    h_text(out,trace);
    if checked {lm_policy(out,width,arm);}
    if arm {av_code(out,lm_helper);}else {nt_code(out,nt_image,lm_helper);}
    return h_data(out);
}
