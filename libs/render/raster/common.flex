import "../path/math.flex";

// Launch words: width, height, private scene, bins, projected triangles,
// references, optional pinned ID output, display curve. Each bin is two
// words (count, reference offset). Bin -1 holds two allocation counters.
fn rz_pair(x,y) {return (x&4294967295)|(y<<32);}
fn rz_x(p) {return (p<<32)>>32;}
fn rz_y(p) {return p>>32;}
fn rz_film(w,p) {return (p*load64(w+544)+32768)>>16;}
fn rz_warp(lens,u,v) {
    let r=262144;
    if film_abs(u)<131072 && film_abs(v)<131072 {r=pt_min(r,pt_mul(u,u)+pt_mul(v,v));}
    return 65536+pt_mul(r,rz_x(lens)+pt_mul(r,rz_y(lens)));
}
fn rz_film_pair(w,x,y) {
    let u=rz_film(w,x);let v=rz_film(w,y);let lens=load64(w+520);
    if lens {
        let f=rz_warp(lens,u,v);
        u=pt_mul(u,f);v=pt_mul(v,f);
    }
    return rz_pair(u,v);
}
// Apply the same lens polynomial for bin lookup, edge coverage and mesh
// interpolation. Geometry is still clipped and rasterized with straight edges.
fn rz_sample(x,y) {
    let w=gpu_launch_word(2);let lens=load64(w+520);
    if !lens {return rz_pair(x*256+128,y*256+128);}
    let width=gpu_launch_word(0);let height=gpu_launch_word(1);
    let a=2*x+1-width;let b=2*y+1-height;
    let f=rz_warp(lens,rz_film(w,a),rz_film(w,-b))*load64(w+528);
    let u=width*128+((a*f+16777216)>>25);let v=height*128+((b*f+16777216)>>25);
    return rz_pair(pt_clamp(u,0,width*256-1),pt_clamp(v,0,height*256-1));
}
fn rz_float(x) {
    // Split signed integers up to 44 bits, including 8K subpixel areas.
    return gpu_f32_add(gpu_f32_mul(pt_small(x>>22),0x4a800000),pt_small(x&4194303));
}
fn rz_weight(s,area) {return gpu_f32_mul(s,rz_float(area));}
fn rz_bin_base() {return gpu_launch_word(3)+16;}
fn rz_bin_side(size,shift) {return ((size-1)>>shift)+1;}
fn rz_bin_count(w,h,shift) {return rz_bin_side(w,shift)*rz_bin_side(h,shift);}
// A bounding rectangle picks exactly one of three bin sizes. Its packed
// descriptor contains first bin, row stride, run length and row count.
fn rz_rectangle(x0,y0,x1,y1) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);
    let shift=3;let base=0;
    while shift<9 && ((x1>>shift)-(x0>>shift)+1)*((y1>>shift)-(y0>>shift)+1)>64 {
        base=base+rz_bin_count(w,h,shift);shift=shift+3;
    }
    let stride=rz_bin_side(w,shift);
    let first=base+(y0>>shift)*stride+(x0>>shift);
    let columns=(x1>>shift)-(x0>>shift)+1;
    let rows=(y1>>shift)-(y0>>shift)+1;
    return first|(stride<<24)|(columns<<36)|(rows<<48);
}
fn rz_references(rect,index,refs) {
    let stride=(rect>>24)&4095;let cols=(rect>>36)&4095;let rows=rect>>48;
    let start=rz_bin_base()+(rect&16777215)*16;let y=0;
    while y<rows {
        let x=0;
        while x<cols {
            let bin=start+x*16;let slot=gpu_device_add64(bin,1);
            if refs {gpu_store_u32(refs+(load64(bin+8)+slot)*4,index);}
            x=x+1;
        }
        start=start+stride*16;y=y+1;
    }
    return 0;
}
