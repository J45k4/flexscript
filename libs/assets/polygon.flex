// Project a simple polygon onto its dominant plane and cut ears. In contrast
// to a triangle fan, this handles concave OBJ faces and collinear edge points.
// Input corners begin with XYZ. Workspace is 48 bytes per corner, the first
// 24*(n-2) bytes contain triples of original indices on success.
import "core.flex";
fn ax_turn(a,b,c) {
    return (load64(b)-load64(a))*(load64(c+8)-load64(a+8))-
        (load64(b+8)-load64(a+8))*(load64(c)-load64(a));
}
fn ax_between(a,b,x) {return x>=ax_min(a,b) && x<=ax_max(a,b);}
fn ax_on_line(a,b,p) {
    return ax_between(load64(a),load64(b),load64(p)) && ax_between(load64(a+8),load64(b+8),load64(p+8));
}
fn ax_intersect2(a,b,c,d) {
    let r=ax_turn(a,b,c);let s=ax_turn(a,b,d);let u=ax_turn(c,d,a);let v=ax_turn(c,d,b);
    if !r && ax_on_line(a,b,c) {return 1;}if !s && ax_on_line(a,b,d) {return 1;}
    if !u && ax_on_line(c,d,a) {return 1;}if !v && ax_on_line(c,d,b) {return 1;}
    return ((r>0 && s<0) || (r<0 && s>0)) && ((u>0 && v<0) || (u<0 && v>0));
}
fn ax_ear(points,order,n,i,sign) {
    let a=points+16*load64(order+8*((i+n-1)%n));
    let b=points+16*load64(order+8*i);let c=points+16*load64(order+8*((i+1)%n));
    if ax_turn(a,b,c)*sign<=0 {return 0;}
    let k=0;
    while k<n {
        let v=points+16*load64(order+8*k);
        if v!=a && v!=b && v!=c && ax_turn(a,b,v)*sign>=0 &&
            ax_turn(b,c,v)*sign>=0 && ax_turn(c,a,v)*sign>=0 {return 0;}
        k=k+1;
    }
    return 1;
}
fn ax_polygon(corners,stride,n,work,budget) {
    return ax_polygon_axis(corners,stride,n,work,budget,-1);
}
fn ax_polygon_axis(corners,stride,n,work,budget,projection) {
    if n<3 || n>1024 {return 0;}
    let i=2;let found=0;
    while i<n && !found {
        found=ax_face(work,corners,corners+stride,corners+i*stride);i=i+1;
    }
    if !found {return 0;}
    if n==3 {ax_xyz(work,0,1,2);return 1;}
    let axis=0;
    if ax_abs(load64(work+8))>ax_abs(load64(work)) {axis=8;}
    if ax_abs(load64(work+16))>ax_abs(load64(work+axis)) {axis=16;}
    if projection>=0 {axis=projection;}
    let u=(axis+8)%24;let v=(axis+16)%24;let x0=load64(corners+u);let y0=load64(corners+v);
    let extent=0;i=0;
    while i<n {
        let p=corners+stride*i;
        extent=ax_max(extent,ax_max(ax_abs(load64(p+u)-x0),ax_abs(load64(p+v)-y0)));i=i+1;
    }
    // Reserve room in signed i64 for 1024 cross products in the area sum.
    let shift=0;while extent>16777216 {extent=extent>>1;shift=shift+1;}
    let points=work+24*n;let order=points+16*n;i=0;
    while i<n {
        let p=corners+stride*i;
        store64(points+16*i,(load64(p+u)-x0)>>shift);store64(points+16*i+8,(load64(p+v)-y0)>>shift);
        store64(order+8*i,i);i=i+1;
    }
    if load64(budget)<n*n {return 0;}store64(budget,load64(budget)-n*n);
    let area=0;i=0;
    while i<n {
        let a=points+16*i;let b=points+16*((i+1)%n);
        if load64(a)==load64(b) && load64(a+8)==load64(b+8) {return 0;}
        area=area+load64(a)*load64(b+8)-load64(a+8)*load64(b);
        let j=i+2;
        while j<n {
            if (j+1)%n!=i && ax_intersect2(a,b,points+16*j,points+16*((j+1)%n)) {return 0;}
            j=j+1;
        }
        i=i+1;
    }
    if !area {return 0;}let sign=1;if area<0 {sign=-1;}
    i=1;let rejected=0;let triangles=0;
    while n>2 {
        if load64(budget)<n {return 0;}store64(budget,load64(budget)-n);
        if ax_ear(points,order,n,i,sign) {
            ax_xyz(work+24*triangles,load64(order+8*((i+n-1)%n)),load64(order+8*i),load64(order+8*((i+1)%n)));
            triangles=triangles+1;
            let k=i;while k+1<n {store64(order+8*k,load64(order+8*(k+1)));k=k+1;}
            n=n-1;i=i%n;rejected=0;
        }else {i=(i+1)%n;rejected=rejected+1;if rejected>=n {return 0;}}
    }
    return triangles;
}
