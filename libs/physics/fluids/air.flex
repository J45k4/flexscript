import "fields.flex";

// Fixed-step room air for games, servers and Wasm. One lattice interval
// is one cell, +Y is up. Concentrations use the film solver's Q12 lanes.
// Positive face velocities are Q12 *cells per step*. Only active cells
// and their immediate neighbours participate. No heap work during a step.
//
// 32 bytes per voxel: active flag, 3 open fractions, boundary, 3 face
// weights (then flux scale), gas_cell, gas_velocity, pressure then old gas
// plus a signed one-step expansion in the unused material lane.
// The one-cell halo lets stencils use fixed strides, even beside a vent.
fn air_width(s) {return load64(s);}
fn air_height(s) {return load64(s+8);}
fn air_depth(s) {return load64(s+16);}
fn air_dz(s) {return load64(s+24);}
fn air_dy(s) {return load64(s+32);}
fn air_count(s) {return load64(s+40);}
fn air_list(s) {return load64(s+48);}
fn air_active(s,n) {return load64(air_list(s)+8*n);}
fn air_index(s,c) {return (c-s-64)/32;}
fn air_at(s,x,y,z) {
    if x<0 || y<0 || z<0 || x>=air_width(s) || y>=air_height(s) || z>=air_depth(s) {return 0;}
    return s+64+(x+1)*32+(y+1)*air_dy(s)+(z+1)*air_dz(s);
}
fn air_gas(c) {if !c {return 0;}return load64(c+8);}
fn air_flow(c) {if !c {return 0;}return load64(c+16);}
fn air_history(c) {return load64(c+24)&0xffffffffffff;}
fn air_expansion(c) {return load64(c+24)>>48;}
fn air_clear(s,vent) {
    let dz=air_dz(s);let dy=air_dy(s);
    let top=air_height(s)+1;let end=air_list(s);
    let c=s+64;let y=0;
    while c<end {
        let row=0;
        while row<dy {
            let tag=0xffffff00;
            if !y || y==top || !row || row==dy-dz {tag=1<<32;}
            if vent && y==top {tag=(2<<32)|0xffffff00;}
            let edge=c+dz;
            while c<edge {
                let t=tag;
                if c+32==edge || c==edge-dz {t=1<<32;}
                store64(c,t);store64(c+8,0);store64(c+16,0);store64(c+24,0);
                c=c+32;
            }
            row=row+dz;
        }
        y=y+1;
    }
    store64(s+40,0);
}
fn air_new(nx,ny,nz,vent) {
    if nx<1 || ny<1 || nz<1 || nx>512 || ny>512 || nz>512 || nx*ny*nz>4194304 {return 0;}
    let dz=(nx+2)*32;let dy=dz*(nz+2);let bytes=dy*(ny+2);
    let s=alloc(64+bytes+8*nx*ny*nz);if s<=0 {return 0;}
    store64(s,nx);store64(s+8,ny);store64(s+16,nz);
    store64(s+24,dz);store64(s+32,dy);store64(s+48,s+64+bytes);
    air_clear(s,vent);return s;
}
// Opposing-face openings, 0..255. A bore can conduct along one axis
// while an intact sheet across another axis stays airtight.
fn air_open(c,x,y,z) {
    if !c || load8(c+4) || ((x|y|z)& -256) {return 0;}
    store8(c+1,x);store8(c+2,y);store8(c+3,z);
    if !(x|y|z) {store64(c+8,0);store64(c+16,0);store64(c+24,0);}
    return 1;
}
fn air_wake(s,c) {
    if load8(c) {return (load64(c)&0xffffff00)!=0;}
    if load8(c+4) || !(load64(c)&0xffffff00) {return 0;}
    let n=air_count(s);store64(air_list(s)+n*8,c);
    store64(s+40,n+1);store8(c,1);
    return 1;
}
fn air_feed(s,c,smoke,heat,fuel) {
    if !c || !air_wake(s,c) {return 0;}
    let q=air_gas(c);
    store64(c+8,gas_cell(gas_min(8192,gas_smoke(q)+smoke),gas_min(8192,gas_energy(q)+heat),
                        gas_min(8192,gas_fuel(q)+fuel),0));
    return 1;
}
fn air_speed(u) {return gas_max(-3072,gas_min(3072,u));}
fn air_push(s,c,u,v,w) {
    if !c || !air_wake(s,c) {return 0;}
    let vel=air_flow(c);
    store64(c+16,gas_velocity(air_speed(gas_u(vel)+u),air_speed(gas_v(vel)+v),air_speed(gas_w(vel)+w)));
    return 1;
}
// A force applied at the centre of a cell pushes its downstream faces.
// On the staggered grid a negative face belongs to the preceding cell.
fn air_impulse(s,c,u,v,w) {
    if !c || !air_wake(s,c) {return 0;}
    if u<0 {air_push(s,c-32,u,0,0);u=0;}
    if v<0 {air_push(s,c-air_dy(s),0,v,0);v=0;}
    if w<0 {air_push(s,c-air_dz(s),0,0,w);w=0;}
    return air_push(s,c,u,v,w);
}
// A radial blast briefly compresses the air in front of it. A normal
// incompressible solve would remove almost all of this outward motion
// before any smoke could move. Reserve part of the change in divergence
// for one step. Each interior face adds equal and opposite amounts.
fn air_expand(c,amount) {
    let d=gas_max(-32767,gas_min(32767,air_expansion(c)+amount));
    store64(c+24,air_history(c)|(d<<48));
}
fn air_wave_face(s,c,n,axis,component,falloff,force,r) {
    if falloff<=0 || !air_face(c,n,axis) {return 0;}
    let dv=component*(falloff*force/(r*r))/r;
    if !dv || !air_wake(s,c) {return 0;}
    let vel=air_flow(c);let u=gas_u(vel);let v=gas_v(vel);let w=gas_w(vel);
    if axis==1 {dv=air_speed(u+dv)-u;u=u+dv;}
    else if axis==2 {dv=air_speed(v+dv)-v;v=v+dv;}
    else {dv=air_speed(w+dv)-w;w=w+dv;}
    store64(c+16,gas_velocity(u,v,w));
    let pulse=dv*air_face(c,n,axis)*3/(255*4);
    air_expand(c,pulse);
    if !load8(n+4) {air_wake(s,n);air_expand(n,-pulse);}
}
// Evaluate each shared face once, from the side nearer the source.
// The cell containing the centre can push both faces of the same axis.
fn air_wave(s,c,stride,axis,u,margin,force,r) {
    if u> -500 {air_wave_face(s,c,c+stride,axis,u+500,margin-u*1000-250000,force,r);}
    if u<500 {air_wave_face(s,c-stride,c,axis,u-500,margin+u*1000-250000,force,r);}
}
// Opening a partition equalises the hot and cold sides. Approximate
// the initial expansion impulse, then let the pressure solve project it.
fn air_draft(s,c,d,axis,gain) {
    if gain<=0 {return 0;}
    let a=c-d;let b=c+d;
    let area=gas_min(gain,gas_min(load8(a+axis),load8(b+axis)));
    if !area {return 0;}
    let speed=(gas_energy(air_gas(a))-gas_energy(air_gas(b)))*area/255;
    if gas_abs(speed)<32 {return 0;}
    let u=0;let v=0;let w=0;
    if axis==1 {u=speed;}else if axis==2 {v=speed;}else {w=speed;}
    air_push(s,a,u,v,w);air_push(s,c,u,v,w);
}
fn air_breach(s,c,x,y,z) {
    if !c || load8(c+4) {return 0;}
    let old=load64(c);
    if !air_open(c,x,y,z) {return 0;}
    air_draft(s,c,32,1,x-((old>>8)&255));
    air_draft(s,c,air_dy(s),2,y-((old>>16)&255));
    air_draft(s,c,air_dz(s),3,z-((old>>24)&255));
    return 1;
}
fn air_face(c,n,a) {return gas_min(load8(c+a),load8(n+a));}
fn air_link(c,n,a) {
    if !load8(n) && !load8(n+4) {return 0;}
    return air_face(c,n,a);
}
fn air_neighbours(s) {
    let dz=air_dz(s);let dy=air_dy(s);
    let p=air_list(s);let end=p+8*air_count(s);
    while p<end {
        let c=load64(p);
        if air_gas(c) || gas_linf(air_flow(c))>128 {
            if load8(c+1) {air_wake(s,c-32);air_wake(s,c+32);}
            if load8(c+2) {air_wake(s,c-dy);air_wake(s,c+dy);}
            if load8(c+3) {air_wake(s,c-dz);air_wake(s,c+dz);}
            // A new point source needs space for a return flow. The six
            // axial neighbours alone form a tree with no circulation.
            if !air_history(c) && air_gas(c) {
                air_wake(s,c-32-dy);air_wake(s,c-32+dy);air_wake(s,c+32-dy);air_wake(s,c+32+dy);
                air_wake(s,c-dz-dy);air_wake(s,c-dz+dy);air_wake(s,c+dz-dy);air_wake(s,c+dz+dy);
                air_wake(s,c-32-dz);air_wake(s,c-32+dz);air_wake(s,c+32-dz);air_wake(s,c+32+dz);
            }
        }
        p=p+8;
    }
}
// Divergence on a staggered lattice. Store a signed RHS in the low word
// and pressure in the high word. Only vents impose zero pressure. A wall
// or sleeping neighbour has zero normal flow in all three passes.
fn air_divergence(s,c) {
    let v=air_flow(c);
    return gas_u(v)+gas_v(v)+gas_w(v)-gas_u(air_flow(c-32))-gas_v(air_flow(c-air_dy(s)))-gas_w(air_flow(c-air_dz(s)));
}
fn air_pressure(s,iterations) {
    let dz=air_dz(s);let dy=air_dy(s);
    let begin=air_list(s);let end=begin+8*air_count(s);let p=begin;
    while p<end {
        let c=load64(p);store64(c+24,(air_divergence(s,c)-air_expansion(c))&4294967295);p=p+8;
    }
    // Alternate sweep direction to reduce bias from the active list.
    let sweep=0;
    while sweep<iterations {
        let step=8;p=begin;
        if sweep&1 {step= -8;p=end-8;}
        while p>=begin && p<end {
            let c=load64(p);let d=load64(c+24);
            let ax=load8(c-32+5);let bx=load8(c+5);
            let ay=load8(c-dy+6);let by=load8(c+6);
            let az=load8(c-dz+7);let bz=load8(c+7);
            let total=ax+bx+ay+by+az+bz;
            if total {
                let sum=ax*(load64(c-32+24)>>32)+bx*(load64(c+32+24)>>32)
                    +ay*(load64(c-dy+24)>>32)+by*(load64(c+dy+24)>>32)
                    +az*(load64(c-dz+24)>>32)+bz*(load64(c+dz+24)>>32);
                let pressure=(sum-((d<<32)>>32)*255)/total;
                store64(c+24,(pressure<<32)|(d&4294967295));
            }
            p=p+step;
        }
        sweep=sweep+1;
    }
}
fn air_project_face(c,n,axis,speed,p) {
    let open=load8(c+4+axis);
    if !open {return 0;}
    if open==255 {return air_speed(speed+p-(load64(n+24)>>32));}
    // Speed stores flux across the entire face, including the closed part.
    // Apply area to the new pressure impulse, never repeatedly to inertia.
    let cap=3072*open/255;
    return gas_max(-cap,gas_min(cap,speed+(p-(load64(n+24)>>32))*open/255));
}
fn air_project(s,iterations) {
    let dz=air_dz(s);let dy=air_dy(s);
    let begin=air_list(s);let end=begin+8*air_count(s);let p=begin;
    while p<end {
        let c=load64(p);let vel=air_flow(c);
        let q=air_gas(c);let top=air_gas(c+dy);
        let heat=gas_energy(q)+gas_energy(top);
        let lift=heat/7-(gas_smoke(q)+gas_smoke(top))/70;
        // Every face is shared by two cells and is invariant throughout
        // the pressure sweeps. Cache it on its negative side only.
        let right=air_link(c,c+32,1);let opening=air_link(c,c+dy,2);let back=air_link(c,c+dz,3);
        store8(c+5,right);store8(c+6,opening);store8(c+7,back);
        let u=0;let v=0;let w=0;
        if right {u=gas_u(vel)*7/8;}
        if opening {v=gas_v(vel)*7/8+lift*opening/255;}
        if back {w=gas_w(vel)*7/8;}
        store64(c+16,gas_velocity(u,v,w));
        p=p+8;
    }
    air_pressure(s,iterations);
    p=begin;
    while p<end {
        let c=load64(p);let vel=air_flow(c);let q=load64(c+24)>>32;
        let u=air_project_face(c,c+32,1,gas_u(vel),q);
        let v=air_project_face(c,c+dy,2,gas_v(vel),q);
        let w=air_project_face(c,c+dz,3,gas_w(vel),q);
        store64(c+16,gas_velocity(u,v,w));p=p+8;
    }
}

