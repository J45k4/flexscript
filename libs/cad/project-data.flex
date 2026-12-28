// Shared by the headless project readers, slicer and mechanical reports.
import "project.flex";

fn cad_clear_bytes(p,n) {
    let i=0;
    while i+8<=n {store64(p+i,0);i=i+8;}
    while i<n {store8(p+i,0);i=i+1;}
    return p;
}

fn cad_clamp_int(value,low,high) {
    if value<low {return low;}if value>high {return high;}return value;
}

fn cad_part_material(part) {
    let material=j_string(part,"material");
    if m_len(material) {return material;}
    return j_string(j_get(part,"data"),"material");
}

fn cad_mm_vector(x,y,z) {
    let v=j_array();
    j_add(v,0,cg_json_number(x));j_add(v,0,cg_json_number(y));j_add(v,0,cg_json_number(z));
    return v;
}

// Own a string across m_reset(). The caller must release it with cad_text_drop.
fn cad_text_keep(text) {
    let n=m_len(text);let ptr=alloc(n+25);
    m_assert(ptr>0,"Cannot allocate saved CAD text");
    store64(ptr+16,n);m_copy(ptr+24,text,n+1);return ptr;
}
fn cad_text_drop(ptr) {return syscall(11,ptr,load64(ptr+16)+25,0,0,0,0);}
