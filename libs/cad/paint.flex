// UV coordinates are per triangle corner in millionths. V grows down, as
// in the top-to-bottom RGBA8 paint buffer. A seam has two UVs and one point.
import "sculpt.flex";

fn cad_uv_copy(c) {
    if !cfm_valid(c) {return 0;}
    let n=48*cad_cage_triangles(c);
    let uv=ct_storage(n);if !uv || !cg_charge(n/8) {return 0;}
    if load64(c+16) {bytes_copy(uv,load64(c+16),n);}
    else {let i=0;while i<n {store64(uv+i,0);i=i+8;}}
    return cg_v(load64(c),load64(c+8),uv);
}
fn cad_uv_corner(c,i,k) {
    if !c || !load64(c+16) || i<0 || i>=cad_cage_triangles(c) || k<0 || k>2 {return 0;}
    return load64(c+16)+48*i+16*k;
}
fn cfm_uv_ok(u,v) {return u>=0 && u<=1000000 && v>=0 && v<=1000000;}
fn cad_uv_set(c,i,k,u,v) {
    let dst=cad_uv_corner(c,i,k);
    if !dst || !cfm_uv_ok(u,v) {return cg_fail("UVs need a valid face corner and 0..1000000 coordinates");}
    store64(dst,u);store64(dst+8,v);return 1;
}
fn cfm_unit_uv(p,box,axis) {
    let lo=load64(box+axis*8);let span=load64(box+axis*8+24)-lo;
    if !span {return 500000;}
    return loop_round((load64(p+axis*8)-lo)*1000000,span);
}
fn cfm_uv_project(c,u,v,tile) {
    let out=cad_uv_copy(c);if !out {return 0;}
    let box=cfm_bounds(c);let i=0;
    while i<cad_cage_triangles(c) && cg_charge(3) {
        let t=cad_cage_face(c,i);let axis=0;let flip=0;
        if tile {
            let n=cg_triangle_normal(cad_cage_point(c,load64(t)),cad_cage_point(c,load64(t+8)),cad_cage_point(c,load64(t+16)));
            if !n {return cg_fail("Cannot unwrap a degenerate triangle");}
            if cg_abs(load64(n+8))>cg_abs(load64(n)) {axis=1;}
            if cg_abs(load64(n+16))>cg_abs(load64(n+axis*8)) {axis=2;}
            flip=load64(n+axis*8)<0;
            u=(axis+1)%3;v=(axis+2)%3;
        }
        let k=0;
        while k<3 {
            let p=cad_cage_point(c,load64(t+k*8));
            let x=cfm_unit_uv(p,box,u);let y=1000000-cfm_unit_uv(p,box,v);
            if tile {
                if flip {x=1000000-x;}
                // Leave a gutter on each island for filtered sampling.
                x=(axis*1000000+10000+x*98/100)/3;
                y=(flip*1000000+10000+y*98/100)/2;
            }
            cad_uv_set(out,i,k,x,y);k=k+1;
        }
        i=i+1;
    }
    if cg_error {return 0;}
    return out;
}
fn cad_uv_planar(c,u,v) {
    if u<0 || u>2 || v<0 || v>2 || u==v {return cg_fail("Planar UVs need two distinct axes (0, 1, 2)");}
    return cfm_uv_project(c,u,v,0);
}
fn cad_uv_box(c) {return cfm_uv_project(c,0,1,1);}
// Barycentric weights for corners 1 and 2. Corner 0 gets the remainder.
fn cad_uv_hit(c,face,b,d) {
    let uv=cad_uv_corner(c,face,0);
    if !uv || !cfm_uv_ok(b,d) || b+d>1000000 {return cg_fail("UV hit lies outside the mapped face");}
    let a=1000000-b-d;
    return cg_v(loop_round(a*load64(uv)+b*load64(uv+16)+d*load64(uv+32),1000000),
        loop_round(a*load64(uv+8)+b*load64(uv+24)+d*load64(uv+40),1000000),0);
}

