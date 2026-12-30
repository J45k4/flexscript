import "scene.flex";

// Unit face axes, side extents and two UV triangles per face.
fn en_box(e,w,h,d,standing) {
    if !e || w<1 || h<1 || d<1 || w>100000000 || h>100000000 || d>100000000 {return 0;}
    let v=e+5376;let size=en_vec(e+6560,w,h,d);let face=0;
    while face<6 {
        let axis=face/2;let side=1;if face%2 {side= -1;}
        let j=0;
        while j<6 {
            let u=j==1 || j==2 || j==4;let t=j==2 || j==4 || j==5;
            let p=v+(face*6+j)*32;let k=0;
            while k<3 {
                let sign=side;
                if k==(axis+1)%3 {sign=(u*2-1)*side;}
                if k==(axis+2)%3 {sign=t*2-1;}
                let position=sign*load64(size+k*8);
                if standing && k==1 {position=position+h;}
                render_float(p+k*4,position,2000);
                render_float(p+12+k*4,side*(k==axis),1);k=k+1;
            }
            render_float(p+24,u,1);render_float(p+28,t,1);j=j+1;
        }
        face=face+1;
    }
    let id=engine_mesh(e,v,36);
    if id {store64(en_mesh(e,id)+120,en_min(en_min(w,h),d)/2);}
    return id;
}
fn engine_box(e,w,h,d) {return en_box(e,w,h,d,0);}

