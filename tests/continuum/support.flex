import "../../libs/test.flex";
import "../../libs/physics/continuum/surface.flex";

fn ct_near(value,expected,tolerance,msg) {
    return ft_ok(f64_is_finite(value) && f64_le(f64_magnitude(f64_sub(value,expected)),tolerance),msg);
}
fn ct_eq(value,expected,msg) { return ct_near(value,expected,fem_ratio(1,100000000),msg); }
fn ct_vec(p,x,y,z,msg) {
    ct_eq(load64(p),x,msg); ct_eq(load64(p+8),y,msg); ct_eq(load64(p+16),z,msg); return 0;
}
fn ct_triangle(w,m,t) {
    let a=fem_add_node(w,0,0,0);
    let b=fem_add_node(w,fem_one(),0,0);
    let c=fem_add_node(w,0,fem_one(),0);
    return fem_add_shell(w,a,b,c,t,m);
}
fn ct_tet(w,m) {
    let a=fem_add_node(w,0,0,0);
    let b=fem_add_node(w,fem_one(),0,0);
    let c=fem_add_node(w,0,fem_one(),0);
    let d=fem_add_node(w,0,0,fem_one());
    return fem_add_tet(w,a,b,c,d,m);
}
fn ct_force_balance(w) {
    let total=alloc(72); let i=0;
    while i<fem_node_count(w) {
        let p=fem_node(w,i);
        fem_axpy(total,fem_one(),p+48);
        fem_axpy(total+24,fem_one(),fem_cross(total+48,p,p+48));
        i=i+1;
    }
    ct_vec(total,0,0,0,"net internal force");
    ct_vec(total+24,0,0,0,"net internal torque");
    return 0;
}
fn ct_angular(w,out) {
    let scratch=out+24;
    fem_vec(out,0,0,0); let i=0;
    while i<fem_node_count(w) {
        let p=fem_node(w,i);
        fem_axpy(out,fem_mass(p),fem_cross(scratch,p,p+24));
        i=i+1;
    }
    i=0;
    while i<fem_body_count(w) {
        let b=fem_body(w,i);
        if load64(b+144) && load64(b+112) {
            fem_axpy(out,load64(b+104),fem_cross(scratch,b,b+24));
            fem_axpy(out,f64_div(fem_one(),load64(b+128)),b+48);
        }
        i=i+1;
    }
    return out;
}
