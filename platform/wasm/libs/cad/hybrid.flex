// The browser host has no native callbacks or HSA runtime. The shared CAD
// library defaults to CPU, including the identical geometry and budgets.
import "compute.flex";
fn cad_compute_open(mode,directory) {return m_eq(mode,"auto") || m_eq(mode,"cpu");}
fn cad_compute_close() {return 0;}
fn cad_compute_probe() {return cad_compute_stats();}