// Each face has a flat centre and equal strips around its perimeter.
// Project the strips onto a sphere swept around the inner box. Matching
// integer directions on adjacent faces give identical seam positions
// and normals, with a separate planar UV chart on each face.
fn en_fillet(e,w,h,d,r,steps) {
    let cells=steps*2+1;let count=36*cells*cells;
    let data=en_alloc(count*32);if !data {return 0;}
    let size=en_vec(e+6560,w,h,d);let i=0;
    while i<count {
        let face=i/(cells*cells*6);let axis=face/2;let side=1-2*(face%2);
        let j=i%6;
        let u=i/6%cells+(j==1 || j==2 || j==4);
        let v=i/6/cells%cells+(j==2 || j==4 || j==5);
        let du=u-steps-(u>steps);let dv=v-steps-(v>steps);
        let length=fixed3_root((steps*steps+du*du+dv*dv)*1000000000000);
        let p=data+i*32;let k=0;
        while k<3 {
            let extent=load64(size+8*k);
            let dir=steps*side;let sign=side;
            if k==(axis+1)%3 {dir=du*side;sign=(2*(u>steps)-1)*side;}
            if k==(axis+2)%3 {dir=dv;sign=2*(v>steps)-1;}
            let normal=dir*1000000000000/length;
            let x=(extent-2*r)*500000*sign+normal*r;
            render_float(p+4*k,x,1000000000);
            render_float(p+12+4*k,normal,1000000);
            if k==(axis+1)%3 {render_float(p+24,500000+side*x/extent,1000000);}
            if k==(axis+2)%3 {render_float(p+28,500000+x/extent,1000000);}
            k=k+1;
        }
        i=i+1;
    }
    let id=engine_mesh(e,data,count);en_release(data,count*32);
    if id {store64(en_mesh(e,id)+120,en_min(en_min(w,h),d)/2-r);}
    return id;
}
fn engine_rounded_box(e,w,h,d,radius,steps) {
    if !radius {return engine_box(e,w,h,d);}
    if !e || w<1 || h<1 || d<1 || w>100000000 || h>100000000 || d>100000000 ||
       radius<1 || radius>(en_min(en_min(w,h),d)-1)/2 || steps<1 || steps>12 {return 0;}
    let id=en_fillet(e,w,h,d,radius,steps);let next=id;
    // Drop the curved strips as their projected width falls below a pixel.
    let ratio=en_max(en_max(w,h),d)/radius;
    if next && steps>1 && !load64(en_mesh(e,next)+72) {
        let mid=en_fillet(e,w,h,d,radius,1);
        if mid && engine_lod(e,id,mid,render__limit(6*ratio,24,8192)) {next=mid;}
    }
    if next && !load64(en_mesh(e,next)+72) {
        let low=engine_box(e,w,h,d);
        if low {engine_lod(e,next,low,render__limit(ratio,5,2048));}
    }
    return id;
}
// Surface of revolution about Y. A positive major radius makes a torus.
// The exact poles are shared by all meridians, with one triangle per cap.
fn en_round_vertex(p,major,r,i,j,segments,bands) {
    let a=360000*i/segments;let b=180000*j/bands-90000;
    if major {b=360000*j/bands;}
    let ca=fixed3_cos(a);let sa=fixed3_sin(a);
    let cb=fixed3_cos(b);let sb=fixed3_sin(b);
    let radius=major*1000+r*cb/1000;
    render_float(p,radius*ca/1000000,1000000);
    render_float(p+4,r*sb/1000,1000000);
    render_float(p+8,radius*sa/1000000,1000000);
    render_float(p+12,ca*cb/1000000,1000000);
    render_float(p+16,sb,1000000);
    render_float(p+20,sa*cb/1000000,1000000);
    render_float(p+24,i,segments);render_float(p+28,bands-j,bands);return 1;
}
fn en_round(e,major,r,segments,bands) {
    if !e || major<0 || major>10000000 || r<1 || r>10000000 ||
       segments<4 || segments>512 || bands<2 || bands>256 {return 0;}
    let bytes=segments*bands*192+(segments+1)*64;
    let v=en_alloc(bytes);if !v {return 0;}
    let a=v+segments*bands*192;let b=a+(segments+1)*32;
    let j=0;let n=0;
    while j<=bands {
        let i=0;
        while i<=segments {
            en_round_vertex(b+i*32,major,r,i,j,segments,bands);
            if j && i {
                let p=a+(i-1)*32;let q=b+(i-1)*32;
                if major || j>1 {
                    en_copy(v+n*32,p,32);en_copy(v+n*32+32,q+32,32);en_copy(v+n*32+64,p+32,32);
                    n=n+3;
                }
                if major || j<bands {
                    en_copy(v+n*32,p,32);en_copy(v+n*32+32,q,32);en_copy(v+n*32+64,q+32,32);
                    n=n+3;
                }
            }
            i=i+1;
        }
        let tmp=a;a=b;b=tmp;j=j+1;
    }
    let id=engine_mesh(e,v,n);en_release(v,bytes);
    if id {
        let mesh=en_mesh(e,id);
        // Use the analytic bound for screen size, including a coarse proxy.
        en_vec(mesh+40,0,0,0);store64(mesh+64,r+major+3+(r+major)/100000);
        if !major {store64(mesh+120,r/2);}
    }
    return id;
}
fn engine_sphere(e,r,segments) {
    let id=en_round(e,0,r,segments,segments/2);
    let next=id;
    if next && segments>=48 && !load64(en_mesh(e,next)+72) {
        let mid=en_round(e,0,r,24,12);if mid && engine_lod(e,id,mid,72) {next=mid;}
    }
    if next && segments>=16 && !load64(en_mesh(e,next)+72) {
        let low=en_round(e,0,r,8,4);if low {engine_lod(e,next,low,24);}
    }
    return id;
}
fn engine_torus(e,major,tube,segments,sides) {
    if major<=tube || sides<3 {return 0;}
    let id=en_round(e,major,tube,segments,sides);
    let next=id;
    if next && segments>=96 && !load64(en_mesh(e,next)+72) {
        let mid=en_round(e,major,tube,48,en_min(sides,8));
        if mid && engine_lod(e,id,mid,176) {next=mid;}
    }
    if next && segments>=32 && !load64(en_mesh(e,next)+72) {
        let low=en_round(e,major,tube,16,4);if low {engine_lod(e,next,low,36);}
    }
    return id;
}

