// The runner supplies only concrete code bytes and a finite schedule. The
// verifier itself decodes at the current PC, executes each step, proves the
// next PC, checks both arms of each conditional and compares every return
// with the source function. A wrong schedule must fail an obligation.
import "../../../scripts/lib/native-harness.flex";
import "../../native-validate.flex";
import "memory.flex";
import "checked.flex";

global nt_image=0;
global nt_entry=0;
global nt_end=0;
global nt_bridge=0;
global nt_seal=0;
global nt_first=0;
global nt_steps=0;
global nt_paths=0;
global nt_step_text=0;
global nt_resume_text=0;
global nt_safe=0;
global nt_data=0;
global nt_shadow=0;
global nt_token_site=0;
global nt_idiv=0;

fn nt_target(image,site) {return site+4+ns_i32(load64(image+site));}

fn nt_driver_body(image,p) {
    let sub=load64(image+p)&0xffffff;
    if sub==0xec8348 {p=p+4;}else {t_assert(sub==0xec8148,"missing driver stack allocation");p=p+7;}
    if load8(image+p)==0x53 {
        p=p+1;
        let r=0x54;
        while r<=0x57 && load8(image+p)==65 && load8(image+p+1)==r {p=p+2;r=r+1;}
    }
    return p;
}

fn nt_bind(image,size) {
    nt_safe=0;
    t_assert(nv_native(image,size) && nv_type(image,size)==3 && load64(image+56)==4,
        "expected the production static Linux PIE layout");
    let end=4096+load64(image+152);
    t_assert(load64(image+24)==4110 && end>=4384 && end<7936,"unexpected RX layout");
    // Follow the startup CALL to the driver. Its first expression is
    // native_callback(subject), after frame setup and optional register saves.
    t_assert(h_bytes(image+4202,h_unhex("e900000000488b042450488d44241050e8"),17),
        "unexpected startup dispatch or argument sequence");
    let driver=nt_target(image,4219);
    nt_seal=(size+4095)&-4096;
    t_assert(driver>4237 && driver<=end-80 && ns_prologue(image,driver,nt_seal),"invalid main target");
    let p=nt_driver_body(image,driver+10);
    t_assert((load64(image+p)&65535)==0x2aeb,"expected short jump over the 42-byte callback");
    let bridge=p+2;
    t_assert(bridge+49<=end && (load64(image+bridge+42)&0xffffff)==0x058d48 &&
        nt_target(image,bridge+45)==bridge,"callback address does not point back to the trampoline");
    t_assert(load8(image+bridge+18)==0xe8,"missing trampoline call");
    let entry=nt_target(image,bridge+19);
    t_assert(entry==4237 && driver>entry+14,"unexpected leaf location");
    nt_image=image;nt_entry=entry;nt_end=driver;nt_bridge=bridge;
    let frame=h_take(344)+256;
    t_assert(ns_call(image,bridge,entry,driver,nt_seal,frame,42,19),"invalid callback ABI or leaf prologue");
    nt_first=ns_pc;
    return 0;
}

fn nt_bind_checked(image,size) {return nt_bind_site(image,size,0);}
fn nt_bind_site(image,size,prior_calls) {
    nt_safe=1;
    t_assert(nv_native(image,size) && nv_type(image,size)==3 && load64(image+56)==4,
        "expected the checked static Linux PIE layout");
    let end=4096+load64(image+152);
    t_assert(load64(image+24)==4110 && end>=4700 && end<=size-40 && end<16000,"unexpected checked RX layout");
    // The test driver has exactly one ffi_call adapter and one callback.
    // Follow the adapter's rel32 CALL to its dispatcher, then the JE to
    // the leaf. The startup CALL just before the leaf delimits its end.
    let bridge=end-66;
    let dispatch=nt_target(image,bridge+38);
    t_assert(dispatch==bridge-17 && load8(image+bridge+37)==232,"unexpected adapter dispatch");
    let entry=nt_target(image,dispatch+8);
    t_assert(entry>4300 && entry<dispatch-64 && load8(image+entry-19)==232,"unexpected checked leaf location");
    let driver=nt_target(image,entry-18);
    nt_seal=(size+4095)&-4096;
    t_assert(driver>entry+19 && driver<dispatch-64 && ns_prologue(image,driver,nt_seal),"invalid checked main target");
    nt_data=load64(image+184);
    nt_shadow=nt_target(image,bridge+11);
    t_assert(nt_shadow>=4096 && nt_shadow+176<=entry && nt_target(image,bridge+60)==nt_shadow+65,
        "unexpected shadow helper layout");
    t_assert(load8(image+driver+10)==232 && nt_target(image,driver+11)==nt_shadow,"missing main shadow call");
    nt_token_site=nt_driver_body(image,driver+15);
    let token=0x40000000+prior_calls;
    t_assert(ns_token(image,nt_token_site)==token,"unexpected callback token literal");
    nt_image=image;nt_entry=entry;nt_end=driver;nt_bridge=bridge;
    let frame=h_zero(h_take(408),408)+264;
    let rows=h_take(64);
    store64(frame+136,token);
    t_assert(ns_safe_call(image,bridge,entry,driver,nt_seal,nt_data,frame,rows,42,19,3),
        "unexpected checked callback, shadow helpers or leaf prologue");
    nt_first=ns_pc;
}

