import "../../../lib/f64-math.flex";
// Host sampling. All ray parameters are rounded to Q20 once, before upload.
fn q20(x) {return f64_to_i64_nearest(f64_mul(x,f64_from_i64(1048576)));}
fn unit(x) {return f64_div(f64_from_i64(x),f64_from_i64(1048576));}
fn angle(a,b) {return f64_mul(0x400921fb54442d18,f64_div(f64_from_i64(a),f64_from_i64(b)));}
fn length2(x,y) {return q20(f64_sqrt(f64_add(f64_mul(unit(x),unit(x)),f64_mul(unit(y),unit(y)))));}
fn rt_basis(p,x,y,z) {
    let len=length2(x,y);
    let u= -y*1048576/len;let v=x*1048576/len;
    store64(p,x);store64(p+8,y);store64(p+16,z);
    store64(p+24,u);store64(p+32,v);
    store64(p+40,-z*v/1048576);store64(p+48,z*u/1048576);store64(p+56,len);
    return 0;
}
fn rt_ray(p,n,b,c,u,v) {
    let i=0;
    while i<3 {
        store64(p+8*i,load64(n+8*i)*1241/1000);
        let d=load64(b+8*i)*c+load64(b+40+8*i)*v;
        if i<2 {d=d+load64(b+24+8*i)*u;}
        store64(p+24+8*i,d/1048576);
        i=i+1;
    }
    return 0;
}
fn rt_energy(n,b,power) {
    let d=load64(n)*load64(b)+load64(n+8)*load64(b+8)+load64(n+16)*load64(b+16);
    if d<0 {return 0;}
    return (d*power)>>40;
}
fn rt_samples(rays,energy) {
    let sun=alloc(64);let planet=alloc(64);let n=alloc(64);
    rt_basis(sun,761888,563588,-448783);
    rt_basis(planet,-436693,-873387,-382107);
    // The polar strata are shared across texels. Only the azimuth rotates.
    let strata=alloc(192*16);
    let sample=0;
    while sample<192 {
        let t=f64_div(f64_from_i64(2*(sample%64)+1),f64_from_i64(128));
        let cosine=f64_sub(0x3ff0000000000000,f64_mul(t,f64_div(f64_from_i64(72),f64_from_i64(1000000))));
        if sample>=64 {cosine=f64_sub(0x3ff0000000000000,f64_mul(t,f64_div(f64_from_i64(32),f64_from_i64(100))));}
        if sample>=128 {cosine=f64_sqrt(t);}
        store64(strata+sample*16,q20(cosine));
        store64(strata+sample*16+8,q20(f64_sqrt(f64_sub(0x3ff0000000000000,f64_mul(cosine,cosine)))));
        sample=sample+1;
    }
    let k=0;
    while k<4096 {
        let az=angle(2*(k%64)-63,64);let lat=angle(2*(k/64)-63,128);
        let cl=f64_cos(lat);
        rt_basis(n,q20(f64_mul(cl,f64_cos(az))),q20(f64_mul(cl,f64_sin(az))),q20(f64_sin(lat)));
        store64(energy+k*8,rt_energy(n,sun,6554)|(rt_energy(n,planet,3985)<<16));
        let j=0;
        while j<64 {
            let a=angle((j*648056+((k*747796405+2891336453)&1048575))&1048575,524288);
            let u=q20(f64_cos(a));let v=q20(f64_sin(a));
            let group=0;
            while group<3 {
                let b=sun;
                if group==1 {b=planet;}
                if group==2 {b=n;}
                let slot=group*64+j;
                let radius=load64(strata+slot*16+8);
                rt_ray(rays+(slot*4096+k)*48,n,b,load64(strata+slot*16),radius*u/1048576,radius*v/1048576);
                group=group+1;
            }
            j=j+1;
        }
        k=k+1;
    }
    return 0;
}
fn rt_uv_table(table) {
    let i=0;
    while i<32768 {
        let x=(i&31)*2-31;let y=((i>>5)&31)*2-31;let z=(i>>10)*2-31;
        let a=f64_atan2(f64_from_i64(y),f64_from_i64(x));
        let b=f64_atan2(f64_from_i64(z),f64_sqrt(f64_from_i64(x*x+y*y)));
        let u=f64_to_i64_trunc(f64_add(f64_from_i64(32),f64_div(a,angle(1,32))));
        let v=f64_to_i64_trunc(f64_add(f64_from_i64(32),f64_div(b,angle(1,64))));
        store64(table+i*8,v*64+(u&63));
        i=i+1;
    }
    return 0;
}