// Average unit face normals on either side of a profile station. Preserve
// creases sharper than 45 degrees and collapse each smooth pole to one axis.
fn en_profile_normal(out,p,adjacent,step,dy,dr) {
    // Millimetre differences of 1 or 2 still need a precise unit length.
    en_vec(out,dy*1000000,-dr*1000000,0);fixed3_normalize(out);
    if !load64(p) && render__abs(load64(out+8))>707106 {
        return en_vec(out,0,1000000-2000000*(dr>0),0);
    }
    if adjacent {
        let scale=step*1000000;
        let q=en_vec(out+48,scale*(load64(adjacent+8)-load64(p+8)),scale*(load64(p)-load64(adjacent)),0);
        if fixed3_normalize(q) && load64(out)*load64(q)+load64(out+8)*load64(q+8)>707106000000 {
            en_vec(out,load64(out)+load64(q),load64(out+8)+load64(q+8),0);
            fixed3_normalize(out);
        }
    }
    return out;
}
// Turn an ordered profile of (radius, height) pairs in millimetres around
// the Y axis. Walk up the outside and down the inside. Repeat the first
// pair to close the contour. By default segments preserve hard edges.
fn en_lathe(e,profile,count,segments,smooth) {
    if !e || !profile || count<2 || count>512 || segments<3 || segments>1024 {return 0;}
    let i=0;
    while i<count {
        let p=profile+i*16;
        if load64(p)<0 || load64(p)>10000000 || !en_coord(load64(p+8)) {return 0;}
        i=i+1;
    }
    let bytes=(count-1)*segments*192;
    let data=en_alloc(bytes);if !data {return 0;}
    let n=0;i=0;
    while i<count-1 {
        let p=profile+i*16;
        let r0=load64(p);let y0=load64(p+8);let r1=load64(p+16);let y1=load64(p+24);
        let dr=r1-r0;let dy=y1-y0;let norm=fixed3_root(dr*dr+dy*dy);
        if norm && (r0 || r1) {
            if smooth {
                let prev=0;let next=0;
                let last=profile+(count-1)*16;
                let loop=load64(profile)==load64(last) && load64(profile+8)==load64(last+8);
                if i {prev=p-16;}else if loop {prev=last-16;}
                if i+2<count {next=p+32;}else if loop {next=profile+16;}
                en_profile_normal(e+7168,p,prev,-1,dy,dr);
                en_profile_normal(e+7192,p+16,next,1,dy,dr);
            }
            let j=0;
            while j<segments {
                let t=0;
                while t<6 {
                    let top=t==1 || t==4 || t==5;let edge=t==1 || t==2 || t==5;
                    if (t<3 && r0) || (t>=3 && r1) {
                        let angle=360000*(j+edge)/segments;
                        let c=fixed3_cos(angle);let s=fixed3_sin(angle);
                        let v=data+n*32;let r=r0+dr*top;
                        render_float(v,r*c/1000,1000000);render_float(v+4,y0+dy*top,1000);
                        render_float(v+8,r*s/1000,1000000);
                        if smooth {
                            let a=e+7168+24*top;
                            render_float(v+12,load64(a)*c/1000000,1000000);
                            render_float(v+16,load64(a+8),1000000);
                            render_float(v+20,load64(a)*s/1000000,1000000);
                        }else {
                            render_float(v+12,dy*c/norm,1000000);render_float(v+16,-dr,norm);
                            render_float(v+20,dy*s/norm,1000000);
                        }
                        render_float(v+24,j+edge,segments);render_float(v+28,i+top,count-1);n=n+1;
                    }
                    t=t+1;
                }
                j=j+1;
            }
        }
        i=i+1;
    }
    let id=engine_mesh(e,data,n);en_release(data,bytes);return id;
}
// Retain the profile, including holes and bevels. Only reduce the number
// of meridians. With 48 meridians at 176 pixels the chord error is below
// one fifth of a pixel. An application-supplied LOD link always wins.
fn en_lathe_levels(e,profile,count,segments,smooth) {
    let id=en_lathe(e,profile,count,segments,smooth);let next=id;
    if next && segments>=96 && !load64(en_mesh(e,next)+72) {
        let mid=en_lathe(e,profile,count,48,smooth);
        if mid && engine_lod(e,id,mid,176) {next=mid;}
    }
    if next && segments>=28 && !load64(en_mesh(e,next)+72) {
        let low=en_lathe(e,profile,count,16,smooth);if low {engine_lod(e,next,low,36);}
    }
    return id;
}
fn engine_lathe(e,profile,count,segments) {return en_lathe_levels(e,profile,count,segments,0);}
fn engine_smooth_lathe(e,profile,count,segments) {return en_lathe_levels(e,profile,count,segments,1);}
// Chamfered cylinder or washer. Inner radius zero gives solid end caps.
fn engine_drum(e,outer,inner,height,bevel,segments) {
    if !e || outer<1 || outer>10000000 || inner<0 || inner>=outer ||
       height<1 || height>10000000 || bevel<0 || bevel>height/2 ||
       bevel>(outer-inner)/2 {return 0;}
    let a=e+6656;let lo= -height/2;let hi=lo+height;
    let cut=bevel;if !inner {cut=0;}
    store64(a,inner+cut);store64(a+8,lo);
    store64(a+16,outer-bevel);store64(a+24,lo);
    store64(a+32,outer);store64(a+40,lo+bevel);
    store64(a+48,outer);store64(a+56,hi-bevel);
    store64(a+64,outer-bevel);store64(a+72,hi);
    store64(a+80,inner+cut);store64(a+88,hi);
    store64(a+96,inner);store64(a+104,hi-cut);
    store64(a+112,inner);store64(a+120,lo+cut);
    store64(a+128,inner+cut);store64(a+136,lo);
    return engine_lathe(e,a,9,segments);
}

