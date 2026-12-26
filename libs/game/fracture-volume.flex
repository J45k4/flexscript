import "fracture.flex";
import "controller.flex";

// Optional detail for the structural lattice. An intact site needs just
// a null entry. Damaged sites own 8 x 8 x 8 bits, X fastest, then Z, Y.
// Supply the actual world bounds of each site, including thin floors.
// One reusable brush can cut any number of neighbouring sites in a stroke.
fn fracture_shapes(grid,capacity) {
    if !grid || capacity<1 || capacity>load64(grid+24) {return 0;}
    let slots=load64(grid+24)*8;
    let f=alloc(32+slots+capacity*128);
    store64(f,grid);store64(f+8,capacity);
    store64(f+16,0);store64(f+24,0);
    let i=0;
    while i<slots {store64(f+32+i,0);i=i+8;}
    return f;
}
fn fracture_slot(f,c) {
    let g=load64(f);let offset=c-g;
    if offset<32 || offset>=32+load64(g+24)*8 || offset%8 {return 0;}
    return f+offset;
}
fn fracture_shape(f,c) {
    let slot=fracture_slot(f,c);
    if slot && load64(slot) {return load64(slot)+48;}
    return 0;
}
fn fracture_forget(f,c) {
    let slot=fracture_slot(f,c);
    if !slot || !load64(slot) {return 0;}
    let mask=load64(slot)+48;
    store64(slot,0);store64(mask+72,0);
    store64(mask,load64(f+24));store64(f+24,mask);
    return 1;
}
fn fracture_reset(f) {
    let p=f+32+load64(load64(f)+24)*8;
    let end=p+load64(f+16)*128;
    while p<end {
        let slot=load64(p+120);
        if slot {store64(slot,0);}
        p=p+128;
    }
    store64(f+16,0);store64(f+24,0);
}
fn fracture_reserve(f,slot) {
    let mask=load64(f+24);
    if mask {store64(f+24,load64(mask));}
    else {
        let n=load64(f+16);
        if n>=load64(f+8) {return 0;}
        mask=f+32+load64(load64(f)+24)*8+n*128+48;
        store64(f+16,n+1);
    }
    store64(mask+72,slot);store64(slot,mask-48);
    return mask;
}
fn fracture_remaining(mask) {
    if mask {return load64(mask+64);}
    return 512;
}
fn fracture_filled(mask,x,y,z) {
    if x<0 || y<0 || z<0 || x>=8 || y>=8 || z>=8 {return 0;}
    if !mask {return 1;}
    return (load8(mask+y*8+z)>>x)&1;
}

// Project solid material onto each face. Count straight through passages
// (0..64) along X, Y, Z in the low three bytes. A blind pit stays sealed.
fn fracture_openings(mask) {
    if !mask {return 0;}
    let x=0;let y=0;let z=0;let layer=0;let i=0;
    while i<8 {
        let rows=load64(mask+8*i);layer=layer|rows;
        let slice=0;let j=0;
        while j<8 {
            let row=(rows>>(8*j))&255;
            if !row {x=x+1;}
            slice=slice|row;j=j+1;
        }
        z=z+fracture_clear_bits(slice);i=i+1;
    }
    i=0;
    while i<8 {y=y+fracture_clear_bits((layer>>(8*i))&255);i=i+1;}
    return x|(y<<8)|(z<<16);
}
fn fracture_clear_bits(row) {
    let n=8;
    while row {n=n-1;row=row&(row-1);}
    return n;
}

// Only material on opposite, overlapping parts of a face carries load.
fn fracture_faces(mask) {
    let a=0;let b=0;let c=0;let d=0;let i=0;
    while i<8 {
        let j=0;
        while j<8 {
            let row=load8(mask+i*8+j);
            a=a|((row&1)<<(i*8+j));b=b|((row>>7)<<(i*8+j));
            j=j+1;
        }
        c=c|(load8(mask+i*8)<<(i*8));d=d|(load8(mask+i*8+7)<<(i*8));
        i=i+1;
    }
    store64(mask-48,a);store64(mask-40,b);
    store64(mask-32,load64(mask));store64(mask-24,load64(mask+56));
    store64(mask-16,c);store64(mask-8,d);
}
fn fracture_face(mask,side) {
    if side<0 || side>=6 {return 0;}
    if !mask {return -1;}
    return load64(mask-48+side*8);
}
fn fracture_solve_shapes(f) {return fracture_solve_links(load64(f),f+32);}

