import "hdr10_transfer.flex";
import "hdr10_pixel.flex";
import "../compositor/color.flex";

global VH_INVERSE_BYTES=36880;
fn vh_inverse_table(table) {
    let i=0;let code=0;
    while i<=4096 {
        let nits=vh_eotf(i<<18);
        store64(table+i*8,(nits+1624)/3248);
        while code<255 && (i<<18)>=comp__srgb_boundary(code) {code=code+1;}
        store8(table+32776+i,code);i=i+1;
    }
    return VH_INVERSE_BYTES;
}
fn vh_component(p,i) {return load8(p+i*2)|(load8(p+i*2+1)<<8);}
fn vh_preview(table,dst,src,w,h) {
    let n=w*h;let y=0;let c=n;
    while y<h {
        let i=y*w;let end=i+w;
        while i<end {
            let u=vh_component(src,c);let v=vh_component(src,c+n/4);
            let a=vh_monitor_pixel(table,vh_linear_pixel(table,vh_component(src,i),u,v));
            let b=vh_monitor_pixel(table,vh_linear_pixel(table,vh_component(src,i+1),u,v));
            store64(dst+4*i,a|(b<<32));
            a=vh_monitor_pixel(table,vh_linear_pixel(table,vh_component(src,i+w),u,v));
            b=vh_monitor_pixel(table,vh_linear_pixel(table,vh_component(src,i+w+1),u,v));
            store64(dst+4*(i+w),a|(b<<32));
            i=i+2;c=c+1;
        }
        y=y+2;
    }
    return dst;
}
