// Execute the production checked-ABI encoders with a bounded byte writer.
// The three state symbols are resolved image offsets here. The ELF suite
// separately verifies relocation records and the final displacement writer.
import "../native-safety-core.flex";
import "../native-guard.flex";

global output_size=0;
global baremetal_target=0;
global nx_failure=0;
global nx_entry=0;
fn emit(b) {store8(output_size,b);output_size=output_size+1;return 0;}
fn emit32(n) {emit(n);emit(n>>8);emit(n>>16);emit(n>>24);return 0;}
fn nx_ref(symbol) {
    nx_store_disp(output_size,output_size,symbol);
    output_size=output_size+4;
    return 0;
}
fn sf_begin(data) {
    output_size=8192;nx_failure=4096;
    nm_directory=data+8;nm_next=data+16;nm_depth=data+24;
    return 0;
}
fn sf_3(p) {return load8(p)|(load8(p+1)<<8)|(load8(p+2)<<16);}
fn sf_4(p) {return sf_3(p)|(load8(p+3)<<24);}
fn sf_target(p) {return p+4+((sf_4(p)<<32)>>32);}
fn sf_failure(p,op) {
    let target=sf_target(p+2);
    return load8(p)==15 && load8(p+1)==op && target==4096;
}
