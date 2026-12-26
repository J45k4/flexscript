// Top-down RGBA8 to limited-range BT.709. Average the four source
// samples before rounding chroma, keeping eight usable bits per plane.
// The encoder accepts already converted planar Y, Cb, Cr as well.
import "common.flex";
import "avc_color.flex";

fn avce_rgba(src,width,height,dst,stride,area) {
    let line=0;let u=dst+area;let v=u+area/4;
    while line<height {
        let c=0;
        while c<width {
            let p=src+c*4;
            let a=bytes_load32(p);let b=bytes_load32(p+4);
            let d=bytes_load32(p+width*4);let e=bytes_load32(p+width*4+4);
            avce_quad(a,b,d,e,dst+c,stride,u+(c>>1),v+(c>>1));
            c=c+2;
        }
        line=line+2;src=src+width*8;dst=dst+stride*2;
        u=u+(stride>>1);v=v+(stride>>1);
    }
    return 1;
}
// Include only real samples in the conversion. Extend the visible edges
// to whole macroblocks for prediction, filtering and reference storage.
fn avce_plane(dst,src,w,h,stride,rows) {
    if src && w==stride {bytes_copy(dst,src,w*h);}
    if w<stride {
        let i=0;
        while i<h {
            let p=dst+i*stride;
            if src {bytes_copy(p,src+i*w,w);}
            bytes_fill(p+w,load8(p+w-1),stride-w);i=i+1;
        }
    }
    let p=dst+h*stride;
    while h<rows {bytes_copy(p,p-stride,stride);p=p+stride;h=h+1;}
    return 1;
}
fn avce_input(b,src,planar) {
    let w=load64(b+32);let h=load64(b+40);
    let stride=load64(b+48)*16;let rows=load64(b+56)*16;
    let n=stride*rows;let p=load64(b+184);
    if !planar {avce_rgba(src,w,h,p,stride,n);src=0;}
    avce_plane(p,src,w,h,stride,rows);
    if src {src=src+w*h;}
    avce_plane(p+n,src,w/2,h/2,stride/2,rows/2);
    if src {src=src+w*h/4;}
    return avce_plane(p+n+n/4,src,w/2,h/2,stride/2,rows/2);
}
