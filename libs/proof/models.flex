import "model/input.flex";
import "model/witness.flex";
import "model/cases.flex";

// A checked theorem needs both a nonempty premise and a refutation.
// A solver miss is never reported as a counterexample without exact replay.
fn mv_check_pair(premise,negation) {
    if !mw_witness(premise,0,0) {
        let impossible=mb_refute(premise,mt_true,6);
        mv_print("UNPROVED model ");mv_print(mv_label);
        if impossible {mv_print(": inconsistent premises\n");}
        else {mv_print(": no concrete premise witness found\n");}
        return 0;
    }
    if !mb_refute(premise,negation,0) {
        if mw_witness(premise,negation,1) {return 0;}
        if !mb_refute(premise,negation,6) {
            mv_print("UNPROVED model ");mv_print(mv_label);
            mv_print(": neither a checked refutation nor a replayed counterexample\n");
            return 0;
        }
    }
    mv_print("PROVED model ");mv_print(mv_label);
    mv_print(" (premises replayed, negation refuted)\n");
    return 1;
}
