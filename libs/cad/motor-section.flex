// Planar cut of an indexed solid. Endpoints are paired by edge crossing
// direction, which preserves the relative signs of holes and outer loops.
// The cut contains at most 8192 segments. Coordinates returned in mm.
import "drive-common.flex";

fn drv_section_cross(ax,ay,bx,by) {return f64_sub(f64_mul(ax,by),f64_mul(ay,bx));}
fn drv_section_cut(body,center,k,z,segments,area) {
    let count=0;let x=(k+8)%24;let y=(k+16)%24;let total=0;
    let tri=load64(body+16);let end=tri+load64(body+24);
    while tri<end {
        if load64(tri+72+k)<=z && z<load64(tri+96+k) {
            if count>=8192 {return 0;}
            let edge=segments+32*count;let a=tri+48;let b=tri;let hits=0;
            while b<tri+72 {
                let za=load64(a+k);let zb=load64(b+k);
                if (za<=z && zb>z) || (zb<=z && za>z) {
                    let p=edge;if zb<za {p=p+16;}
                    let t=cad_f64_frac(z-za,zb-za);let j=0;
                    while j<2 {
                        let axis=x;if j {axis=y;}
                        let d=drv_i(load64(a+axis)-load64(center+axis));
                        let delta=f64_mul(t,drv_i(load64(b+axis)-load64(a+axis)));
                        store64(p+8*j,drv_ratio(f64_add(d,delta),1000000));j=j+1;
                    }
                    hits=hits+1;
                }
                a=b;b=b+24;
            }
            if hits==2 {
                let cross=drv_section_cross(load64(edge),load64(edge+8),load64(edge+16),load64(edge+24));
                total=f64_add(total,cross);count=count+1;
            }
        }
        tri=tri+144;
    }
    store64(area,drv_ratio(total,2));
    return count;
}

// Intersect the actual section with a probe circle. Sort entry and exit
// angles, retaining both roots when a chord dips through the circle.
fn drv_section_angles(segments,count,radius,angles,sign) {
    let i=0;let n=0;
    while i<count {
        let v=segments+32*i;let x=load64(v);let y=load64(v+8);
        let dx=f64_sub(load64(v+16),x);let dy=f64_sub(load64(v+24),y);
        let a=f64_add(drv_sq(dx),drv_sq(dy));
        let b=f64_add(f64_mul(x,dx),f64_mul(y,dy));
        let c=f64_sub(f64_add(drv_sq(x),drv_sq(y)),drv_sq(radius));
        let disc=f64_sub(drv_sq(b),f64_mul(a,c));
        if f64_gt(disc,0) && f64_gt(a,0) {
            let side= -1;
            while side<=1 {
                let t=f64_div(f64_sub(drv_scale(f64_sqrt(disc),side),b),a);
                if f64_ge(t,0) && f64_lt(t,cad_f64_one()) {
                    if n>=720 {return 0;}
                    let px=f64_add(x,f64_mul(dx,t));let py=f64_add(y,f64_mul(dy,t));
                    let theta=f64_atan2(py,px);let j=n;
                    while j>0 && f64_gt(load64(angles+(j-1)*16),theta) {
                        store64(angles+16*j,load64(angles+(j-1)*16));
                        store64(angles+16*j+8,load64(angles+(j-1)*16+8));j=j-1;
                    }
                    store64(angles+16*j,theta);store64(angles+16*j+8,sign*side);n=n+1;
                }
                side=side+2;
            }
        }
        i=i+1;
    }
    return n;
}
fn drv_section_outer(segments,count,theta) {
    let x=f64_cos(theta);let y=f64_sin(theta);let r=0;let i=0;
    while i<count {
        let v=segments+32*i;let a=load64(v);let b=load64(v+8);
        let u=load64(v+16);let w=load64(v+24);
        let left=drv_section_cross(x,y,a,b);let right=drv_section_cross(x,y,u,w);
        if (f64_le(left,0) && f64_gt(right,0)) || (f64_gt(left,0) && f64_le(right,0)) {
            let d=f64_div(drv_section_cross(a,b,u,w),f64_sub(right,left));r=cad_f64_max(r,d);
        }
        i=i+1;
    }
    return r;
}
fn drv_section_measure(st,center,k,z,bore,tip,result) {
    let seg=drv_zeros(8192*32);let area=drv_zeros(8);let angles=drv_zeros(720*16);
    let count=drv_section_cut(st,center,k,z,seg,area);
    if !count || !cad_f64_abs(load64(area)) {return 0;}
    let sign=1;if f64_lt(load64(area),0) {sign= -1;}
    // Open radial slots only. Check both spacing and opening regularity.
    let radius=f64_add(bore,f64_mul(f64_sub(tip,bore),cad_f64_frac(7,10)));
    let n=drv_section_angles(seg,count,radius,angles,sign);if n<6 || n%2 {return 0;}
    let slots=n/2;let pitch=drv_ratio(drv_tau(),slots);
    let i=0;let span=0;let root=0;let max=0;let min=tip;
    while i<n {
        let a=angles+16*i;let b=angles+16*((i+1)%n);let c=angles+16*((i+2)%n);
        if load64(a+8)==load64(b+8) {return 0;}
        let period=f64_sub(load64(c),load64(a));if i+2>=n {period=f64_add(period,drv_tau());}
        if f64_gt(cad_f64_abs(f64_sub(period,pitch)),drv_ratio(pitch,100)) {return 0;}
        if load64(a+8)<0 {
            let arc=f64_sub(load64(b),load64(a));if i+1==n {arc=f64_add(arc,drv_tau());}
            let r=drv_section_outer(seg,count,f64_add(load64(a),drv_ratio(arc,2)));
            if f64_lt(r,bore) || f64_ge(r,radius) {return 0;}
            span=f64_add(span,arc);root=f64_add(root,r);
            max=cad_f64_max(max,r);min=cad_f64_min(min,r);
        }
        i=i+1;
    }
    if f64_gt(f64_sub(max,min),drv_ratio(f64_sub(tip,bore),100)) {return 0;}
    store64(result,slots);store64(result+8,drv_ratio(root,slots));
    store64(result+16,f64_div(span,drv_tau()));store64(result+24,cad_f64_abs(load64(area)));
    store64(result+32,radius);return 1;
}