fn nt_known_pc(out,pc) {
    // Narrow the decoder's PC only after proving the actual value.
    h_text(out,"    assert ns_pc==");h_text(out,h_int(pc));
    h_text(out,";ns_pc=");h_text(out,h_int(pc));h_text(out,";\n");
}

fn nt_schedule(out,pc,depth) {
    h_assert(depth<=8,"too many branches in native proof");
    while nt_steps<256 {
        h_assert(pc>=nt_first && pc<nt_end,"native PC escaped the leaf");
        let op=ns_decode(nt_image,pc,nt_seal);
        if nt_safe && load8(nt_image+pc)==232 {op=232;ns_next=pc+5;}
        if !op || ns_next>nt_end {
            h_die(h_cat3("unsupported instruction at ",h_int(pc),h_cat(" bytes ",h_hex(nt_image+pc,8))));
        }
        let next=ns_next;
        let target=next+ns_imm;
        if op==0xf7 {nt_idiv=pc;}
        nt_steps=nt_steps+1;
        h_text(out,nt_step_text);
        if op==0xc9 {
            h_text(out,"assert ok==2;\n");
            h_text(out,nt_resume_text);
            nt_paths=nt_paths+1;
            return 0;
        }
        if op>=0x70 && op<=0x7f {
            h_assert(target>=next && target<nt_end,"only forward conditional edges are supported");
            h_text(out,"assert ok==3;\n    if ns_pc==");h_text(out,h_int(target));
            h_text(out," {\n");nt_known_pc(out,target);
            nt_schedule(out,target,depth+1);
            h_text(out,"    } else {\n");nt_known_pc(out,next);
            nt_schedule(out,next,depth+1);
            h_text(out,"    }\n");
            return 0;
        }
        if op==0xeb {
            h_assert(target>=next && target<nt_end,"only forward jumps are supported");
            next=target;
        }
        h_text(out,"assert ok==1 && ns_pc==");h_text(out,h_int(next));h_text(out,";\n");
        pc=next;
    }
    h_die("native proof exceeded the expanded instruction limit");
}

fn nt_trace_begin(check_depth) {
    nt_steps=0;nt_paths=0;nt_idiv=0;
    let args=h_cat3(h_int(nt_first),",",h_cat3(h_int(nt_end),",",h_int(nt_seal)));
    nt_step_text=h_cat3("    ok=ns_step(0,",args,",8192,guard);");
    nt_resume_text=h_cat3("    ok=ns_resume(0,",h_cat3(h_int(nt_bridge),",",h_int(nt_seal)),
        ",8192,guard);assert ok==1;\n    return ns_rax;\n");
    if nt_safe {
        nt_step_text=h_cat3("    ok=ns_safe_step(0,",args,",16384,guard);");
        nt_resume_text=h_cat3("    ok=ns_safe_resume(0,",h_cat3(h_int(nt_bridge),",",h_int(nt_seal)),
            ",16384,guard);assert ok==1;\n");
        if check_depth {
            nt_resume_text=h_cat3("    assert ns_depth_ok;assert ns_level==1;assert ns_height==depth+1;\n",
                nt_resume_text,"    assert ns_depth_ok;assert !ns_level;assert ns_height==depth;\n");
        }
        nt_resume_text=h_cat(nt_resume_text,"    return ns_rax;\n");
    }
    return 0;
}
fn nt_trace() {
    nt_trace_begin(0);
    let out=h_buffer();
    nt_schedule(out,nt_first,0);
    h_assert(nt_paths>0,"no checked return");
    return h_data(out);
}

fn nt_grant(out,at,n) {
    h_text(out,"\nrequires writable_bytes(");h_text(out,h_int(at));h_text(out,",");
    h_text(out,h_int(n));h_text(out,");");
}

// A read-only table avoids turning every code byte into a symbolic
// write. Its leaves contain only exact image offsets and the corresponding
// little-endian words, independent of the schedule and decoded opcodes.
fn nt_table(out,image,lo,hi) {
    if hi==lo+8 {
        h_text(out,"if addr==");h_text(out,h_int(lo));h_text(out," {return ");
        h_text(out,h_int(load64(image+lo)));h_text(out,";}\n");
        return 0;
    }
    let mid=((lo+hi)>>1)&-8;
    h_text(out,"if addr<");h_text(out,h_int(mid));h_text(out," {\n");
    nt_table(out,image,lo,mid);
    h_text(out,"}else {\n");
    nt_table(out,image,mid,hi);
    h_text(out,"}\n");
}

