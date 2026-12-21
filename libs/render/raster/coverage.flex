import "barycentric.flex";
import "../materials/sample.flex";

fn rz_keep(q,x,y,d) {
    let o=load64(q+72);
    if load64(o)!=3 || load64(o+184)!=64 {return 1;}
    let tri=load64(q+88)-load64(o+160);
    let attr=load64(o+232)+tri*128;
    let id=load64(o+8);if !id {id=(load64(attr+120)&65535)+load64(o+248);}
    let w=gpu_launch_word(2);
    if id<=0 || id>load64(w+536) {return 0;}
    let m=load64(w+360)+id*96;
    if load64(m+72)>=0 || !(load64(m+80)&3) {return 1;}
    let seed=y*gpu_launch_word(0)+x+load64(o+16)*5719+tri*109;
    return mt_keep(m,attr,rz_bary(q,x,y,gpu_f32_rcp_approx(d)),seed);
}

// Each lane owns its Z buffer for one pixel. Signed 64-bit edge equations
// in Q8 pixels give exact, watertight top-left coverage. The positive IEEE
// bits of reciprocal depth order monotonically from far to near.
fn rz_cover(q,x,y) {
    let a=load64(q);let b=load64(q+8);let c=load64(q+16);
    let area=load64(q+24);let dc=load64(q+40);
    x=x-rz_x(a);y=y-rz_y(a);
    let eb=x*rz_y(c)-y*rz_x(c);let ec=y*rz_x(b)-x*rz_y(b);
    let ea=area-eb-ec;
    if ((ea-((dc>>32)&1))|(eb-((dc>>33)&1))|(ec-(dc>>34)))<0 {return 0;}
    let ab=load64(q+32);
    return gpu_f32_add(rz_weight(ab,ea),gpu_f32_add(rz_weight(ab>>32,eb),rz_weight(dc,ec)));
}
