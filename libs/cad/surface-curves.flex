// Fixed-point interpolation shared by guided lofts and bicubic patches.
import "math.flex";
fn cl_mix_coord(a,b,num,den) {
    // Split the product for the full 10 metre model span.
    let d=b-a;let whole=d/den;
    return a+whole*num+(d-whole*den)*num/den;
}
fn cl_mix(a,b,t) {
    let v=m_take(24);let k=0;
    while k<24 {
        store64(v+k,cl_mix_coord(load64(a+k),load64(b+k),t,1000000));k=k+8;
    }
    return v;
}
fn cl_bezier(a,b,c,d,t) {
    let ab=cl_mix(a,b,t);let bc=cl_mix(b,c,t);let cd=cl_mix(c,d,t);
    return cl_mix(cl_mix(ab,bc,t),cl_mix(bc,cd,t),t);
}
