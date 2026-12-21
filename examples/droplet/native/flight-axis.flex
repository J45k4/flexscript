// Canonical impact is +X. At the ends of rows, use the incoming Y or Z leg.
// Forward and inverse are the same signed permutation.
fn hull_x(id,x,y,z) {
    if id>0 && id%200==0 {return -z;}
    if id>0 && id%20==0 {if (id/200)&1 {return y;}return -y;}
    if (id/20)&1 {return -x;}return x;
}
fn hull_y(id,x,y) {
    if id>0 && id%20==0 && id%200!=0 {if (id/200)&1 {return x;}return -x;}
    if id&1 {return -y;}return y;
}
fn hull_z(id,x,z) {if id>0 && id%200==0 {return -x;}return z;}
