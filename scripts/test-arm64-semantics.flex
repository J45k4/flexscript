// Prove linked ARM64 leaf implementations against the source for every
// six-word input. The negative controls only change verifier input bytes.
import "../compiler/proofs/arm64-semantics/validate.flex";
import "lib/native-semantics.flex";
import "lib/arm64-guest.flex";

global av_qemu=0;
global av_keep=0;
global av_kernel=0;
global av_count=0;
fn av_replay(source,trace,at,expected,replacement,failure,label) {
    let mark=h_mark();
    t_assert(at>=65536 && (at<av_end || at==av_call)
        && ae_word(av_image+at)==expected && expected!=replacement,h_cat("bad control site ",label));
    ta_put(av_image+at,replacement);
    let proof=av_proof(source,trace);
    ta_put(av_image+at,expected);
    t_program(proof);
    let out=tn_verify_image(t_fixture,1);
    t_assert(h_has(out,h_cat3("COUNTEREXAMPLE: ",failure," in ae_equivalent at ")) &&
        h_has(out,"concrete replay: call ae_equivalent") && h_has(out,"RESULT subject\nPROVED:") &&
        h_has(out,"Verified roots: 1/2;"),out);
    h_print(1,h_cat3("  replayed ",label,"\n"));h_reset(mark);
    return 0;
}
fn av_controls(name,source,trace) {
    if h_equal(name,"add") {
        if av_row {
            av_replay(source,trace,av_shadow+52,0xf900094b,0xf900054b,"assertion","wrong shadow return slot");
            av_replay(source,trace,av_return,ae_word(av_image+av_return),ae_word(av_image+av_return)+1,
                "assertion","wrong shadow leave call");
            av_replay(source,trace,av_first+8,0xf9000140,0xf9000141,"postcondition","second argument saved as first");
        }else {
            av_replay(source,trace,av_call,ae_word(av_image+av_call),ae_word(av_image+av_call)-1,"assertion","wrong leaf call");
            av_replay(source,trace,av_binary,0x8b000020,0xcb000020,"postcondition","subtract in place of add");
            av_replay(source,trace,av_entry+28,0xf81f83a9,0xf81f03a9,"assertion","wrong stack guard slot");
            av_replay(source,trace,av_return+44,0xa8c17bfd,0xa8c17bfd-1,"assertion","wrong frame restore");
        }
    }
    if h_equal(name,"branch") {
        let w=ae_word(av_image+av_condition);
        if av_row {av_replay(source,trace,av_condition,w,w^1,"postcondition","inverted checked conditional");}
        else {av_replay(source,trace,av_condition,w,w^1,"postcondition","inverted raw conditional");}
    }
    if h_equal(name,"remainder") && av_row {
        av_replay(source,trace,av_division+60,0x9b008520,0xaa0903e0,"postcondition","quotient in place of remainder");
    }
    if h_equal(name,"residue") && !av_row {
        av_replay(source,trace,av_division+4,0x54000041,0x54000040,"assertion","inverted division guard");
    }
    return 0;
}

