import "grid.flex";
// Coherent detail on the solver grid. Displace the sample rather than
// the image, so the far side of the plume and its reflection agree.
// Domain coordinates come from the gas, never the projected silhouette.
fn pt_lattice(x,y,z) {
    let a=(x>>12)+(y>>12)*3889+(z>>12)*119983;
    let u=pt_ease(x&4095);let v=pt_ease(y&4095);let k=pt_ease(z&4095);
    let b=pt_lerp(pt_lerp(film_hash(a),film_hash(a+1),u),pt_lerp(film_hash(a+3889),film_hash(a+3890),u),v);
    a=a+119983;
    return pt_lerp(b,pt_lerp(pt_lerp(film_hash(a),film_hash(a+1),u),pt_lerp(film_hash(a+3889),film_hash(a+3890),u),v),k);
}
fn pt_turbulence(x,y,z,clock) {
    y=y-clock*12;z=z-clock*27;
    let sum=0;let amp=2200;let i=0;
    while i<4 {
        let v=pt_lattice(x,y,z)-2048;
        sum=sum+((v*amp)>>12);
        let b=(x*7-y*4)>>2;
        y=((x*4+y*7)>>2)+178973;x=z*2-32151;z=b-38107;
        amp=amp*11>>4;i=i+1;
    }
    return sum;
}
fn pt_detail(w,f,x,y,z,n) {
    let q=load64(w+504);
    if !q || !(f&4294967295) {return f;}
    let time=q>>16;let strength=q&65535;
    let a=pt_ratio(x*14,n);let b=pt_ratio(y*14,n);let c=pt_ratio(z*14,n);
    let v=pt_turbulence(a,b,c,time)*strength>>12;
    let r=pt_turbulence(c+23945,a+989,b+95201,time)*strength>>12;
    // Higher frequencies are advected by the broad eddies, giving a
    // folded flame front without changing the bulk buoyancy or source.
    let curl=pt_turbulence(a*5+(r<<1),b*5+v,c*5-v,time*4);
    let swirl=pt_lattice(a*19+v*5,b*19+curl*3,c*19-time*490)-2048;
    let fold=(curl*strength>>12)+(swirl>>2);
    let k=pt_gas(w,x+v*5+fold*2,y+r*5-fold,z+(r-v)*3+fold*2);
    let density=pt_clamp(3940+v*3+r+fold*4,190,10300);
    let heat=pt_clamp(3220+v*3-r*3-fold*5,0,8630);
    return film_sat((k&65535)*density>>12)|(film_sat(((k>>16)&65535)*heat>>12)<<16);
}
fn pt_transfer(f,opacity,heat) {
    let energy=pt_clamp(((f>>16)&65535)-655,0,10400);
    let emission=pt_min(65535,(energy*energy*heat)>>24);
    let amber=pt_min(65535,(emission*energy)>>14);
    let blue=pt_min(65535,(amber*energy*3)>>16);
    return film_pack((opacity*135>>12)+emission*2,(opacity*148>>12)+amber,(opacity*182>>12)+blue);
}
