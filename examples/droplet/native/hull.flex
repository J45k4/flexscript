import "../../../libs/physics/structure.flex";
import "inspect-hull.flex";
// Two concentric cube-sphere shells. 1000 solver units per host unit,
// 5 ms per tick. The face/index convention is shared with fleet.flex.
fn shard_hash(i) {
    let v=(i*747796405+2891336453)&4294967295;
    v=((v^(v>>16))*277803737)&4294967295;
    return (v^(v>>15))&4095;
}
fn hull_axis(face,u,v,axis,side) {
    if axis==face/2 {if face&1 {return -side;}return side;}
    if axis==(face/2+1)%3 {return u;}return v;
}
fn hull_join(w,i,j,brace) {
    let strength=112+shard_hash(i*173+j)/46;
    let k=48;if brace {k=29;strength=strength*3/4;}
    h_assert(st_link(w,i,j,44,strength,k,42),"hull link");
    return 0;
}
fn hull_build() {
    let w=st_world(1728,16000);
    let corners=alloc(2197*40);let seen=alloc(864*864);
    let i=0;
    while i<2197 {store64(corners+i*40,0);i=i+1;}
    i=0;while i<864*864 {store64(seen+i,0);i=i+8;}
    i=0;
    while i<864 {
        let f=i/144;let u=i%12*2-11;let v=i/12%12*2-11;
        let x=hull_axis(f,u,v,0,12);let y=hull_axis(f,u,v,1,12);let z=hull_axis(f,u,v,2,12);
        let len=st_length(x*10000,y*10000,z*10000);
        let layer=0;
        while layer<2 {
            let r=1240000-layer*206000;
            let scale=r*10000/len;
            let radius=scale*12*10000*84/len/100;
            st_init(w,i+layer*864,x*scale,y*scale,z*scale,radius);
            layer=layer+1;
        }
        hull_join(w,i,i+864,0);
        let c=0;
        while c<4 {
            let a=u+2*(c&1)-1;let b=v+2*(c/2)-1;
            let key=(hull_axis(f,a,b,0,12)+12)/2+13*((hull_axis(f,a,b,1,12)+12)/2)+169*((hull_axis(f,a,b,2,12)+12)/2);
            let slot=corners+key*40;let n=load64(slot);let j=0;
            h_assert(n<4,"cube corner adjacency");
            while j<n {
                let other=load64(slot+8+j*8);
                if !load8(seen+i*864+other) {
                    store8(seen+i*864+other,1);
                    hull_join(w,i,other,0);hull_join(w,i+864,other+864,0);
                    hull_join(w,i,other+864,1);hull_join(w,i+864,other,1);
                }
                j=j+1;
            }
            store64(slot+8+n*8,i);store64(slot,n+1);
            c=c+1;
        }
        i=i+1;
    }
    return w;
}
// Swept projectile travels along +X. The puncture transfers forward momentum
// and drives an expanding pressure pulse into the inner pressure vessel.
fn hull_load(w,t,power,offset) {
    let i=0;
    while i<1728 {
        let p=st_node(w,i);let x=load64(p);let y=load64(p+8);let z=load64(p+16);
        let d=st_length(x,y,z);let radial=st_length(0,y-offset,z);
        let impulse=0;
        if t==0 && radial<365000 {
            let strike=power*(365000-radial)/365000;
            store64(p+24,load64(p+24)+strike*23);
            let lever=st_abs(y-offset)+st_abs(z)+load64(p+48);
            store64(p+80,load64(p+80)-strike*23*z/lever*2500000/load64(p+48));
            store64(p+88,load64(p+88)+strike*23*(y-offset)/lever*2500000/load64(p+48));
            if radial>0 {
                store64(p+32,load64(p+32)+strike*9*(y-offset)/radial);
                store64(p+40,load64(p+40)+strike*9*z/radial);
            }
        }
        if i>=864 && t<55 && d>0 {
            // Arrival time is evaluated in the undeformed configuration.
            let delay=(1240000-x*1034000/d)/110000;
            let age=t-delay;
            if age>=0 && age<32 {
                let flux=power*(32-age)/32;
                // Adiabatic expansion of each sector, gamma = 4/3.
                // V scales as radius cubed. Broken ties vent that sector.
                let radius=d;if radius<950000 {radius=950000;}
                let ratio=1034000*1034000*1000/(radius*radius);
                let intact=load64(p+120)-load64(p+56);
                impulse=flux*ratio*ratio/1000000*intact/load64(p+120);
                // Pressure acts at the centre of the tile; ribs shift the
                // centre of mass by up to one fifth of the contact radius.
                let arm=(shard_hash(i)-2048)*100/2048;
                let moment=impulse*arm*5000/load64(p+48);
                store64(p+80,load64(p+80)-moment*z/d);
                store64(p+88,load64(p+88)+moment*y/d);
                store64(p+24,load64(p+24)+x*impulse/d);
                store64(p+32,load64(p+32)+y*impulse/d);
                store64(p+40,load64(p+40)+z*impulse/d);
            }
        }
        i=i+1;
    }
    return 0;
}
fn hull_bake(w,power,offset,edges) {
    // One release time per node, then 391 snapshots at 10 ms intervals.
    let cache=alloc(1728*8+391*1728*40);
    let i=0;while i<1728 {store64(cache+i*8,4000);i=i+1;}
    let tick=0;
    while tick<=780 {
        if tick {
            if tick<=55 {hull_load(w,tick-1,power,offset);}
            if st_step(w) && edges {hull_failures(w,edges,tick);}
        }
        i=0;
        while i<1728 {
            let p=st_node(w,i);let time=cache+i*8;
            let d=st_length(load64(p),load64(p+8),load64(p+16));
            let rest=1240000;if i>=864 {rest=1034000;}
            if load64(time)==4000 && (load64(p+56)*3>=load64(p+120) || st_abs(d-rest)>60000) {
                store64(time,tick*5);
            }
            if !(tick&1) {
                let q=cache+1728*8+(tick/2*1728+i)*40;
                store64(q,load64(p));store64(q+8,load64(p+8));store64(q+16,load64(p+16));
                store64(q+24,load64(p+96)+load64(p+112));
                store64(q+32,load64(p+104));
            }
            i=i+1;
        }
        tick=tick+1;
    }
    return cache;
}
