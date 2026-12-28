// Build with Flexscript and pass one or more compiler paths. --checked
// selects the shadow-stack ABI. Both modes verify each linked leaf before
// running the unmodified executable. See docs/native-semantics.md for
// single-file validation and the boundaries of the proof.
import "lib/native-semantics.flex";
import "../compiler/proofs/native-semantics/validate.flex";
import "../compiler/proofs/native-semantics/controls.flex";
import "../compiler/proofs/native-semantics/projection.flex";

global nt_checked_run=0;
global nt_save_prefix=0;

fn nt_cached() {
    let mark=h_mark();
    let out=tn_verify_image("compiler/proofs/native-semantics.flex",0);
    t_assert(h_has(out,"Verified roots: 21/21;") && h_has(out,"RESULT ns_prove_flags\nPROVED:") &&
        h_has(out,"RESULT ns_prove_shadow_step\nPROVED:") &&
        h_has(out,"RESULT ns_prove_fetch\nPROVED:") && h_has(out,"RESULT ns_stack_composed\nPROVED:"),out);
    let roots=h_args("add","subtract","multiply","and","or","xor");
    h_add(roots,"shl");h_add(roots,"sar");h_add(roots,"eq");h_add(roots,"ne");
    h_add(roots,"lt");h_add(roots,"ge");h_add(roots,"le");h_add(roots,"gt");
    h_add(roots,"divide");h_add(roots,"remainder");h_add(roots,"traps");
    let i=0;
    while i<h_count(roots) {
        t_assert(h_has(out,h_cat3("RESULT ns_cached_",h_at(roots,i),"\nPROVED:")),out);
        i=i+1;
    }
    t_assert(h_has(out,"native_binary word_binary_result vm_binary") && h_has(out,"ns_execute ns_step") &&
        h_has(out,"native_binary word_binary_can_fold word_binary_result vm_binary_operator vm_binary"),out);
    h_print(1,"Verified fetch, CMP flags, shadow indices, 16 cached operations, divide errors and a stack expression\n");
    h_reset(mark);
    return 0;
}

fn nt_case(name,mode,source,driver,expected) {
    let mark=h_mark();
    h_print(1,h_cat3(mode," ",h_cat(name," ")));
    t_program(h_cat3(source,"\n",driver));
    let args=h_args(t_compiler,"--native-pipeline",mode,0,0,0);
    if nt_checked_run {
        h_add(args,"--native-safety");h_add(args,"checked");
        h_add(args,"--native-allow");h_add(args,"write:1");
    }
    h_add(args,t_fixture);h_add(args,"-o");h_add(args,t_binary);
    h_ok(args);
    let image=h_read(t_binary);
    let size=h_file_size;
    if nt_checked_run {nt_bind_checked(image,size);}else {nt_bind(image,size);}
    let trace=nt_trace();
    nt_shape(name);
    let paths=" paths\n";if nt_paths==1 {paths=" path\n";}
    h_print(1,h_cat3(h_int(nt_steps)," steps, ",h_cat(h_int(nt_paths),paths)));
    let proof=nt_proof(source,image,trace);
    t_program(proof);
    let out=tn_verify_image(t_fixture,0);
    t_assert(h_has(out,"Verified roots: 2/2;") && h_has(out,"RESULT ns_equivalent\nPROVED:") &&
        h_has(out,"RESULT subject\nPROVED:") && h_has(out,"checked call closure: subject ns_equivalent ") &&
        h_has(out,"ns_execute ns_step") && h_has(out,"ns_decode") &&
        h_has(out,"ns_chunk ns_fetch8 ns_fetch64") && h_has(out,"ns_packed8 ns_packed64"),out);
    if nt_checked_run {
        t_assert(h_has(out,"ns_token") && h_has(out,"ns_frame_slot ns_frame_next") && h_has(out,"ns_shadow_bytes ns_shadow") &&
            h_has(out," ns_safe_call ") && h_has(out," ns_safe_enter ") && h_has(out," ns_checked_step ") &&
            h_has(out," ns_safe_step ") && h_has(out," ns_safe_resume "),out);
    }else {t_assert(h_has(out,"ns_call ns_resume"),out);}
    let actual=h_ok(h_args(t_binary,0,0,0,0,0));
    t_assert(h_size(load64(actual+16))==4096 && h_bytes(h_out(actual),expected,4096),
        "native words differ from interpreted source");
    if nt_save_prefix {
        let base=h_cat3(nt_save_prefix,"-",mode);
        h_save_bytes(h_cat(base,".elf"),image,size,420);
        h_save(h_cat(base,".flex"),proof);
    }
    if h_equal(mode,"legacy-ir") {nt_legacy_control(name,source,trace);}
    else if nt_checked_run {nt_checked_controls(name,mode,source,trace);}
    else {nt_controls(name,mode,source,trace);}
    h_reset(mark);
    return 0;
}

fn nt_init(compiler) {
    tn_init(compiler);
    if nt_checked_run {h_print(1,"Checking shadow-stack output\n");}
    else {h_print(1,"Checking raw native output\n");}
    tn_proof_timeout();
}

fn nt_file(name,path) {
    let mark=h_mark();
    let source=h_read(path);
    t_assert(h_len(source)==h_file_size && h_starts(source,"fn subject("),
        "expected a single plain fn subject with six word parameters");
    let driver=h_read("tests/native-semantics/driver.flex");
    let expected=tn_vector(source,tn_oracle(driver));
    nt_case(name,"direct",source,driver,expected);
    nt_case(name,"legacy-ir",source,driver,expected);
    nt_case(name,"ir",source,driver,expected);
    h_reset(mark);
}

fn suite(compiler) {
    nt_init(compiler);
    nt_cached();
    nt_operands();
    let names=tn_expression_names();
    let i=0;
    while i<h_count(names) {
        let name=h_at(names,i);
        nt_file(name,h_cat3("tests/native-semantics/",name,".flex"));
        i=i+1;
    }
    return tn_done();
}
fn main(argc,argv) {
    if argc>1 && h_equal(load64(argv+8),"--checked") {
        nt_checked_run=1;argc=argc-1;argv=argv+8;
    }
    if argc>1 && h_equal(load64(argv+8),"--case") {
        h_assert(argc==4 || (argc==6 && h_equal(load64(argv+32),"--save-prefix") && load8(load64(argv+40))),
            "expected --case COMPILER SOURCE [--save-prefix PATH]");
        if argc==6 {nt_save_prefix=load64(argv+40);}
        h_environment(argc,argv);
        nt_init(load64(argv+16));
        nt_cached();
        nt_file("custom",load64(argv+24));
        tn_done();return 0;
    }
    return t_entry(argc,argv);
}