fn cad_texture_pixels(t) {if !t {return 0;}return load64(t+16);}
fn cad_texture_width(t) {if !t {return 0;}return load64(t);}
fn cad_texture_height(t) {if !t {return 0;}return load64(t+8);}
fn cfm_rgba(dst,rgba) {
    store8(dst,(rgba>>24)&255);store8(dst+1,(rgba>>16)&255);
    store8(dst+2,(rgba>>8)&255);store8(dst+3,rgba&255);
    return 0;
}
fn cad_texture(w,h,rgba) {
    if w<1 || w>4096 || h<1 || h>4096 || rgba<0 || rgba>4294967295 {return cg_fail("Expected 1..4096 pixels per side and RRGGBBAA");}
    let n=w*h;
    if !cg_charge(n) {return 0;}
    let data=ct_storage(n*4);if !data {return 0;}
    let i=0;
    while i<n {cfm_rgba(data+i*4,rgba);i=i+1;}
    return cg_v(w,h,data);
}
fn cad_texel(t,x,y) {
    if !t || x<0 || x>=load64(t) || y<0 || y>=load64(t+8) {return cg_fail("Texel outside texture");}
    let p=load64(t+16)+(y*load64(t)+x)*4;
    return (load8(p)<<24)|(load8(p+1)<<16)|(load8(p+2)<<8)|load8(p+3);
}
// Source over, unpremultiplied. Keep both contributions at full precision
// until the last divide so colour stays stable on transparent borders.
fn cfm_over(dst,rgba,amount) {
    let a=loop_round((rgba&255)*amount,1000000);if !a {return 0;}
    let old=(255-a)*load8(dst+3);let total=255*a+old;let k=0;
    while k<3 {
        let v=(rgba>>(24-k*8))&255;
        store8(dst+k,loop_round(v*255*a+old*load8(dst+k),total));k=k+1;
    }
    store8(dst+3,loop_round(total,255));return 1;
}
fn cfm_min(a,b) {if a<b {return a;}return b;}
fn cfm_max(a,b) {if a>b {return a;}return b;}
// A swept circular brush visits each pixel at most once per segment. Pixel
// centres are integral in the texture and computed here with eight subpixel bits.
fn cad_paint_stroke(t,u,v,s,r,radius,rgba,opacity) {
    if !t || !cfm_uv_ok(u,v) || !cfm_uv_ok(s,r) || radius<1 || radius>4096 ||
        rgba<0 || rgba>4294967295 || opacity<0 || opacity>1000 {
        return cg_fail("Invalid UV stroke, radius, RRGGBBAA or opacity");
    }
    if !opacity || !(rgba&255) {return 1;}
    let w=load64(t);let h=load64(t+8);
    let ax=loop_round(u*(w-1)*256,1000000);let ay=loop_round(v*(h-1)*256,1000000);
    let bx=loop_round(s*(w-1)*256,1000000);let by=loop_round(r*(h-1)*256,1000000);
    let dx=bx-ax;let dy=by-ay;let length=dx*dx+dy*dy;
    let x0=cfm_max(0,cfm_min(ax,bx)/256-radius);let x1=cfm_min(w-1,cfm_max(ax,bx)/256+radius);
    let y0=cfm_max(0,cfm_min(ay,by)/256-radius);let y1=cfm_min(h-1,cfm_max(ay,by)/256+radius);
    if !cg_charge((x1-x0+1)*(y1-y0+1)) {return 0;}
    let y=y0;
    while y<=y1 {
        let x=x0;
        while x<=x1 {
            let px=x*256-ax;let py=y*256-ay;
            if length {
                let k=cfm_max(0,cfm_min(1000000,loop_round((px*dx+py*dy)*1000000,length)));
                px=px-loop_round(dx*k,1000000);py=py-loop_round(dy*k,1000000);
            }
            let d2=px*px+py*py;
            if d2<radius*radius*65536 {
                let amt=cfm_falloff(cg_sqrt(d2),radius*256);
                cfm_over(load64(t+16)+(y*w+x)*4,rgba,loop_round(amt*opacity,1000));
            }
            x=x+1;
        }
        y=y+1;
    }
    return 1;
}
fn cad_paint_uv(t,u,v,radius,rgba,opacity) {return cad_paint_stroke(t,u,v,u,v,radius,rgba,opacity);}
fn cad_paint_face(t,c,face,b,d,radius,rgba,opacity) {
    let hit=cad_uv_hit(c,face,b,d);if !hit {return 0;}
    return cad_paint_uv(t,load64(hit),load64(hit+8),radius,rgba,opacity);
}
