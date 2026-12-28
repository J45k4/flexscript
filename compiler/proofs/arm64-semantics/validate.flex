// The host schedules reachable instruction groups in the linked image.
// A schedule is only a hint. Each verifier step fetches at the model PC
// and checks the successor and both arms of every conditional itself.
import "../../../scripts/lib/arm64-image.flex";
import "machine.flex";

global av_image=0;
global av_entry=0;
global av_end=0;
global av_call=0;
global av_shadow=0;
global av_first=0;
global av_seal=0;
global av_row=0;
global av_steps=0;
global av_paths=0;
global av_step_text=0;
global av_condition=0;
global av_binary=0;
global av_division=0;
global av_return=0;

fn ae_word(p) {return ta_u32(p);}

fn av_bind(image,n,checked) {
    ta_headers(image,n);
    let end=65536+load64(image+152);
    // Identify BL main followed by MOV X8,#93, SVC #0 and BRK.
    // These sources define subject first, followed by main and the two
    // input generators. With no callbacks a checked dispatcher only aborts.
    let site=0;let pc=65536;
    while pc+16<=end {
        if ae_word(image+pc)>>26==37 && ae_pair(image+pc+4)==0xd4000001d2800ba8
            && ae_word(image+pc+12)==0xd4200000 {
            t_assert(!site,"ambiguous ARM64 entry call");site=pc;
        }
        pc=pc+4;
    }
    t_assert(site && (checked || site==65644),"missing startup call to main");
    av_entry=site+16;av_row=0;av_shadow=0;
    if checked {
        av_row=18432;
        t_assert(av_entry<=end-16 && ae_pair(image+av_entry)==0xd2800bc8d2800fe0 &&
            ae_pair(image+av_entry+8)==0xd4200000d4000001,"expected empty callback table");
        av_entry=av_entry+16;
    }
    av_end=ae_branch(ae_word(image+site),site);
    t_assert(av_end>=av_entry+32 && av_end-av_entry<=4096 && av_end<=end-32
        && ae_pair(image+av_end)==0x910003fda9bf7bfd,"invalid AArch64 leaf extent");
    // Find the actual direct invocation, independently of function order.
    av_call=0;pc=av_end+4;
    while pc<=end-4 && ae_word(image+pc)!=0xa9bf7bfd {
        if ae_call(image,pc,av_entry) {
            t_assert(!av_call,"multiple subject calls");av_call=pc;
        }
        pc=pc+4;
    }
    t_assert(av_call,"missing linked BL from main to subject");
    av_seal=ta_round(n);
    let frame=h_take(272)+256;let row=0;
    if checked {row=h_take(32);}
    t_assert(ae_enter(image,av_entry,av_end,av_seal,frame,row,23,42,1),"unexpected ARM64 leaf prologue");
    if checked {av_shadow=ae_leave-68;}
    av_first=ae_pc;av_image=image;
    return 0;
}

fn av_pc(out,pc) {
    h_text(out,"    assert ae_pc==");h_text(out,h_int(pc));
    h_text(out,";ae_pc=");h_text(out,h_int(pc));h_text(out,";\n");
}
fn av_schedule(out,pc,depth) {
    return av_path(out,pc,depth,1);
}
// A nested call uses one path for the callee and another for the
// continuation. Only the final return produces the proof's result.
fn av_path(out,pc,depth,terminal) {
    h_assert(depth<=8,"too many ARM64 conditional branches");
    while av_steps<320 {
        h_assert(pc>=av_first && pc<av_end,"ARM64 PC outside the leaf");
        let op=ae_decode(av_image,pc,av_end,av_row);
        if !op {h_die(h_cat3("unsupported AArch64 instruction at ",h_int(pc),h_cat(" bytes ",h_hex(av_image+pc,4))));}
        let target=ae_target;let next=ae_next;
        av_steps=av_steps+1;
        if op==43 && !av_binary {av_binary=pc;}
        if (op==37 || op==47) && !av_division {av_division=pc;}
        h_text(out,av_step_text);
        if op==11 {
            if !av_return {av_return=pc;}
            h_text(out,"assert ok==2;");
            if terminal {h_text(out,"return ae_x0;");}
            h_text(out,"\n");
            av_paths=av_paths+1;return 0;
        }
        if op==9 || op==10 {h_assert(target>=next && target<av_end,"require forward ARM64 branches inside leaf");}
        if op==9 {
            if !av_condition {av_condition=pc+4;}
            h_text(out,"assert ok==3;\n    if ae_pc==");h_text(out,h_int(target));h_text(out," {\n");
            av_pc(out,target);av_path(out,target,depth+1,terminal);
            h_text(out,"    } else {\n");av_pc(out,next);av_path(out,next,depth+1,terminal);
            h_text(out,"    }\n");return 0;
        }
        if op==10 {next=target;}
        h_text(out,"assert ok==1 && ae_pc==");h_text(out,h_int(next));h_text(out,";\n");
        // Make a decoded MOVZ available as a literal to the word solver.
        // The assertion proves the substitution from the actual instruction.
        if op==3 {
            let imm=h_int(ae_arg);
            h_text(out,h_cat3("    assert ae_x0==",imm,h_cat3(";ae_x0=",imm,";\n")));
        }
        pc=next;
    }
    h_die("ARM64 semantic proof exceeded its expansion limit");
}
fn av_trace_begin() {
    av_steps=0;av_paths=0;av_condition=0;av_binary=0;av_division=0;av_return=0;
    let args=h_cat3(h_int(av_first),",",h_cat3(h_int(av_end),",",h_int(av_seal)));
    av_step_text=h_cat3("    ok=ae_step(0,",args,h_cat3(",16384,",h_int(av_row),",guard);"));
    return 0;
}
fn av_trace() {
    av_trace_begin();
    let out=h_buffer();av_schedule(out,av_first,0);
    h_assert(av_paths,"missing ARM64 return");return h_data(out);
}

