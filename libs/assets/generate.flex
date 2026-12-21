// Q16 procedural geometry. Y is up. Every generator returns an owned asset
// with material 1. Surface patches split along the 0--2 diagonal.
import "core.flex";
fn ageo_patch(a,p,first,second,flags) {
    if first && !ax_emit(a,p,p+64,p+128,1,-1,flags) {return 0;}
    if second && !ax_emit(a,p,p+128,p+192,1,-1,flags) {return 0;}
    return 1;
}
fn asset_box(width,height,depth) {
    if width<=0 || height<=0 || depth<=0 || !ax_coord(width) || !ax_coord(height) || !ax_coord(depth) {return 0;}
    let p=alloc(280);if p<=0 {return 0;}let a=asset_create(12,1);if !a {return ax_drop(p,280);}
    let size=ax_xyz(p+256,width,height,depth);let face=0;
    while face<6 {
        let axis=(face/2)*8;let u=(axis+8)%24;let v=(axis+16)%24;let f=face&1;
        if !f {let tmp=u;u=v;v=tmp;}
        let j=0;while j<4 {
            let q=p+64*j;let x=j==1 || j==2;let y=j>=2;
            ax_corner(q,0,0,0,x*65536,y*65536,0,0,0);
            store64(q+axis,f*load64(size+axis)-load64(size+axis)/2);
            store64(q+u,x*load64(size+u)-load64(size+u)/2);
            store64(q+v,y*load64(size+v)-load64(size+v)/2);
            store64(q+40+axis,(f*2-1)*65536);j=j+1;
        }
        ageo_patch(a,p,1,1,3);face=face+1;
    }
    ax_drop(p,280);return a;
}
fn ageo_height(samples,nx,i,j) {if !samples {return 0;}return load64(samples+8*(j*(nx+1)+i));}
fn ageo_grid_corner(p,samples,nx,nz,width,depth,i,j) {
    let h=ageo_height(samples,nx,i,j);let x=ax_round(width*i,nx)-width/2;let z=ax_round(depth*j,nz)-depth/2;
    ax_corner(p,x,h,z,ax_round(i*65536,nx),ax_round(j*65536,nz),0,65536,0);
    if !samples {return 1;}
    let l=ax_max(i-1,0);let r=ax_min(i+1,nx);let b=ax_max(j-1,0);let f=ax_min(j+1,nz);
    let dx=ageo_height(samples,nx,r,j)-ageo_height(samples,nx,l,j);
    let dz=ageo_height(samples,nx,i,f)-ageo_height(samples,nx,i,b);
    let sx=ax_round(width*r,nx)-ax_round(width*l,nx);let sz=ax_round(depth*f,nz)-ax_round(depth*b,nz);
    return ax_unit(p+40,ax_round(-dx*65536,sx),65536,ax_round(-dz*65536,sz));
}
// Samples are row-major (nx+1)*(nz+1) signed Q16 heights, or zero for a plane.
fn asset_heightfield(samples,nx,nz,width,depth) {
    if nx<1 || nx>65536 || nz<1 || nz>65536 || nx*nz>1048576 ||
        !ax_coord(width) || !ax_coord(depth) || width<nx || depth<nz {return 0;}
    if samples {
        let k=0;while k<(nx+1)*(nz+1) {if !ax_coord(load64(samples+k*8)) {return 0;}k=k+1;}
    }
    let p=alloc(256);if p<=0 {return 0;}
    let a=asset_create(2*nx*nz,1);if !a {return ax_drop(p,256);}
    let j=0;while j<nz {
        let i=0;while i<nx {
            ageo_grid_corner(p,samples,nx,nz,width,depth,i,j);
            ageo_grid_corner(p+64,samples,nx,nz,width,depth,i,j+1);
            ageo_grid_corner(p+128,samples,nx,nz,width,depth,i+1,j+1);
            ageo_grid_corner(p+192,samples,nx,nz,width,depth,i+1,j);
            ageo_patch(a,p,1,1,3);i=i+1;
        }
        j=j+1;
    }
    ax_drop(p,256);return a;
}
fn asset_grid(nx,nz,width,depth) {return asset_heightfield(0,nx,nz,width,depth);}
fn ageo_sine(r,ang) {return ax_round(r*fixed3_sin(ang),1000000);}
fn ageo_cosine(r,ang) {return ax_round(r*fixed3_cos(ang),1000000);}
fn ageo_round_corner(p,major,r,segments,rings,i,j) {
    let a=ax_round(i*360000,segments);let b=ax_round(j*360000,rings);
    if !major {b=ax_round(j*180000,rings)-90000;}
    let width=major+ageo_cosine(r,b);let radial=ageo_cosine(65536,b);
    ax_corner(p,ageo_cosine(width,a),ageo_sine(r,b),ageo_sine(width,a),
        ax_round(i*65536,segments),ax_round(j*65536,rings),
        ageo_cosine(radial,a),ageo_sine(65536,b),ageo_sine(radial,a));
    ax_normalize(p+40);return 1;
}
fn ageo_round(major,r,segments,rings) {
    if r<1 || !ax_coord(r) || major<0 || !ax_coord(major) || !ax_coord(major+r) ||
        (major && major<=r) || segments<3 || segments>65536 || rings<2 || rings>65536 ||
        (major && rings<3) || segments*rings>1048576 {return 0;}
    let count=2*segments*rings;if !major {count=count-2*segments;}
    let p=alloc(280);if p<=0 {return 0;}let a=asset_create(count,1);if !a {return ax_drop(p,280);}
    let j=0;while j<rings {
        let i=0;while i<segments {
            ageo_round_corner(p,major,r,segments,rings,i,j);
            ageo_round_corner(p+64,major,r,segments,rings,i,j+1);
            ageo_round_corner(p+128,major,r,segments,rings,i+1,j+1);
            ageo_round_corner(p+192,major,r,segments,rings,i+1,j);
            let first=major || j+1<rings;let second=major || j>0;
            if !first {store64(p+128+24,ax_round((2*i+1)*32768,segments));}
            if !second {store64(p+24,ax_round((2*i+1)*32768,segments));}
            // Reject tessellation finer than the Q16 spatial lattice.
            if (first && !ax_face(p+256,p,p+64,p+128)) || (second && !ax_face(p+256,p,p+128,p+192)) {
                ax_drop(p,280);return asset_free(a);
            }
            ageo_patch(a,p,first,second,3);i=i+1;
        }
        j=j+1;
    }
    ax_drop(p,280);return a;
}
fn asset_sphere(radius,segments,rings) {return ageo_round(0,radius,segments,rings);}
fn asset_torus(major,minor,segments,rings) {
    if major<=0 {return 0;}return ageo_round(major,minor,segments,rings);
}
fn ageo_side(p,bottom,top,height,segments,i,upper) {
    let r=bottom;if upper {r=top;}
    let angle=ax_round(i*360000,segments);
    ax_corner(p,ageo_cosine(r,angle),upper*height-height/2,ageo_sine(r,angle),
        ax_round(i*65536,segments),upper*65536,0,0,0);
    return ax_unit(p+40,ageo_cosine(height,angle),bottom-top,ageo_sine(height,angle));
}
fn ageo_cap(a,p,r,y,segments,i,upper) {
    let ny=(upper*2-1)*65536;ax_corner(p,0,y,0,32768,32768,0,ny,0);
    let k=0;while k<2 {
        let index=i+k;if upper {index=i+1-k;}let angle=ax_round(index*360000,segments);
        ax_corner(p+64+k*64,ageo_cosine(r,angle),y,ageo_sine(r,angle),
            32768+ageo_cosine(32768,angle),32768+ageo_sine(32768,angle),0,ny,0);k=k+1;
    }
    return ax_face(p+256,p,p+64,p+128) && ax_emit(a,p,p+64,p+128,1,-1,3);
}
fn asset_frustum(bottom,top,height,segments) {
    if bottom<0 || top<0 || (!bottom && !top) || height<=0 || segments<3 || segments>65536 ||
        !ax_coord(bottom) || !ax_coord(top) || !ax_coord(height) {return 0;}
    let p=alloc(280);if p<=0 {return 0;}
    let a=asset_create(segments*2*((bottom>0)+(top>0)),1);if !a {return ax_drop(p,280);}
    let i=0;while i<segments {
        ageo_side(p,bottom,top,height,segments,i,0);ageo_side(p+64,bottom,top,height,segments,i,1);
        ageo_side(p+128,bottom,top,height,segments,i+1,1);ageo_side(p+192,bottom,top,height,segments,i+1,0);
        ageo_patch(a,p,top,bottom,3);
        if (bottom && !ageo_cap(a,p,bottom,-height/2,segments,i,0)) ||
            (top && !ageo_cap(a,p,top,height-height/2,segments,i,1)) {ax_drop(p,280);return asset_free(a);}
        i=i+1;
    }
    ax_drop(p,280);return a;
}
fn asset_cylinder(radius,height,segments) {return asset_frustum(radius,radius,height,segments);}
fn asset_cone(radius,height,segments) {return asset_frustum(radius,0,height,segments);}