// A horizontal XZ grid, with UV from the -X,-Z corner. Extra vertices let
// the software adapter interpolate lighting over very large surfaces.
fn engine_plane(e,width,depth,cols,rows) {
    if !e || width<1 || depth<1 || width>100000000 || depth>100000000 ||
       cols<1 || cols>512 || rows<1 || rows>512 {return 0;}
    let bytes=cols*rows*192;
    let data=en_alloc(bytes);if !data {return 0;}
    let index=0;
    while index<cols*rows*6 {
        let corner=index%6;
        let x=(index/6)%cols+(corner==1 || corner==2 || corner==5);
        let y=index/6/cols+(corner==1 || corner==4 || corner==5);
        let v=data+index*32;
        render_float(v,(2*x-cols)*width,2000*cols);render_float(v+4,0,1);
        render_float(v+8,(2*y-rows)*depth,2000*rows);
        render_float(v+12,0,1);render_float(v+16,1,1);render_float(v+20,0,1);
        render_float(v+24,x,cols);render_float(v+28,y,rows);index=index+1;
    }
    let id=engine_mesh(e,data,index);en_release(data,bytes);return id;
}

// A studio cyclorama facing +Z. The flat floor at Y=0 rolls into the
// wall at Z=-distance. Carry the wall up to four times the setback so
// even a ray reflected at 75 degrees from the centre still meets it.
// Build once in local space, with the same bounds for all camera passes.
fn engine_backdrop(e,distance,radius) {
    if !e || distance<1 || distance>10000000 || radius<1 || radius>=distance {return 0;}
    let columns=48;let rows=60;let count=columns*rows*6;
    let data=en_alloc(count*32);if !data {return 0;}
    let i=0;
    while i<count {
        let c=i%6;let x=i/6%columns+(c==1 || c==2 || c==5)-24;
        let row=i/6/columns+(c==1 || c==4 || c==5);
        // Keep sub-millimetre positions through the tangent joins.
        let z=distance*1000000;let y=0;let nx=0;let ny=1000000;let nz=0;
        if row<=26 {
            z=z-(2*distance-radius)*row*1000000/26;
        }else {
            let angle=en_min(row-26,24)*3750;
            ny=fixed3_cos(angle);nz=fixed3_sin(angle);
            y=radius*(1000000-ny);z=radius*(1000000-nz)-z;
            if row>50 {y=y+(4*distance-radius)*(row-50)*100000;}
        }
        // Outside the central wall, curve both wings forward by 2d.
        // For z += 2d*t^2 the normal gains an X component of -4t*nz.
        let side=render__abs(x)-12;
        if side>0 {
            z=z+2*distance*side*side*1000000/144;
            nx= -nz*side/3;if x<0 {nx= -nx;}
            let length=fixed3_root(nx*nx+ny*ny+nz*nz);
            nx=nx*1000000/length;ny=ny*1000000/length;nz=nz*1000000/length;
        }
        let v=data+i*32;
        render_float(v,x*distance,12000);render_float(v+4,y,1000000000);render_float(v+8,z,1000000000);
        render_float(v+12,nx,1000000);render_float(v+16,ny,1000000);render_float(v+20,nz,1000000);
        render_float(v+24,x+24,columns);render_float(v+28,row,rows);
        i=i+1;
    }
    let id=engine_mesh(e,data,count);en_release(data,count*32);return id;
}

// A floor-anchored vertical accent. The backdrop starts at zero, so
// twice the Y centre of its mesh bounds is the full wall height.
fn engine_backdrop_strip(e,backdrop,width,depth) {
    let m=en_mesh(e,backdrop);if !m {return 0;}
    return en_box(e,width,2*load64(m+48),depth,1);
}
