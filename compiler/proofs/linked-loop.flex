// Induction over the linked countdown fixture. The loop head splits the
// schedule at the one backward edge. Each iteration has to reach the next
// head through that actual branch. The zero-count path runs the same test
// and must take the forward exit instead.
import "native-semantics/validate.flex";
import "arm64-semantics/validate.flex";

global nl_head=0;
global nl_test=0;
global nl_back=0;
global nl_exit=0;

fn nl_find(arm) {
    let pc=nt_first;let end=nt_end;
    if arm {pc=av_first;end=av_end;}
    let first=pc;
    nl_test=0;
    while pc<end {
        let next=0;let target=0;let test=0;let jump=0;
        if arm {
            let op=ae_decode(av_image,pc,end,av_row);
            h_assert(op && op!=11,"expected an ARM64 loop before return");
            next=ae_next;target=ae_target;test=op==9;jump=op==10;
        }else {
            let op=ns_decode(nt_image,pc,nt_seal);
            h_assert(op && op!=0xc9,"expected an x86-64 loop before return");
            next=ns_next;target=next+ns_imm;test=op>=0x70 && op<=0x7f;jump=op==0xeb;
        }
        h_assert(next>pc && next<end,"loop instruction outside the leaf");
        if test {
            h_assert(!nl_test && next<target && target<end,"expected a single forward loop exit");
            nl_test=pc;nl_exit=target;
        }
        if jump {
            h_assert(nl_test && next==nl_exit && first<=target && target<nl_test,"unexpected loop back edge");
            nl_back=pc;nl_head=target;return 0;
        }
        pc=next;
    }
    h_die("missing loop back edge");
}

// Generate a linear schedule up to a known boundary. Each terminal branch
// has a separately chosen successor. Prove the PC before narrowing it.
fn nl_path(out,arm,pc,end,successor) {
    while pc<end {
        let next=0;
        if arm {
            ae_decode(av_image,pc,av_end,av_row);next=ae_next;
            h_text(out,av_step_text);
        }else {
            ns_decode(nt_image,pc,nt_seal);next=ns_next;
            h_text(out,nt_step_text);
        }
        h_assert(next>pc && next<=end,"branch target splits an instruction");
        if pc==nl_test {h_text(out,"assert ok==3;\n");}
        else {h_text(out,"assert ok==1;\n");}
        let to=next;if next==end {to=successor;}
        if arm {av_pc(out,to);}else {nt_known_pc(out,to);}
        pc=next;
    }
    return 0;
}

fn nl_saved_words(states,base) {
    let i=0;
    while i<3 {h_add(states,h_cat3("load64(",h_int(base+i*8),")"));i=i+1;}
    return 0;
}

// Only the counter and sum are carried from the computation. Snapshot
// the saved frame, guard, return addresses and checked records so the
// loop proof must also establish that the call can still return.
fn nl_frame(out,arm) {
    let states=0;
    if arm {
        states=h_args("ae_sp","ae_bp","ae_depth",0,0,0);
        nl_saved_words(states,16384-8);
        if av_row {nl_saved_words(states,av_row);}
    }else {
        let frame=8192;if nt_safe {frame=16384;}
        states=h_args("ns_sp","ns_bp","ns_r13","ns_r14","ns_r15","ns_guard_checked");
        h_add(states,h_cat3("load64(",h_int(frame),"+ns_floor-8)"));
        h_add(states,h_cat3("load64(",h_int(frame),"+ns_floor-16)"));
        nl_saved_words(states,frame-8);nl_saved_words(states,frame+64);
        if nt_safe {
            h_add(states,"ns_level");h_add(states,"ns_height");h_add(states,"ns_depth_ok");
            nl_saved_words(states,17408);nl_saved_words(states,17440);
        }
    }
    let i=0;
    while i<h_count(states) {
        h_text(out,h_cat3("    let keep",h_int(i),"="));h_text(out,h_at(states,i));h_text(out,";\n");
        i=i+1;
    }
    i=0;
    while i<h_count(states) {
        h_text(out,h_cat3("    invariant keep",h_int(i),"=="));h_text(out,h_at(states,i));h_text(out,";\n");
        i=i+1;
    }
    return states;
}

// Substitute a register or a stack word only after proving the equality.
// In particular, guard and return words at a loop exit start out symbolic.
fn nl_equal(out,place,value) {
    h_text(out,"    assert ");h_text(out,place);h_text(out,"==");h_text(out,value);h_text(out,";");
    if h_starts(place,"load64(") {
        h_text(out,"store64(");h_text(out,h_slice(place+7,h_len(place)-8));
        h_text(out,",");h_text(out,value);h_text(out,");\n");
    }else {
        h_text(out,place);h_text(out,"=");h_text(out,value);h_text(out,";\n");
    }
    return 0;
}
fn nl_resume(out,arm,states,count,total) {
    if arm {av_pc(out,nl_head);nl_equal(out,"ae_missing","0");}
    else {nt_known_pc(out,nl_head);nl_equal(out,"ns_bad_code","0");}
    let i=0;
    while i<h_count(states) {
        nl_equal(out,h_at(states,i),h_cat("keep",h_int(i)));i=i+1;
    }
    nl_equal(out,count,"remaining");nl_equal(out,total,"sum");
    return 0;
}

fn nl_trace(arm) {
    nl_find(arm);
    let first=nt_first;let count="ns_rbx";let total="ns_r12";let body=0;
    if arm {
        av_trace_begin();
        first=av_first;count="load64(16320)";total="load64(16312)";
        ae_decode(av_image,nl_test,av_end,av_row);body=ae_next;
    }else {
        nt_trace_begin(1);
        ns_decode(nt_image,nl_test,nt_seal);body=ns_next;
    }
    let out=h_buffer();
    if !arm && nt_safe {
        h_text(out,"    assert ns_depth_ok;assert ns_level==2;assert ns_height==depth+2;\n");
    }
    nl_path(out,arm,first,nl_head,nl_head);
    // Keep source progress separate from the machine register/stack
    // representation. Both must agree on entry and after every back edge.
    h_text(out,"    let remaining=x&0x7fffffffffffffff;let sum=y;\n");
    let states=nl_frame(out,arm);
    if arm {h_text(out,"    invariant !ae_missing && ae_pc==");}
    else {h_text(out,"    invariant !ns_bad_code && ns_pc==");}
    h_text(out,h_int(nl_head));h_text(out,";\n");
    // At input zero the body really is unreachable. The upper bound
    // keeps such a state out of the inductive head on the exit control.
    h_text(out,"    invariant remaining>=0 && remaining<=(x&0x7fffffffffffffff);\n");
    h_text(out,"    invariant sum+remaining==y+(x&0x7fffffffffffffff);\n");
    h_text(out,h_cat3("    invariant ",count,"==remaining;\n"));
    h_text(out,h_cat3("    invariant ",total,"==sum;\n"));
    h_text(out,"    decreases remaining;\n    while remaining>0 {\n");
    nl_resume(out,arm,states,count,total);
    nl_path(out,arm,nl_head,body,body);
    nl_path(out,arm,body,nl_exit,nl_head);
    h_text(out,"    sum=sum+1;remaining=remaining-1;\n");
    h_text(out,"    }\n");
    nl_resume(out,arm,states,count,total);
    nl_path(out,arm,nl_head,body,nl_exit);
    if arm {av_schedule(out,nl_exit,0);}else {nt_schedule(out,nl_exit,0);}
    return h_data(out);
}
