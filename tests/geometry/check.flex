import "../../scripts/lib/host.flex";
global geometry_checks=0;
fn check(ok,label) {
    h_assert(ok,label);geometry_checks=geometry_checks+1;return 1;
}
fn near(a,b,tolerance) {return a>=b-tolerance && a<=b+tolerance;}
fn checked(suite) {
    h_print(1,h_cat3(suite," passed ",h_int(geometry_checks)));h_print(1," checks\n");return 0;
}
fn vertex(p,x,y,z) {store64(p,x);store64(p+8,y);store64(p+16,z);return p;}
fn face(t,a,b,c,material) {
    h_copy(t,a,24);h_copy(t+24,b,24);h_copy(t+48,c,24);store64(t+72,material);return t;
}
// Counter-clockwise seen from outside. Every box side has a unique ID.
fn box_faces(r) {
    let triangles=h_take(12*80);let q=h_take(96);let side=0;
    while side<6 {
        let w=side/2*8;let u=(w+8)%24;let v=(w+16)%24;
        if !(side&1) {let k=u;u=v;v=k;}
        let j=0;while j<4 {
            let p=q+j*24;
            store64(p+w,(2*(side&1)-1)*r);
            store64(p+u,(2*(j==1 || j==2)-1)*r);
            store64(p+v,(2*(j>1)-1)*r);
            j=j+1;
        }
        let t=triangles+side*160;
        face(t,q,q+24,q+48,side+1);face(t+80,q,q+48,q+72,side+1);
        side=side+1;
    }
    return triangles;
}
