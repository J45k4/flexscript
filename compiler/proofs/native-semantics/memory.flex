// The emitter proofs and executable ELF reader fetch from byte memory.
// The generated equivalence roots supply the same aligned words through
// a finite read-only table of linked image offsets.
import "machine.flex";

fn ns_chunk(addr) {return load64(addr);}
fn ns_fetch8(addr) {return load8(addr);}
fn ns_fetch64(addr) {return load64(addr);}