fn av_words(out,lo,hi) {
    if hi==lo+4 {
        h_text(out,"if addr==");h_text(out,h_int(lo));h_text(out," {return ");
        h_text(out,h_int(ae_word(av_image+lo)));h_text(out,";}\n");return 0;
    }
    let mid=((lo+hi)>>1)&-4;
    h_text(out,"if addr<");h_text(out,h_int(mid));h_text(out," {\n");
    av_words(out,lo,mid);h_text(out,"}else {\n");
    av_words(out,mid,hi);h_text(out,"}\n");return 0;
}
fn av_code(out,helper) {
    h_text(out,"fn ae_word(addr) {\n");
    h_text(out,"if addr<65552 {\n");av_words(out,65536,65552);
    if av_row {
        if helper {
            h_text(out,"}else if addr<");h_text(out,h_int(av_shadow));h_text(out," {\n");
            av_words(out,helper,helper+76);
        }
        h_text(out,"}else if addr<");h_text(out,h_int(av_entry));h_text(out," {\n");
        av_words(out,av_shadow,av_shadow+160);
    }
    h_text(out,"}else if addr<");h_text(out,h_int(av_end));h_text(out," {\n");
    av_words(out,av_entry,av_end);
    h_text(out,"}else {\n");av_words(out,av_call,av_call+4);
    h_text(out,"}\nae_missing=1;return 0;\n}\n");
    return 0;
}
fn av_proof(source,trace) {return av_compose(source,trace,0);}
fn av_compose(source,trace,nested) {
    let out=h_buffer();
    h_text(out,"import \"");h_text(out,h_absolute("compiler/proofs/arm64-semantics/machine.flex"));
    h_text(out,"\";\nglobal ae_missing=0;\nreads nothing;\npure;\n");h_text(out,source);
    if nested {
        h_text(out,"\nrequires writable_bytes(15856,544);\n");
        if av_row {h_text(out,"requires writable_bytes(18432,64);\nrequires depth>=0 && depth<65535;\n");}
    }else {
        h_text(out,"\nrequires writable_bytes(16128,272);\n");
        if av_row {h_text(out,"requires writable_bytes(18432,32);\nrequires depth>=0 && depth<65536;\n");}
    }
    h_text(out,"ensures !ae_missing && ae_sp==16 && ae_bp==old(ae_bp) && ae_pc==ret;\n");
    h_text(out,"ensures ae_depth==depth && result==subject(x,y,z,a,b,c);\n");
    h_text(out,"fn ae_equivalent(x,y,z,a,b,c,guard,ret,depth) {\n    ae_missing=0;\n");
    h_text(out,"    ae_x0=x;ae_x1=y;ae_x2=z;ae_x3=a;ae_x4=b;ae_x5=c;\n");
    h_text(out,"    let linked=ae_call(0,");h_text(out,h_int(av_call));h_text(out,",");
    h_text(out,h_int(av_entry));h_text(out,");assert linked;\n");
    h_text(out,"    let ok=ae_enter(0,");h_text(out,h_int(av_entry));h_text(out,",");
    h_text(out,h_int(av_end));h_text(out,",");h_text(out,h_int(av_seal));
    h_text(out,",16384,");h_text(out,h_int(av_row));h_text(out,",guard,ret,depth);\n");
    h_text(out,"    assert ok==1 && ae_pc==");h_text(out,h_int(av_first));h_text(out,";\n");
    h_text(out,trace);h_text(out,"}\n");av_code(out,0);
    return h_data(out);
}
