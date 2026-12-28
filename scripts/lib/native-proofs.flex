// All native emitter and final-image proofs use the same strict policy.
// A deliberate mutation must have a concrete replay in its intended root.
// Unresolved queries, vacuity and partial or conditional proofs always fail.
import "native-harness.flex";

fn tn_proof_timeout() {
    let timeout=h_timeout;h_timeout=900000;
    let override=h_getenv("FLEXSCRIPT_PROOF_TIMEOUT_MS");
    if override && h_number(override)>h_timeout {h_timeout=h_number(override);}
    return timeout;
}

fn tn_verify_options(path,status,extra) {
    let args=h_args(t_compiler,"verify",path,"--no-trusted","--defer-memory-aliases","--circuit-gates=524287");
    h_add(args,"--circuit-words=131072");
    if extra {h_add(args,extra);}
    let p=h_run(args);let out=h_out(p);
    if h_status(p)!=status || !h_len(out) {h_print(2,out);h_print(2,h_err(p));}
    h_check(p,status,0);
    t_assert(h_has(out,"; trusted external assumptions: none\n") && !h_has(out,"VACUOUS:")
        && !h_has(out,"CONDITIONAL:") && !h_has(out,"PROVED: partial correctness")
        && !h_has(out,"countermodel;"),out);
    if status {
        let rest=h_replace(out,"UNPROVED: body or dependency obligations remain","");
        t_assert(!h_has(rest,"UNPROVED:") && !h_has(rest,"  reason:") && !h_has(rest,"did not reproduce"),out);
    }else {
        t_assert(!h_has(out,"UNPROVED:") && !h_has(out,"COUNTEREXAMPLE:"),out);
    }
    return out;
}
fn tn_verify(path,status) {return tn_verify_options(path,status,0);}
fn tn_expect_roots(out,roots) {
    let count=h_int(h_count(roots));
    t_assert(h_has(out,h_cat3("Verified roots: ",count,h_cat3("/",count,";"))),"unexpected native proof count");
    let i=0;
    while i<h_count(roots) {
        let name=h_at(roots,i);
        t_assert(h_has(out,h_cat3("RESULT ",name,"\nPROVED:")),h_cat("missing checked root ",name));
        i=i+1;
    }
    return 0;
}
fn tn_reproduced(out,root) {
    t_assert(h_has(out,h_cat3("COUNTEREXAMPLE: assertion in ",root," at ")) ||
        h_has(out,h_cat3("COUNTEREXAMPLE: postcondition in ",root," at ")),out);
    // Arguments can follow on the same line or in a memory report below.
    // Require a name boundary so a longer root with this prefix cannot pass.
    let replay=h_cat("concrete replay: call ",root);
    t_assert(h_has(out,h_cat(replay," ")) || h_has(out,h_cat(replay,"\n")),out);
    return 0;
}
