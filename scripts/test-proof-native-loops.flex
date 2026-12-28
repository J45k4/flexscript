// Check a complete counted loop by induction rather than unrolling it.
// The executable vectors use small counts. The positive proof has no
// restriction on x or y and checks the exit as well as the back edge.
import "lib/linked-images.flex";
import "../compiler/proofs/linked-loop.flex";

fn lt_proof(arm,source,trace) {
    if arm {return av_proof(source,trace);}
    return nt_proof(source,nt_image,trace);
}
fn lt_fault(arm,source,trace,image,back) {
    let mark=h_mark();
    let at=nl_test;let witness="0";
    if back {
        at=nl_back;witness="1";
        if !arm {at=at+1;}
    }else if arm {at=at+4;}
    let saved=load8(image+at);
    // Retain the original schedule. Either invert the conditional exit
    // or change the displacement of the actual jump back to the test.
    store8(image+at,saved^1);
    let fixed=h_cat3(source,"\nrequires x==",h_cat(witness,";\n"));
    t_program(lt_proof(arm,fixed,trace));
    store8(image+at,saved);
    let out=tn_verify_image(t_fixture,1);
    let root="ns_equivalent";if arm {root="ae_equivalent";}
    tn_reproduced(out,root);
    t_assert(h_has(out,"RESULT subject\nPROVED:") && h_has(out,"Verified roots: 1/2;"),out);
    if back {h_print(1,"  replayed changed loop back edge\n");}
    else {h_print(1,"  replayed inverted loop exit\n");}
    h_reset(mark);return 0;
}
fn lt_case(mode,checked,source,driver,expected) {
    let mark=h_mark();let arm=h_equal(mode,"arm64");
    let image=li_build(mode,checked,source,driver);
    h_print(1,"countdown\n");
    let trace=nl_trace(arm);
    t_program(lt_proof(arm,source,trace));
    let out=tn_verify_image(t_fixture,0);
    let root="ns_equivalent";if arm {root="ae_equivalent";}
    tn_expect_roots(out,h_args("subject",root,0,0,0,0));
    let label="\nPROVED: supported arithmetic and memory safety, assertions and contracts; termination by checked loop measures";
    t_assert(h_has(out,h_cat("RESULT subject",label)) && h_has(out,h_cat3("RESULT ",root,label)),out);
    t_assert(h_has(out,h_cat3("checked call closure: subject ",root," ")),out);
    if arm {
        t_assert(h_has(out,"ae_step") && h_has(out,"ae_decode") && h_has(out,"ae_exit"),out);
        if checked {t_assert(h_has(out,"ae_push") && h_has(out,"ae_pop"),out);}
    }else {
        t_assert(h_has(out,"ns_step") && h_has(out,"ns_decode") && h_has(out,"ns_execute"),out);
        if checked {t_assert(h_has(out,"ns_safe_resume") && h_has(out,"ns_shadow"),out);}
    }
    li_execute(0,arm,checked,image,expected);
    lt_fault(arm,source,trace,image,checked);
    h_reset(mark);return 0;
}
fn suite(compiler) {
    li_init(compiler);
    let source=h_read("tests/native-semantics/countdown.flex");
    let driver=h_read("tests/native-semantics/driver.flex");
    // Restrict only the execution driver, before the call into subject.
    let limited=h_replace(driver,"let word=ffi_call(","x=x&63;let word=ffi_call(");
    t_assert(!h_equal(driver,limited),"missing countdown driver call");
    let oracle=tn_oracle(limited);let expected=tn_vector(source,oracle);
    let arm=tn_arm_driver(oracle);
    let checked=0;
    while checked<=1 {
        lt_case("direct",checked,source,limited,expected);
        lt_case("legacy-ir",checked,source,limited,expected);
        lt_case("ir",checked,source,limited,expected);
        lt_case("arm64",checked,source,arm,expected);
        checked=checked+1;
    }
    ak_vectors(li_kernel,1);
    return tn_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
