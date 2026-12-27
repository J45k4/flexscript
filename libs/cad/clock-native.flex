// Use libc's vDSO-backed clock when available. Resolve it once per
// process, separately from any worker or accelerator initialization.
// Both paths use CLOCK_MONOTONIC with the same millisecond truncation.
import "math.flex";
global ch_libc=0;
global ch_clock=0;
fn cad_clock_open() {
    if !ch_libc {
        ch_libc=ffi_open("libc.so.6");
        if ch_libc {ch_clock=ffi_symbol(ch_libc,"clock_gettime");}
    }
    // Geometry budgets are checked by the owner thread. A process
    // slot survives arena resets, with no allocation in hot checks.
    if ch_clock && !cg_timespec {
        let p=alloc(16);if p<=0 {return 0;}
        cg_timespec=p;
    }
    cg_clock=ch_clock;
    return cg_clock!=0;
}