// A tapered capsule in world units. Roughness is a percentage. Integer
// ridges run across cell boundaries and are stable across CPU and Wasm.
// Keep the candidate cut separate from the last successful impact so
// a miss on the next site cannot overwrite the fragment origin.
fn fracture_brush() {return alloc(176);}
// Centroid of the last successful cut, for local dust or fragment emission.
fn fracture_origin(b) {return b+152;}
fn fracture_stroke(b,x,y,z,u,v,w,r0,r1,rough,salt) {
    if !b || r0<0 || r1<0 || rough<0 || rough>50 {return 0;}
    game_vector(b,x,y,z);game_vector(b+24,u-x,v-y,w-z);
    store64(b+48,r0);store64(b+56,r1-r0);
    store64(b+64,rough);store64(b+72,salt);
    store64(b+80,(u-x)*(u-x)+(v-y)*(v-y)+(w-z)*(w-z));
    return b;
}
fn fracture_ridge(a) {return game_abs((a&2047)-1024)-512;}
fn fracture_inside(b,x,y,z) {
    let dx=x-game_x(b);let dy=y-game_y(b);let dz=z-game_z(b);
    let r=load64(b+48);let len=load64(b+80);
    if len {
        let u=game_x(b+24);let v=game_y(b+24);let w=game_z(b+24);
        let t=game_clamp((dx*u+dy*v+dz*w)*1024/len,0,1024);
        dx=dx-u*t/1024;dy=dy-v*t/1024;dz=dz-w*t/1024;
        r=r+load64(b+56)*t/1024;
    }
    let d=dx*dx+dy*dy+dz*dz;
    let a=load64(b+64);
    if a {
        if d*10000>r*r*(100+a)*(100+a) {return 0;}
        if d*10000<r*r*(100-a)*(100-a) {return 1;}
        let s=load64(b+72);let scale=game_max(180,r);
        let p=x*1024/scale;let q=y*1024/scale;let h=z*1024/scale;
        let n=fracture_ridge(p+q*2-h+s)+fracture_ridge(q-h*2-p*2+(s>>10))+
            fracture_ridge(h+p*2-q*3+(s>>20))+fracture_ridge(p*4-q+h*5+(s>>5));
        r=r+r*a*n/204800;
    }
    return d<r*r;
}
// Return samples removed, zero for a miss or repeat, -1 for invalid
// bounds, a foreign site or exhausted storage. No partial update on error.
// A zero-volume mask persists until its owner removes the structural site.
fn fracture_cut(f,c,b,x,y,z,u,v,w) {
    return fracture_apply(f,c,b,x,y,z,u,v,w,0);
}
// An open excavation also takes away any material above the cut.
// Starting from a full slab this guarantees at most 64 collision boxes.
fn fracture_excavate(f,c,b,x,y,z,u,v,w) {
    return fracture_apply(f,c,b,x,y,z,u,v,w,1);
}
fn fracture_height(m,x,z) {
    let y=8;
    while y && !fracture_filled(m,x,y-1,z) {y=y-1;}
    return y;
}
fn fracture_apply(f,c,b,x,y,z,u,v,w,surface) {
    let slot=fracture_slot(f,c);
    if !slot || !b || u-x<8 || v-y<8 || w-z<8 {return -1;}
    let r=load64(b+48)+game_max(0,load64(b+56));
    r=r+r*load64(b+64)/100;
    let axis=0;
    while axis<24 {
        let lo=x;let hi=u;
        if axis==8 {lo=y;hi=v;}
        if axis==16 {lo=z;hi=w;}
        let start=load64(b+axis);let delta=load64(b+24+axis);
        if start+game_max(0,delta)+r<lo || start+game_min(0,delta)-r>hi {return 0;}
        axis=axis+8;
    }
    let mask=fracture_shape(f,c);let removed=0;let j=0;
    let sx=0;let sy=0;let sz=0;
    while j<8 {
        let wy=y+(v-y)*(2*j+1)/16;
        let k=0;
        while k<8 {
            let wz=z+(w-z)*(2*k+1)/16;
            let row=j*8+k;let bits=255;
            if mask {bits=load8(mask+row);}
            let i=0;
            while i<8 {
                if bits&(1<<i) {
                    let wx=x+(u-x)*(2*i+1)/16;
                    if (surface && j && !(load8(b+88+row-8)&(1<<i))) || fracture_inside(b,wx,wy,wz) {
                        bits=bits^(1<<i);removed=removed+1;
                        sx=sx+wx;sy=sy+wy;sz=sz+wz;
                    }
                }
                i=i+1;
            }
            store8(b+88+row,bits);k=k+1;
        }
        j=j+1;
    }
    if removed {
        let left=fracture_remaining(mask)-removed;
        if !mask {mask=fracture_reserve(f,slot);if !mask {return -1;}}
        let i=0;
        while i<64 {store64(mask+i,load64(b+88+i));i=i+8;}
        store64(mask+64,left);fracture_faces(mask);
        game_vector(fracture_origin(b),sx/removed,sy/removed,sz/removed);
    }
    return removed;
}

