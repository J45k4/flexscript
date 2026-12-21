// Signed volume and uniform-density centroid for closed, oriented shards.
// Use a nearby origin to limit cancellation on translated meshes and the
// standard Flexscript binary64 routines for the high-order moments.
import "../../lib/f64.flex";
import "core.flex";

fn gx_moment(sum,weight,x) {return f64_add(sum,f64_mul(weight,f64_from_i64(x)));}
fn geo_mass(m,out) {
    if !geo_count(m) || !out {return 0;}
    let origin=geo_triangles(m);let ox=load64(origin);let oy=load64(origin+8);let oz=load64(origin+16);
    let total=0;let mx=0;let my=0;let mz=0;let i=0;
    while i<geo_count(m) {
        let t=geo_triangle(m,i);
        let a=load64(t)-ox;let b=load64(t+8)-oy;let c=load64(t+16)-oz;
        let x=load64(t+24)-ox;let y=load64(t+32)-oy;let z=load64(t+40)-oz;
        let u=load64(t+48)-ox;let v=load64(t+56)-oy;let w=load64(t+64)-oz;
        let det=gx_moment(0,f64_from_i64(y*w-z*v),a);
        det=gx_moment(det,f64_from_i64(z*u-x*w),b);
        det=gx_moment(det,f64_from_i64(x*v-y*u),c);
        total=f64_add(total,det);
        mx=gx_moment(mx,det,a+x+u);my=gx_moment(my,det,b+y+v);mz=gx_moment(mz,det,c+z+w);
        i=i+1;
    }
    if !f64_magnitude(total) {return 0;}
    let denom=f64_mul(total,f64_from_i64(4));
    let cx=ox+f64_to_i64_round(f64_div(mx,denom));
    let cy=oy+f64_to_i64_round(f64_div(my,denom));
    let cz=oz+f64_to_i64_round(f64_div(mz,denom));
    if !gx_xyz_ok(cx,cy,cz) {return 0;}
    store64(out,f64_to_i64_round(f64_div(total,f64_from_i64(25769803776))));
    gx_xyz(out+8,cx,cy,cz);return 1;
}
