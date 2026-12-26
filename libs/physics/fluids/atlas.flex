import "air.flex";

// Portable input to plume-fragment.seta. The simulation owns no GPU
// resources. A renderer can reconstruct the fine grid at any fraction
// of the last fixed step, including after a seek or a missed frame.
//
// The first 64 bytes are lower cell XYZ, extent XYZ, refinement, reserved.
// Each row has five XZ slices of smoke/heat/fuel/open, then five of
// velocity/face bits. Upload the used rectangle to a 1024 x 512 RGBA8
// texture. The outputs pack six slices per row in 1024 x 1024 targets.
fn air_atlas() {return alloc(64+100*100*20*8);}
fn air_atlas_width(a) {return load64(a+24)*10;}
fn air_atlas_height(a) {return load64(a+40)*((load64(a+32)+4)/5);}
fn air_fine_width(a) {return load64(a+24)*6*load64(a+48);}
fn air_fine_height(a) {return load64(a+40)*((load64(a+32)*load64(a+48)+5)/6)*load64(a+48);}
fn air_visible(c) {
    let q=air_gas(c)|air_history(c);
    return gas_smoke(q)>=12 || gas_energy(q)>=405 || gas_fuel(q)>=48;
}
fn air_atlas_bounds(s,a) {
    store64(a+48,0);
    if !s || air_width(s)>100 || air_depth(s)>100 || air_height(s)>18 {return 0;}
    let x=100;let y=100;let z=100;let u=0;let v=0;let w=0;
    let dx=air_dz(s)/32;let dy=air_dy(s)/32;
    let i=0;
    while i<air_count(s) {
        let c=air_active(s,i);
        if air_visible(c) {
            let j=air_index(s,c);
            let cx=j%dx-1;let cy=j/dy-1;let cz=j%dy/dx-1;
            x=gas_min(x,cx-2);y=gas_min(y,cy-2);z=gas_min(z,cz-2);
            u=gas_max(u,cx+3);v=gas_max(v,cy+3);w=gas_max(w,cz+3);
        }
        i=i+1;
    }
    if !v {return 0;}
    x=gas_max(0,x);y=gas_max(0,y);z=gas_max(0,z);
    let nx=gas_min(air_width(s),u)-x;let ny=gas_min(air_height(s),v)-y;let nz=gas_min(air_depth(s),w)-z;
    store64(a,x);store64(a+8,y);store64(a+16,z);
    store64(a+24,nx);store64(a+32,ny);store64(a+40,nz);
    // Keep a large fire or distant simultaneous sources within the same
    // fill budget. Resolution never depends on the viewer or frame rate.
    let scale=4;
    while scale>1 && (scale*ny>36 || scale*gas_max(nx,nz)>170 || nx*ny*nz*scale*scale*scale>240000) {
        scale=scale-1;
    }
    store64(a+48,scale);return scale;
}
fn air_byte(old,current,t,unit) {
    return gas_min(255,(old*(256-t)+current*t+unit*128)/(unit*256));
}
fn air_atlas_pack(s,a,t) {
    if !load64(a+48) || t<0 || t>256 {return 0;}
    let w=load64(a+24);let h=load64(a+32);let d=load64(a+40);
    let dz=air_dz(s);let dy=air_dy(s);
    let origin=air_at(s,load64(a),load64(a+8),load64(a+16));
    let sy=0;
    while sy<h {
        let z=0;
        while z<d {
            let c=origin+sy*dy+z*dz;
            let p=a+64+4*w*((sy/5*d+z)*10+sy%5);
            let end=p+4*w;
            while p<end {
                let x=load8(c+1);let y=load8(c+2);let f=load8(c+3);
                let b=p+20*w;
                if (x&y&f)==255 {store8(p+3,255);store8(b+3,7);}
                else {
                    store8(p+3,gas_max(x,gas_max(y,f)));
                    store8(b+3,(x>0)+2*(y>0)+4*(f>0));
                }
                // Between distant sources most cells are empty. Preserve
                // incoming staggered flux at the rim of a moving cloud.
                if load8(c) {
                    let q=air_gas(c);let r=air_history(c);
                    store8(p,air_byte(gas_smoke(r),gas_smoke(q),t,16));
                    store8(p+1,air_byte(gas_energy(r),gas_energy(q),t,32));
                    store8(p+2,air_byte(gas_fuel(r),gas_fuel(q),t,6));
                }else {store8(p,0);store8(p+1,0);store8(p+2,0);}
                let v=air_flow(c);let left=air_flow(c-32);let down=air_flow(c-dy);let front=air_flow(c-dz);
                if v|left|down|front {
                    store8(b,128+(gas_u(v)+gas_u(left))/64);
                    store8(b+1,128+(gas_v(v)+gas_v(down))/64);
                    store8(b+2,128+(gas_w(v)+gas_w(front))/64);
                }else {store8(b,128);store8(b+1,128);store8(b+2,128);}
                c=c+32;p=p+4;
            }
            z=z+1;
        }
        sy=sy+1;
    }
    // Clear unused tiles in the final row. GPU captures and fixtures can
    // then compare or serialize the complete rectangle byte for byte.
    while sy%5 {
        let z=0;
        while z<d {
            let p=a+64+4*w*((sy/5*d+z)*10+sy%5);let end=p+4*w;
            while p<end {
                let n=0;
                while n<4 {store8(p+n,0);store8(p+20*w+n,0);n=n+1;}
                p=p+4;
            }
            z=z+1;
        }
        sy=sy+1;
    }
    return 1;
}