fn av_case(name,source,driver,expected,checked) {
    let mark=h_mark();
    let mode="raw";if checked {mode="checked";}
    h_print(1,h_cat3(mode," ",h_cat(name," ")));
    t_program(h_cat3(source,"\n",driver));
    let args=h_args(t_compiler,"--target","linux-arm64","--native-safety",mode,0);
    if checked {h_add(args,"--native-allow");h_add(args,"write:1");}
    h_add(args,t_fixture);h_add(args,"-o");h_add(args,t_binary);h_ok(args);
    let image=h_read(t_binary);let n=h_file_size;
    av_bind(image,n,checked);
    let trace=av_trace();
    let suffix=" returns\n";if av_paths==1 {suffix=" return\n";}
    h_print(1,h_cat3(h_int(av_steps)," groups, ",h_cat(h_int(av_paths),suffix)));
    let proof=av_proof(source,trace);t_program(proof);
    let out=tn_verify_image(t_fixture,0);
    t_assert(h_has(out,"Verified roots: 2/2;") && h_has(out,"RESULT ae_equivalent\nPROVED:") &&
        h_has(out,"RESULT subject\nPROVED:") && h_has(out,"checked call closure: subject ae_equivalent ") &&
        h_has(out,"ae_word") && h_has(out,"ae_call") && h_has(out,"ae_enter") &&
        h_has(out,"ae_decode") && h_has(out,"ae_exit") && h_has(out,"ae_step"),out);
    if checked {t_assert(h_has(out,"ae_push") && h_has(out,"ae_pop"),out);}
    if !checked && av_qemu {
        let actual=h_ok(h_args(av_qemu,t_binary,0,0,0,0));
        t_assert(h_size(load64(actual+16))==4096 && h_bytes(h_out(actual),expected,4096),
            "ARM64 result vector differs from the interpreter");
    }
    if av_keep {
        let base=h_cat3(av_keep,"-",mode);
        h_save_bytes(h_cat(base,".elf"),image,n,420);
        h_save(h_cat(base,".flex"),proof);
    }
    if av_kernel {
        let id=h_int(av_count);let prefix="r";
        if checked {prefix="c";}
        else {h_save_bytes(h_join(t_work,h_cat("v",id)),expected,4096,384);}
        h_save_bytes(h_join(t_work,h_cat(prefix,id)),image,n,384);
    }
    av_controls(name,source,trace);
    h_reset(mark);return 0;
}
fn av_file(name,path) {
    let mark=h_mark();let src=h_read(path);
    t_assert(h_len(src)==h_file_size && h_starts(src,"fn subject("),"expected one six-word fn subject");
    let oracle=tn_oracle(h_read("tests/native-semantics/driver.flex"));
    let expected=tn_vector(src,oracle);
    let arm=tn_arm_driver(oracle);
    av_case(name,src,arm,expected,0);av_case(name,src,arm,expected,1);
    av_count=av_count+1;
    h_reset(mark);
}
fn av_init(compiler) {
    tn_init(compiler);tn_proof_timeout();
    av_kernel=h_getenv("FLEXSCRIPT_ARM64_KERNEL");av_count=0;
    av_qemu=ta_user_emulator();
    let out=tn_verify_image("compiler/proofs/arm64-semantics.flex",0);
    let roots=h_args("ae_prove_condition","ae_prove_fetch","ae_prove_branch","ae_prove_short_branch",0,0);
    let ops=h_args("add","subtract","multiply","and","or","xor");
    h_add(ops,"shl");h_add(ops,"sar");h_add(ops,"eq");h_add(ops,"ne");
    h_add(ops,"lt");h_add(ops,"gt");h_add(ops,"le");h_add(ops,"ge");
    h_add(ops,"divide");h_add(ops,"remainder");h_add(ops,"traps");
    let i=0;
    while i<h_count(ops) {h_add(roots,h_cat("ae_binary_",h_at(ops,i)));i=i+1;}
    h_add(roots,"ae_prove_constant");
    t_assert(h_has(out,"a64_binary") && h_has(out,"ae_operation") &&
        h_has(out,"word_binary_can_fold word_binary_result vm_binary_operator vm_binary") &&
        h_has(out,"ae_read_immediate ae_prove_constant") && h_has(out,"ae_step ae_div_words"),out);
    tn_expect_roots(out,roots);return 0;
}
fn av_complete() {
    ak_vectors(av_kernel,av_count);
    return tn_done();
}
fn suite(compiler) {
    av_init(compiler);
    let names=tn_expression_names();
    let i=0;
    while i<h_count(names) {
        let name=h_at(names,i);
        av_file(name,h_cat3("tests/native-semantics/",name,".flex"));
        i=i+1;
    }
    return av_complete();
}
fn main(argc,argv) {
    if argc>1 && h_equal(load64(argv+8),"--case") {
        h_assert(argc==4 || (argc==6 && h_equal(load64(argv+32),"--save-prefix") && load8(load64(argv+40))),
            "expected --case COMPILER SOURCE [--save-prefix PATH]");
        if argc==6 {av_keep=load64(argv+40);}
        h_environment(argc,argv);av_init(load64(argv+16));
        av_file("custom",load64(argv+24));av_complete();return 0;
    }
    return t_entry(argc,argv);
}
