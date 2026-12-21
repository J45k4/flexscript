// Q20 world coordinates. Project the centre onto the ray, then solve the
// near root of the sphere intersection. Signed division rounds toward zero.
fn rt_root(square) {
    let r=0;let bit=1048576;
    while bit>0 {
        let v=r+bit;
        if v*v<=square {r=v;}
        bit=bit>>1;
    }
    return r;
}
// Nearest cell for a point within +/- 400 units. Positive bias allows
// logical shifts. A boundary error <0.005 cannot miss a radius-1.24 hull.
fn rt_cell(p,recip) {
    return (((p+519045120)*recip+549755813888)>>40);
}
fn rt_query(x,y,z,dx,dy,dz) {
    // Offset by 495 units (33 X/Z cells, 45 Y cells) before rounding.
    // Every hit is within 3 + 1.24 units of a sample along the ray.
    let t=6;
    while t<=360 {
        let a=rt_cell(x+t*dx,69905)-33;
        let b=rt_cell(y+t*dy,95325)-45;
        let c=rt_cell(z+t*dz,69905)-33;
        if a< -19 || a>19 || b< -9 || b>9 || c< -9 || c>9 {return 0;}
        if a!=0 || b!=0 || c!=0 {
            let px=a*15728640-x;let py=b*11534336-y;let pz=c*15728640-z;
            let along=(px*dx+py*dy+pz*dz)/1048576;
            let u=along*dx/1048576-px;
            let v=along*dy/1048576-py;
            let w=along*dz/1048576-pz;
            let disc=1300234*1300234-u*u-v*v-w*w;
            if disc>=0 && along>0 {
                let root=rt_root(disc);
                let nx=u-root*dx/1048576;
                let ny=v-root*dy/1048576;
                let nz=w-root*dz/1048576;
                // Pack the cell and signed Q13 normal components in one word.
                return (a+32)|((b+16)<<6)|((c+16)<<11)|
                    ((nx/128+16384)<<16)|((ny/128+16384)<<32)|((nz/128+16384)<<48);
            }
        }
        t=t+6;
    }
    return 0;
}
// A second query tests whether the neighbouring hull can see the planet
// along the specular reflection. Store its blocker relative to that hull.
fn rt_paths(ray) {
    let dx=load64(ray+24);let dy=load64(ray+32);let dz=load64(ray+40);
    let hit=rt_query(load64(ray),load64(ray+8),load64(ray+16),dx,dy,dz);
    if !hit {return 0;}
    let x=(((hit>>16)&65535)-16384)*128;
    let y=(((hit>>32)&65535)-16384)*128;
    let z=(((hit>>48)&65535)-16384)*128;
    let ix=((x+1310720)*102)>>23;
    let iy=((y+1310720)*102)>>23;
    let iz=((z+1310720)*102)>>23;
    let path=(hit&65535)|(ix<<16)|(iy<<21)|(iz<<26);
    let f=2*(x*dx+y*dy+z*dz)/1612290;
    let rx=dx-x*f/1048576;let ry=dy-y*f/1048576;let rz=dz-z*f/1048576;
    if (-436693*rx-873387*ry-382107*rz)/1048576>713032 {
        let blocker=rt_query(x,y,z,rx,ry,rz);
        path=path|(1<<31)|((blocker&65535)<<32);
    }
    return path;
}
fn kernel(index,input,output,count) {
    let ray=input+index*48;
    store64(output+index*8,rt_paths(ray));
    return 0;
}
fn main(){return 78;}