// Apply a single face flux to both neighbours. At most 3360/4096 of any
// donor leaves by advection, reserving room for diffusion on all six faces.
// The lanes cannot borrow or overflow, even with six incoming neighbours.
fn air_exchange(c,n,a,v) {
    if !load8(n) && !load8(n+4) {return 0;}
    let open=air_face(c,n,a);if !open {return 0;}
    let q=air_gas(c);let r=air_gas(n);
    if !(q|r) {return 0;}
    let src=q;let speed=v*load8(c+5)/255;
    if v<0 {src=r;speed=v*load8(n+5)/255;}
    // A single open floor cell can carry warm air up and cooler air down
    // even at zero net flux. Model that unresolved vertical mixing.
    let delta=gas_energy(q)-gas_energy(r);let mix=0;
    if a==2 && delta>0 {mix=gas_min(166,delta/6)*open/255;}
    let smoke=(gas_smoke(src)*speed+(gas_smoke(q)-gas_smoke(r))*(open/12+mix))/4096;
    let heat=(gas_energy(src)*speed+delta*(open/4+mix))/4096;
    let fuel=gas_fuel(src)*speed/4096;
    let flux=smoke+(heat<<16)+(fuel<<32);
    store64(c+24,load64(c+24)-flux);
    if !load8(n+4) {store64(n+24,load64(n+24)+flux);}
}
fn air_transport(s) {
    let dz=air_dz(s);let dy=air_dy(s);
    let begin=air_list(s);let end=begin+8*air_count(s);let p=begin;
    while p<end {
        let c=load64(p);let vel=air_flow(c);
        let outgoing=gas_max(0,gas_u(vel))+gas_max(0,gas_v(vel))+gas_max(0,gas_w(vel))
            +gas_max(0,-gas_u(air_flow(c-32)))+gas_max(0,-gas_v(air_flow(c-dy)))+gas_max(0,-gas_w(air_flow(c-dz)));
        store8(c+5,3360*255/gas_max(3360,outgoing));
        store64(c+24,air_gas(c));p=p+8;
    }
    p=begin;
    while p<end {
        let c=load64(p);let vel=air_flow(c);
        air_exchange(c,c+32,1,gas_u(vel));
        air_exchange(c,c+dy,2,gas_v(vel));
        air_exchange(c,c+dz,3,gas_w(vel));
        p=p+8;
    }
    p=begin;
    while p<end {
        let c=load64(p);let q=air_gas(c);
        store64(c+8,load64(c+24));store64(c+24,q);p=p+8;
    }
}
fn air_react(s) {
    let begin=air_list(s);let end=begin+8*air_count(s);let p=begin;let dst=begin;
    while p<end {
        let c=load64(p);let q=air_gas(c);
        let smoke=gas_smoke(q);let heat=gas_energy(q);let fuel=gas_fuel(q);
        let burn=0;
        if heat>540 {burn=gas_min(fuel,(fuel*5+7)/8);}
        heat=gas_min(8192,(heat+2*burn)*913/1000-16);
        smoke=gas_min(8192,(smoke+burn/2)*970/1000-1);
        fuel=gas_min(8192,(fuel-burn)*7/8-4);
        q=gas_cell(smoke,heat,fuel,0);
        store64(c+8,q);
        if q || gas_linf(air_flow(c))>90 {
            store64(dst,c);dst=dst+8;
        }else {
            store64(c,load64(c)&0xffffff00);store64(c+16,0);store64(c+24,0);
        }
        p=p+8;
    }
    store64(s+40,(dst-begin)/8);
}
fn air_step(s) {
    if !air_count(s) {return 0;}
    air_neighbours(s);
    air_project(s,4);
    air_transport(s);
    air_react(s);
    return air_count(s);
}

