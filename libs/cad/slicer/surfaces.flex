// Look up the next selected face without changing the order of bodies or
// edges. A block can straddle body boundaries. Never cross the supplied end.
fn sl_next_face(masks,i,end,shift) {
    if !masks {return i;}
    while i<end {
        let start=i&31;
        let bits=((load64(masks+(i>>5)*8)>>shift)&4294967295)>>start;
        if bits {
            if !(bits&65535) {i=i+16;bits=bits>>16;}
            if !(bits&255) {i=i+8;bits=bits>>8;}
            if !(bits&15) {i=i+4;bits=bits>>4;}
            if !(bits&3) {i=i+2;bits=bits>>2;}
            if !(bits&1) {i=i+1;}
            return sl_min(i,end);
        }
        i=i+32-start;
    }
    return end;
}

// Clip faces to a horizontal slab before projecting them. In particular,
// a diagonal brace can span a hundred layers and occupy only a tiny part of
// the face's bounding box on any given layer. X and Y in µm, Z in nm.
fn sl_clip_z(dst,src,n,z,lower) {
    if !n {return 0;}
    let a=src+(n-1)*24;let inside=(load64(a+16)>=z)==lower;
    let count=0;let i=0;
    while i<n {
        let b=src+i*24;let next=(load64(b+16)>=z)==lower;
        if inside!=next {
            let lo=a;let hi=b;if load64(a+16)>load64(b+16) {lo=b;hi=a;}
            let p=dst+count*24;let k=0;
            while k<16 {
                let x=load64(lo+k);let dx=load64(hi+k)-x;
                store64(p+k,x+dx*(z-load64(lo+16))/(load64(hi+16)-load64(lo+16)));k=k+8;
            }
            store64(p+16,z);count=count+1;
        }
        if next {
            let p=dst+count*24;
            store64(p,load64(b));store64(p+8,load64(b+8));store64(p+16,load64(b+16));count=count+1;
        }
        a=b;inside=next;i=i+1;
    }
    return count;
}

// A triangle cut by two parallel planes produces at most five vertices.
fn sl_project(poly,v,face,low,high) {
    let i=0;
    while i<3 {
        let p=v+load64(face+i*8);let q=poly+i*24;
        store64(q,sl_coord_um(p));store64(q+8,sl_coord_um(p+8));store64(q+16,load64(p+16));
        i=i+1;
    }
    let count=sl_clip_z(poly+144,poly,3,low,1);
    return sl_clip_z(poly,poly+144,count,high,0);
}

// Local top/bottom skins also occur inside a build, e.g. at the bottom of
// a rail, the floor of a recess, or the shoulder of a shaft. Project the
// exposed faces within three layer steps above or below the sample plane.
fn sl_skin_shapes(job,first,end,index,masks) {
    let v=load64(job+24);let src=load64(job+32);let z=cad_slice_layer_mid(job,index);
    let depth=j_integer(load64(job+40),"layer")*3000;
    let polys=cg_array();let poly=m_take(288);let i=sl_next_face(masks,first,end,32);
    while i<end {
        let face=load64(src+16)+i*32;
        let a=v+load64(face);let b=v+load64(face+8);let c=v+load64(face+16);
        let range=load64(job+120)+i*16;let z0=load64(range);let z1=load64(range+8);
        if z0<z+depth && z1>=z-depth {
            let ax=sl_coord_um(a);let ay=sl_coord_um(a+8);
            let dx=sl_coord_um(b)-ax;let dy=sl_coord_um(b+8)-ay;
            let ex=sl_coord_um(c)-ax;let ey=sl_coord_um(c+8)-ay;
            let nz=dx*ey-dy*ex;let n=0;
            if nz>0 && z1>z {n=sl_project(poly,v,face,z+1,z+depth);}
            if nz<0 && z0<=z {n=sl_project(poly,v,face,z-depth+1,z+1);}
            if n>=3 {
                let row=m_take(8+n*16);store64(row,n);let j=0;
                while j<n {
                    store64(row+8+j*16,load64(poly+j*24));
                    store64(row+16+j*16,load64(poly+j*24+8));j=j+1;
                }
                if !cg_push(polys,row) {return 0;}
            }
        }
        i=sl_next_face(masks,i+1,end,32);
    }
    return polys;
}

// Infill lines are axis aligned. Each clipped face is convex and therefore
// intersects a line in at most one interval. Count overlaps as a union.
fn sl_skin_events(events,n,polys,x,y,ux,uy) {
    let cross=8;let row=y;let origin=x;let dir=ux/1000000;
    if uy {cross=0;row=x;origin=y;dir=uy/1000000;}
    let axis=8-cross;let i=0;
    while i<cg_count(polys) {
        let poly=cg_at(polys,i);let j=0;let a=poly+8+(load64(poly)-1)*16;
        let lo=1000000000;let hi=-lo;
        while j<load64(poly) {
            let b=poly+8+j*16;
            let p=load64(a+cross);let q=load64(b+cross);
            if (p<=row)!=(q<=row) {
                // Use the same endpoint for both triangles sharing a seam,
                // so integer rounding cannot leave a one-micron gap.
                let start=load64(a+axis);let dx=load64(b+axis)-start;
                let u=start+dx*(row-p)/(q-p);
                if p>q {u=load64(b+axis)+dx*(row-q)/(q-p);}
                u=dir*(u-origin);
                lo=sl_min(lo,u);hi=sl_max(hi,u);
            }
            a=b;j=j+1;
        }
        if hi>lo {n=sl_event(events,n,lo,4);n=sl_event(events,n,hi,5);}
        i=i+1;
    }
    return n;
}
