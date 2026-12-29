import "cad/pcad-read.flex";
import "cad/electrical/review.flex";

fn read_roundtrip() {
    let source=j_parse(m_read_file("libs/cad/tests/fixtures/sensor-continuity.pcad"));
    j_add(source,"extra",j_parse("[null,false,true,-16,47,-17,48,5000000000,-5000000000,1.6000,\"ä Ω\",{},[]]"));
    let expected=j_encode(source);let bytes=cad_project_pcad(source);m_assert(bytes,cg_error);
    let p=load64(bytes);let n=load64(bytes+8);
    let result=cad_pcad_decode(p,n);m_assert(result,cg_error);
    m_assert(m_eq(expected,j_encode(result)),"PCAD binary exchange preserves order, signed integers, strings and decimal spelling");
    let r=pcad_electrical_check(result);
    m_assert(m_eq(j_string(r,"status"),"checks_passed") && m_eq(j_string(j_get(r,"continuity"),"status"),"checks_passed"),j_encode(r));
    m_assert(!cad_pcad_decode(p,n-1) && cg_error,"Truncated directory");
    let body=load8(p+56);store8(p+56,body^1);
    m_assert(!cad_pcad_decode(p,n) && cg_error,"Changed body checksum");
    store8(p+56,body);
    let entry=p+cad_io_u64(p+16)+32;let offset=cad_io_u64(entry+8);
    cad_io_put_u64(entry,8,n);
    m_assert(!cad_pcad_decode(p,n) && cg_error,"Out-of-bounds document chunk");
    cad_io_put_u64(entry,8,offset);
    m_assert(cad_pcad_decode(p,n) && !cg_error,"A failed decode leaves no state on the next call");
}
fn read_invalid() {
    cg_begin();
    let ir=m_take(8);store64(ir,0);store8(ir+1,7);store8(ir+2,1);store8(ir+3,0);
    m_assert(!cad_io_decode_ir(ir,5) && cg_error,"Missing string in an empty pool");
    cg_begin();store8(ir+2,0);
    m_assert(!cad_io_decode_ir(ir,4) && cg_error,"Trailing bytes after the root");
    cg_begin();store8(ir,1);store8(ir+1,7);
    m_assert(!cad_io_decode_ir(ir,4) && cg_error,"Truncated text");
    cg_begin();store8(ir,128);
    m_assert(!cad_io_decode_ir(ir,1) && cg_error,"Unterminated integer");
    m_assert(!cad_pcad_decode(0,0) && cg_error,"Empty input");
}
fn main(argc,argv) {read_roundtrip();read_invalid();return 0;}
