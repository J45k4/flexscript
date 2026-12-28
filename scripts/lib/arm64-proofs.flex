// Strict proof runs and concrete mutation replays in a private directory.
// The host harness never executes a changed ELF.
import "native-proofs.flex";

fn ap_replay(profile,module,before,after,root) {
    let mark=h_mark();
    let path=h_join(t_work,module);let source=h_read(path);
    t_assert(h_has(source,before),h_cat("missing test site in ",module));
    h_save(path,h_replace(source,before,after));
    h_save(t_fixture,h_replace(profile,"../backends/",""));
    let out=tn_verify(t_fixture,1);
    h_save(path,source);
    tn_reproduced(out,root);
    h_print(1,h_cat3("Replayed ",root,h_cat3(" (",before,")\n")));
    h_reset(mark);return 0;
}
fn ap_change(profile,module,before,after,root) {
    let mark=h_mark();
    ap_replay(h_read(h_join("compiler/proofs",profile)),module,before,after,root);
    h_reset(mark);return 0;
}

fn ap_prepare() {
    let timeout=tn_proof_timeout();
    let layout="arm64-layout.flex";let guard="arm64-guard.flex";
    h_save(h_join(t_work,layout),h_read(h_join("compiler/backends",layout)));
    h_save(h_join(t_work,guard),h_replace(h_read(h_join("compiler/backends",guard)),"../../lib/",""));
    h_save(h_join(t_work,"arm64-code.flex"),h_read("lib/arm64-code.flex"));
    h_save(h_join(t_work,"arm64-instructions.flex"),
        h_replace(h_read("compiler/proofs/arm64-instructions.flex"),"../../lib/",""));
    h_save(h_join(t_work,"arm64-writer.flex"),h_replace(h_read("compiler/proofs/arm64-writer.flex"),"../backends/",""));
    return timeout;
}