// Include the failure stub and span helper only for checked memory leaves.
fn nt_code(out,image,helper) {
    h_text(out,"fn ns_chunk(addr) {\n");
    if nt_safe {
        if helper {
            h_text(out,"if addr<4112 {\n");nt_table(out,image,4096,4112);
            h_text(out,"}else if addr<");h_text(out,h_int(nt_shadow&-8));h_text(out," {\n");
            nt_table(out,image,helper&-8,(helper+86)&-8);
            h_text(out,"}else ");
        }
        let dispatch=(nt_bridge-17)&-8;
        h_text(out,"if addr<");h_text(out,h_int(nt_entry&-8));h_text(out," {\n");
        nt_table(out,image,nt_shadow&-8,(nt_shadow+183)&-8);
        h_text(out,"}else if addr<");h_text(out,h_int(dispatch));h_text(out," {\n");
        nt_table(out,image,nt_entry&-8,(nt_end+55)&-8);
        h_text(out,"}else {\n");
        nt_table(out,image,dispatch,(nt_bridge+102)&-8);
        h_text(out,"}\n");
    }else {
        nt_table(out,image,nt_entry&-8,(nt_bridge+71)&-8);
    }
    h_text(out,"ns_bad_code=1;return 0;\n}\n");
    h_text(out,"fn ns_fetch8(addr) {return ns_packed8(addr);}\n");
    h_text(out,"fn ns_fetch64(addr) {return ns_packed64(addr);}\n");
}

fn nt_proof(source,image,trace) {return nt_compose(source,image,trace,0);}
fn nt_compose(source,image,trace,nested) {
    let out=h_buffer();
    let model="machine.flex";if nt_safe {model="checked.flex";}
    h_text(out,"import \"");h_text(out,h_absolute(h_join("compiler/proofs/native-semantics",model)));
    h_text(out,"\";\nglobal ns_bad_code=0;\nreads nothing;\npure;\n");h_text(out,source);
    let extra=nested*256;
    if nt_safe {
        nt_grant(out,16120-extra,408+extra);nt_grant(out,17408,64+32*nested);
        h_text(out,"\nrequires depth>=0 && depth<=");h_text(out,h_int(65534-nested));
        h_text(out,";\nensures ns_height==depth && ns_depth_ok && !ns_level;\n");
    }else {
        nt_grant(out,7936-extra,344+extra);h_text(out,"\n");
    }
    h_text(out,"ensures !ns_bad_code;\n");
    h_text(out,"ensures result==subject(x,y,z,a,b,c);\n");
    h_text(out,"ensures ns_pc==ret && ns_sp==88 && ns_bp==old(ns_bp);\n");
    h_text(out,"ensures ns_rbx==old(ns_rbx) && ns_r12==old(ns_r12) && ns_r13==old(ns_r13);\n");
    h_text(out,"ensures ns_r14==old(ns_r14) && ns_r15==old(ns_r15);\n");
    if nt_safe {
        h_text(out,"fn ns_equivalent(x,y,z,a,b,c,guard,ret,depth");
        if nested {h_text(out,",enter_cx,enter_dx,leave_cx,leave_dx");}
        h_text(out,") {\n    ns_bad_code=0;\n");
        h_text(out,"    let token=ns_token(0,");h_text(out,h_int(nt_token_site));
        h_text(out,");assert token==");h_text(out,h_int(0x40000000+nested));h_text(out,";\n");
        h_text(out,"    store64(16520,token);store64(16512,x);store64(16504,y);store64(16496,z);\n");
        h_text(out,"    store64(16488,a);store64(16480,b);store64(16472,c);\n");
        h_text(out,"    let ok=ns_safe_call(0,");
    }else {
        h_text(out,"fn ns_equivalent(x,y,z,a,b,c,guard,ret) {\n    ns_bad_code=0;\n");
        h_text(out,"    ns_rdi=x;ns_rsi=y;ns_rdx=z;ns_rcx=a;ns_r8=b;ns_r9=c;\n");
        h_text(out,"    let ok=ns_call(0,");
    }
    h_text(out,h_int(nt_bridge));h_text(out,",");
    h_text(out,h_int(nt_entry));h_text(out,",");h_text(out,h_int(nt_end));h_text(out,",");
    h_text(out,h_int(nt_seal));h_text(out,",");
    if nt_safe {h_text(out,h_int(nt_data));h_text(out,",16384,17408,guard,ret,depth);\n");}
    else {h_text(out,"8192,guard,ret);\n");}
    h_text(out,"    assert ok==1 && ns_pc==");
    h_text(out,h_int(nt_first));h_text(out,";\n");
    if nt_safe {
        // Establish the ABI independently of which parameters the leaf
        // uses. Replace each expression with its proved-equal source word
        // before following branches through the callee.
        h_text(out,"    assert load64(16440)==x;store64(16440,x);\n");
        h_text(out,"    assert load64(16432)==y;store64(16432,y);\n");
        h_text(out,"    assert load64(16424)==z;store64(16424,z);\n");
        h_text(out,"    assert load64(16416)==a;store64(16416,a);\n");
        h_text(out,"    assert load64(16408)==b;store64(16408,b);\n");
        h_text(out,"    assert load64(16400)==c;store64(16400,c);\n");
    }
    h_text(out,trace);h_text(out,"}\n");nt_code(out,image,0);
    return h_data(out);
}
