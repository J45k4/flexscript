// Compare the result and all ten observed bytes with the original source.
// Only the unmodified ELF is executed. Mutations use the same proof trace.
import "lib/linked-images.flex";
import "../compiler/proofs/linked-memory/validate.flex";

fn mt_replay(source,width,arm,trace,image,at,before,after,which) {
    let mark=h_mark();
    t_assert(load8(image+at)==before && before!=after,"unexpected linked mutation site");
    store8(image+at,after);
    t_program(lm_proof(source,width,arm,trace));
    store8(image+at,before);
    let out=tn_verify_image(t_fixture,1);
    tn_reproduced(out,"lm_equivalent");
    t_assert(h_has(out,h_cat3("COUNTEREXAMPLE: ",which," in lm_equivalent at ")) &&
        h_has(out,"RESULT subject\nPROVED:"),out);
    if (arm && av_row) || (!arm && nt_safe) {
        // The arbitrary-handle theorem checks both the span helper and
        // the width passed to it by the x86-64 leaf.
        if (at>=lm_helper && at<lm_helper+76) || (!arm && at==lm_site-4) {
            tn_reproduced(out,"lm_permitted");
            t_assert(h_has(out,"Verified roots: 1/3;"),out);
        }else {
            t_assert(h_has(out,"RESULT lm_permitted\nPROVED:") && h_has(out,"Verified roots: 2/3;"),out);
        }
    }else {t_assert(h_has(out,"Verified roots: 1/2;"),out);}
    h_print(1,h_cat3("  replayed ",which," failure\n"));h_reset(mark);
    return 0;
}
fn mt_controls(op,mode,checked,source,width,trace,image) {
    if h_equal(mode,"arm64") {
        if checked && op==1 {
            // Change the width passed to the actual bounds check.
            mt_replay(source,width,1,trace,image,lm_helper,0x22,0x42,"assertion");
        }
        if !checked && op==4 {
            // STRB instead of STR keeps the same PC and return value.
            mt_replay(source,width,1,trace,image,lm_site+3,0xf9,0x39,"postcondition");
        }
    }else if h_equal(mode,"direct") {
        if checked && op==2 {
            // Change the final width comparison's branch condition.
            mt_replay(source,width,0,trace,image,lm_helper+66,0x82,0x83,"assertion");
        }
        if !checked && op==3 {
            // Return and store the third incoming word instead of the second.
            mt_replay(source,width,0,trace,image,lm_site-2,0x30,0x28,"postcondition");
        }
    }else if h_equal(mode,"legacy-ir") {
        if checked && op==2 {
            // MOV EDX,1 before the span call must not authorize LOAD64.
            mt_replay(source,width,0,trace,image,lm_site-4,8,1,"assertion");
        }
        if !checked && op==4 {
            mt_replay(source,width,0,trace,image,lm_site-2,0x30,0x28,"postcondition");
        }
    }else if checked && op==4 {
        mt_replay(source,width,0,trace,image,nt_first+8,0x30,0x28,"postcondition");
    }else if !checked && op==1 {
        // Change MOVZX's source register. The address must be the one
        // received from the source caller, even for this one-byte load.
        mt_replay(source,width,0,trace,image,lm_site+3,1,0,"assertion");
    }
    return 0;
}
fn mt_check(op,mode,checked,source,driver,expected) {
    let mark=h_mark();let arm=h_equal(mode,"arm64");
    let image=li_build(mode,checked,source,driver);
    h_print(1,source);
    let trace=0;
    if arm {trace=lm_arm_trace();}else {trace=lm_x86_trace();}
    let width=8;if op==1 || op==3 {width=1;}
    t_program(lm_proof(source,width,arm,trace));
    let out=tn_verify_image(t_fixture,0);
    let roots=h_args("subject","lm_equivalent",0,0,0,0);
    if checked {h_add(roots,"lm_permitted");}
    tn_expect_roots(out,roots);
    t_assert(h_has(out,"checked call closure: subject lm_equivalent ") && h_has(out,"lm_access"),out);
    if checked {t_assert(h_has(out,"lm_translate") && h_has(out,"lm_allowed"),out);}
    if arm {
        t_assert(h_has(out,"lm_arm_access") && h_has(out,"ae_step") && h_has(out,"ae_exit"),out);
        if checked {t_assert(h_has(out,"lm_arm_width"),out);}
    }else {
        t_assert(h_has(out,"ns_step"),out);
        if checked {t_assert(h_has(out,"lm_span") && h_has(out,"lm_x86_access") && h_has(out,"ns_safe_resume"),out);}
        else {t_assert(h_has(out,"lm_raw_access") && h_has(out,"ns_resume"),out);}
    }
    li_execute(op-1,arm,checked,image,expected);
    mt_controls(op,mode,checked,source,width,trace,image);
    h_reset(mark);return 0;
}
fn suite(compiler) {
    li_init(compiler);
    let driver=h_read("tests/native-safety/words.flex");let oracle=tn_oracle(driver);
    let arm=tn_arm_driver(oracle);
    let expressions=h_args("load8(x)","load64(x)","store8(x,y)","store64(x,y)",0,0);
    let i=0;
    while i<h_count(expressions) {
        let mark=h_mark();
        let source=h_cat3("fn subject(x,y,z,a,b,c) {return ",h_at(expressions,i),";}\n");
        let expected=tn_vector(source,oracle);
        let checked=0;
        while checked<=1 {
            mt_check(i+1,"direct",checked,source,driver,expected);
            mt_check(i+1,"legacy-ir",checked,source,driver,expected);
            mt_check(i+1,"ir",checked,source,driver,expected);
            mt_check(i+1,"arm64",checked,source,arm,expected);
            checked=checked+1;
        }
        h_reset(mark);i=i+1;
    }
    ak_vectors(li_kernel,h_count(expressions));
    return tn_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