// Sources use milli-cell positions, relative to the centre of cell 0.
// A blast must not seed gas on the far side of a sealed wall. Check each
// crossed face, including both legs of a diagonal step.
fn air_path(s,x,y,z,tx,ty,tz) {
    let c=air_at(s,x,y,z);if !c || !air_at(s,tx,ty,tz) {return 0;}
    let dx=tx-x;let dy=ty-y;let dz=tz-z;
    let n=gas_max(gas_abs(dx),gas_max(gas_abs(dy),gas_abs(dz)));
    let j=0;let pass=255;
    while j<n {
        j=j+1;
        let a=x+dx*j/n;let b=y+dy*j/n;let d=z+dz*j/n;
        let next=air_at(s,a,y+dy*(j-1)/n,z+dz*(j-1)/n);
        if next!=c {pass=gas_min(pass,air_face(c,next,1));c=next;}
        next=air_at(s,a,b,z+dz*(j-1)/n);
        if next!=c {pass=gas_min(pass,air_face(c,next,2));c=next;}
        next=air_at(s,a,b,d);
        if next!=c {pass=gas_min(pass,air_face(c,next,3));c=next;}
        if !pass {return 0;}
    }
    return pass;
}
fn air_splat(s,x,y,z,r,smoke,heat,fuel,thrust) {
    if r<1 || r>32000 || x< -500 || y< -500 || z< -500 {return 0;}
    let ox=(x+500)/1000;let oy=(y+500)/1000;let oz=(z+500)/1000;
    if !air_at(s,ox,oy,oz) {return 0;}
    let r2=r*r;let reach=(r+499)/1000;let n=0;
    let j=gas_max(0,oy-reach);
    while j<=oy+reach && j<air_height(s) {
        let v=j*1000-y;let k=gas_max(0,oz-reach);
        while k<=oz+reach && k<air_depth(s) {
            let w=k*1000-z;let i=gas_max(0,ox-reach);
            while i<=ox+reach && i<air_width(s) {
                let u=i*1000-x;let d=u*u+v*v+w*w;
                if d<r2 {
                    let c=air_at(s,i,j,k);
                    let pass=air_path(s,ox,oy,oz,i,j,k);
                    let weight=(r2-d)*pass/r2;
                    if weight>0 {
                        let amount=weight*weight;
                        n=n+air_feed(s,c,smoke*amount/65025,heat*amount/65025,fuel*amount/65025);
                        let push=pass*thrust/255;
                        if push {
                            air_wave(s,c,32,1,u,r2-d,push,r);
                            air_wave(s,c,air_dy(s),2,v,r2-d,push,r);
                            air_wave(s,c,air_dz(s),3,w,r2-d,push,r);
                        }
                    }
                }
                i=i+1;
            }
            k=k+1;
        }
        j=j+1;
    }
    return n;
}
