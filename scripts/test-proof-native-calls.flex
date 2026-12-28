// Check the linked six-argument call and its optimized inlined form.
// Only the verifier's instruction table sees the failure-control bytes.
import "lib/linked-images.flex";
import "../compiler/proofs/linked-call.flex";
import "../compiler/proofs/native-semantics/controls.flex";

fn ct_proof(arm,inlined,source,trace) {
    if arm {return av_compose(source,trace,1);}
    return nt_compose(source,nt_image,trace,!inlined);
}

fn ct_control(mode,checked,source,trace,image,root) {
    let mark=h_mark();let arm=h_equal(mode,"arm64");let inlined=h_equal(mode,"ir");
    let site=nc_site+1;let mask=1;let label="CALL target";
    if arm {
        site=nc_site;label="BL target";
        if checked {
            site=nc_site-4;label="sixth argument register";
            t_assert(ae_word(image+site)==0xf9400145,"expected LDR X5");
        }
    }else if inlined {
        if checked {
            site=nt_site(41)+1;label="inlined subtraction";mask=0x28;
            t_assert(load8(image+site)==0x29,"expected SUB before folding");
        }else {
            site=nt_site(0x8b)+3;label="inlined argument";mask=8;
            t_assert(load8(image+site)==56,"expected the first argument");
        }
    }else if h_equal(mode,"legacy-ir") {
        if checked {
            site=nc_site-1;label="sixth argument push";
            t_assert(load8(image+site)==0x50,"expected PUSH RAX");
        }else {
            site=nc_site+8;mask=24;label="argument cleanup";
            t_assert(load8(image+site)==48,"expected cleanup of six stack arguments");
        }
    }else if checked {
        site=nc_target+11;label="callee shadow entry";
        t_assert(load8(image+site-1)==232,"expected checked callee CALL");
    }
    t_assert(site>0 && site<li_size,"invalid call control site");
    let before=load8(image+site);
    store8(image+site,before^mask);
    // Only the negative controls select a witness. Distinct argument
    // values make each swapped input and the arithmetic change observable.
    let fixed=h_cat(source,"\nrequires x==1 && y==2 && z==3 && a==4 && b==5 && c==6;\n");
    let proof=ct_proof(arm,inlined,fixed,trace);
    store8(image+site,before);
    t_program(proof);
    let out=tn_verify_image(t_fixture,1);
    tn_reproduced(out,root);
    t_assert(h_has(out,"  x = 0x0000000000000001\n") && h_has(out,"  c = 0x0000000000000006\n"),out);
    t_assert(h_has(out,"RESULT subject\nPROVED:") && h_has(out,"RESULT fold\nPROVED:") &&
        h_has(out,"Verified roots: 2/3;"),out);
    h_print(1,h_cat3("  replayed changed ",label,"\n"));
    h_reset(mark);return 0;
}

fn ct_case(mode,checked,source,driver,expected) {
    let mark=h_mark();let arm=h_equal(mode,"arm64");let inlined=h_equal(mode,"ir");
    let image=li_compile(mode,checked,source,driver,!arm && !inlined);
    // Verify the exact same two source bodies as separate pure roots.
    source=h_replace(source,"fn fold(","reads nothing;\npure;\nfn fold(");
    let trace=0;let root="ns_equivalent";
    if arm {
        h_print(1,"BL fold\n");trace=nc_arm();root="ae_equivalent";
    }else if inlined {
        h_print(1,"inlined fold\n");trace=nt_trace();
    }else {
        h_print(1,"CALL fold\n");trace=nc_x86();
    }
    t_program(ct_proof(arm,inlined,source,trace));
    let out=tn_verify_image(t_fixture,0);
    tn_expect_roots(out,h_args("subject","fold",root,0,0,0));
    t_assert(h_has(out,"checked call closure: subject fold\n") &&
        h_has(out,h_cat3("checked call closure: subject fold ",root," ")),out);
    if arm {
        t_assert(h_has(out,"ae_call") && h_has(out,"ae_enter") && h_has(out,"ae_decode") && h_has(out,"ae_exit"),out);
        if checked {t_assert(h_has(out,"ae_push") && h_has(out,"ae_pop"),out);}
    }else {
        t_assert(h_has(out,"ns_step") && h_has(out,"ns_decode") && h_has(out,"ns_execute"),out);
        if checked {
            t_assert(h_has(out,"ns_safe_enter") && h_has(out,"ns_shadow") && h_has(out,"ns_safe_resume"),out);
        }else {t_assert(h_has(out,"ns_enter") && h_has(out,"ns_resume"),out);}
    }
    li_execute(0,arm,checked,image,expected);
    ct_control(mode,checked,source,trace,image,root);
    h_reset(mark);return 0;
}
fn suite(compiler) {
    li_init(compiler);
    let source=h_read("tests/native-semantics/call.flex");
    let driver=h_read("tests/native-semantics/driver.flex");
    let oracle=tn_oracle(driver);let expected=tn_vector(source,oracle);
    let arm=tn_arm_driver(oracle);let checked=0;
    while checked<=1 {
        ct_case("direct",checked,source,driver,expected);
        ct_case("legacy-ir",checked,source,driver,expected);
        ct_case("ir",checked,source,driver,expected);
        ct_case("arm64",checked,source,arm,expected);
        checked=checked+1;
    }
    ak_vectors(li_kernel,1);
    return tn_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
