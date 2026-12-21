// CPU images are caller-owned, tightly packed, top down. A plane is one word
// per pixel. RGB uses the renderer's three unsigned Q12 lanes. Masks are Q12.
import "../../lib/bytes.flex";

fn comp__size(w,h) {
    return w>0 && h>0 && w<=65536 && h<=65536 && w*h<=268435456;
}

fn comp__release(p,bytes) {
    if p>0 {syscall(11,p,bytes,0,0,0,0);}
    return 0;
}

fn comp__clamp(x,lo,hi) {
    if x<lo {return lo;}
    if x>hi {return hi;}
    return x;
}

fn comp__abs(x) {if x<0 {return -x;}return x;}
fn comp__sat(x) {return comp__clamp(x,0,65535);}
fn comp__mask(x) {return comp__clamp(x,0,4096);}

fn comp_pack(r,g,b) {
    return comp__sat(r)|(comp__sat(g)<<16)|(comp__sat(b)<<32);
}

fn comp_r(c) {return c&65535;}
fn comp_g(c) {return (c>>16)&65535;}
fn comp_b(c) {return (c>>32)&65535;}

fn comp__signed16(x) {return (x<<48)>>48;}
fn comp_motion_x(v) {return (v<<32)>>32;}
fn comp_motion_y(v) {return v>>32;}

fn comp__luma(r,g,b) {
    // Rec.709 luminance. The weights sum to 65536.
    return (13933*r+46871*g+4732*b+32768)>>16;
}

fn comp__scale(c,gain) {
    return comp_pack((comp_r(c)*gain+2048)>>12,
                     (comp_g(c)*gain+2048)>>12,
                     (comp_b(c)*gain+2048)>>12);
}

fn comp__mix(a,b,t) {
    let s=4096-t;
    return ((comp_r(a)*s+comp_r(b)*t+2048)>>12)
          |(((comp_g(a)*s+comp_g(b)*t+2048)>>12)<<16)
          |(((comp_b(a)*s+comp_b(b)*t+2048)>>12)<<32);
}
