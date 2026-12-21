// Independent integer ray/triangle test. Coordinates have eight fractional
// bits and ray components are in sixteenths of a pixel. Compare only stable
// interior/exterior samples. The GPU snaps projected vertices to 1/256 px.
fn rt_ray(p,x,y,z) {
    let a=load64(p)>>8;let b=load64(p+8)>>8;let c=load64(p+16)>>8;
    let u=(load64(p+24)>>8)-a;let v=(load64(p+32)>>8)-b;let w=(load64(p+40)>>8)-c;
    let s=(load64(p+48)>>8)-a;let t=(load64(p+56)>>8)-b;let r=(load64(p+64)>>8)-c;
    let i=y*r-z*t;let j=z*s-x*r;let k=x*t-y*s;
    let det=u*i+v*j+w*k;
    if !det {return 0;}
    let q= -(a*i+b*j+c*k);
    let e=c*v-b*w;let f=a*w-c*u;let g=b*u-a*v;
    let h=x*e+y*f+z*g;let d=s*e+t*f+r*g;
    if det<0 {det= -det;q= -q;h= -h;d= -d;}
    return q>=0 && h>=0 && q+h<=det && -z*d*4>=det;
}
fn rt_random(seed) {return (seed*1664525+1013904223)&4294967295;}
fn rt_reference(c,w) {
    rt_scene(w);let tri=h_take(80);store64(tri+72,1);
    let m=rt_host_mesh(tri,1);
    scene_instance(w,m,0,0,0,0,65536);
    let seed=993424;let sample=0;let hits=0;let skipped=0;
    // Thousands of dispatches also wrap the HSA packet and argument rings.
    while sample<1024 {
        let j=0;
        while j<9 {
            seed=rt_random(seed);
            let v=((seed>>17)&4095)-2048;
            if j%3==2 {v=v-750;}
            store64(tri+j*8,v*256);j=j+1;
        }
        rt_show(c,w,67,49);
        let i=0;
        while i<67*49 {
            let x=(i%67-33)*16;let y=(24-i/67)*16;let z= -49*16;
            let expected=rt_ray(tri,x,y,z);
            if expected!=rt_id(i) {
                let edge=expected!=rt_ray(tri,x+1,y,z) || expected!=rt_ray(tri,x-1,y,z)
                    || expected!=rt_ray(tri,x,y+1,z) || expected!=rt_ray(tri,x,y-1,z);
                h_assert(edge,"clipped coverage differs from reference ray");skipped=skipped+1;
            }
            hits=hits+expected;i=i+1;
        }
        sample=sample+1;
    }
    h_assert(hits>160000 && skipped<256,"insufficient ray agreement");
    h_print(1,h_cat3("Checked ",h_int(sample*67*49)," camera rays, "));
    h_print(1,h_cat(h_int(skipped)," boundary samples differed.\n"));return 0;
}
