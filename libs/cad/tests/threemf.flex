import "cad/threemf.flex";

fn main() {
    cg_begin();
    let vertices=m_take(24);let ids=m_take(24);let i=0;
    while i<3 {store64(vertices+i*8,cg_v(i*1000000,0,0));store64(ids+i*8,0);i=i+1;}
    let xml=m_buffer();
    let one=j_parse("{\"triangles\":[2,0,1,1,0,2]}");
    let two=j_parse("{\"triangles\":[1,2,0]}");
    m_assert(mf_object(xml,one,1,vertices,3,ids),"first 3MF object");
    m_assert(load64(ids+16)==3 && load64(ids)==4 && load64(ids+8)==5,"first-use numbering");
    xml=m_buffer();
    m_assert(mf_object(xml,two,2,vertices,3,ids),"shared vertex table");
    m_assert(m_eq(m_data(xml),"<object type=\"model\" id=\"2\" name=\"\"><mesh><vertices>\n<vertex x=\"1.000000\" y=\"0.000000\" z=\"0.000000\"/>\n<vertex x=\"2.000000\" y=\"0.000000\" z=\"0.000000\"/>\n<vertex x=\"0.000000\" y=\"0.000000\" z=\"0.000000\"/>\n</vertices><triangles>\n<triangle v1=\"0\" v2=\"1\" v3=\"2\"/>\n</triangles></mesh></object>\n"),"independent object numbering");
    m_assert(!mf_object(xml,j_parse("{\"triangles\":[3,1,2]}"),3,vertices,3,ids) && cg_error,"reject invalid vertex");
    cg_begin();
    m_assert(!mf_object(xml,j_parse("{\"triangles\":[2,1]}"),4,vertices,3,ids) && cg_error,"reject incomplete triangle");
    return 0;
}