// Greedily grow non-overlapping solid boxes in X, Z and Y. Scratch is
// caller-owned (64 bytes). Roll back every box in this call on overflow.
fn fracture_box_count(mask,tmp) {
    return fracture_boxes(0,mask,tmp,0,0,0,8,8,8);
}
fn fracture_solids(s,mask,tmp,x,y,z,u,v,w) {
    return fracture_boxes(s,mask,tmp,x,y,z,u,v,w)>=0;
}
fn fracture_boxes(s,mask,tmp,x,y,z,u,v,w) {
    let start=0;let count=0;if s {start=load64(s);}
    if !mask {
        if s && !game_solid(s,x,y,z,u,v,w) {return -1;}
        return 1;
    }
    if u-x<8 || v-y<8 || w-z<8 {return -1;}
    let i=0;
    while i<64 {store64(tmp+i,load64(mask+i));i=i+8;}
    let row=0;
    while row<64 {
        let j=row/8;let k=row%8;
        while load8(tmp+row) {
            let bits=load8(tmp+row);let a=0;
            while !(bits&(1<<a)) {a=a+1;}
            let end=a+1;
            while bits&(1<<end) {end=end+1;}
            let run=(1<<end)-(1<<a);
            let d=k+1;
            while d<8 && (load8(tmp+j*8+d)&run)==run {d=d+1;}
            let top=j;let grow=1;
            while top<8 && grow {
                let t=k;
                while t<d && (load8(tmp+top*8+t)&run)==run {t=t+1;}
                if t<d {grow=0;}
                else {
                    t=k;
                    while t<d {
                        let p=tmp+top*8+t;store8(p,load8(p)^run);t=t+1;
                    }
                    top=top+1;
                }
            }
            count=count+1;
            if s && !game_solid(s,x+(u-x)*a/8,y+(v-y)*j/8,z+(w-z)*k/8,
                x+(u-x)*end/8,y+(v-y)*top/8,z+(w-z)*d/8) {
                store64(s,start);return -1;
            }
        }
        row=row+1;
    }
    return count;
}

// Shed isolated islands inside a site. Seed the underside from its
// foundation and each load-bearing side from actual neighbour material.
// Grow through the six face neighbours, using a word per XZ slice.
// Call after a cut, before solving the coarser structural lattice.
fn fracture_anchor(f,c,side) {
    if !c || !load8(c+1) || load8(c+2)==255 {return 0;}
    return fracture_face(fracture_shape(f,c),side);
}
fn fracture_prune(f,c,work) {
    let m=fracture_shape(f,c);
    if !m || !fracture_remaining(m) {return 0;}
    let g=load64(f);let w=load64(g);let d=load64(g+16);
    let at=(c-g-32)/8;let x=at%w;let z=at/w%d;let y=at/(w*d);
    let foot= -1;
    if y {foot=fracture_anchor(f,c-w*d*8,3);}
    let west=0;let east=0;let back=0;let front=0;
    if load8(c+2)<100 || load8(c+2)==255 {
        west=fracture_anchor(f,fracture_at(g,x-1,y,z),1);
        east=fracture_anchor(f,fracture_at(g,x+1,y,z),0);
        back=fracture_anchor(f,fracture_at(g,x,y,z-1),5);
        front=fracture_anchor(f,fracture_at(g,x,y,z+1),4);
    }
    let i=0;
    while i<8 {
        let pins=((back>>(i*8))&255)|(front<<(56-i*8)&0xff00000000000000);
        let j=0;
        while j<8 {
            let bit=1<<(i*8+j);
            if west&bit {pins=pins|(1<<(j*8));}
            if east&bit {pins=pins|(128<<(j*8));}
            j=j+1;
        }
        if !i {pins=pins|foot;}
        store64(work+i*8,pins&load64(m+i*8));
        i=i+1;
    }
    let changed=1;
    while changed {
        changed=0;i=0;
        while i<64 {
            let a=load64(work+i);
            let reach=a|((a<<1)&0xfefefefefefefefe)|((a>>1)&0x7f7f7f7f7f7f7f7f)|
                (a<<8)|((a>>8)&0x00ffffffffffffff);
            if i {reach=reach|load64(work+i-8);}
            if i<56 {reach=reach|load64(work+i+8);}
            reach=reach&load64(m+i);
            if a!=reach {store64(work+i,reach);changed=1;}
            i=i+8;
        }
    }
    let lost=0;i=0;
    while i<64 {
        let loose=load64(m+i)^load64(work+i);
        while loose {loose=loose&(loose-1);lost=lost+1;}
        store64(m+i,load64(work+i));i=i+8;
    }
    if lost {store64(m+64,fracture_remaining(m)-lost);fracture_faces(m);}
    return lost;
}
