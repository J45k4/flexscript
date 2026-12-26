// Optional full-size and constrained-address-space checks. See motion.md.
import "../../libs/image/motion.flex";

fn mt_limit_axis(c,w,h) {
    let a=image_create(c,w,h,0);if !a {return 1;}
    bytes_fill(image_pixels(a),255,w*h*4);
    let b=image_clone(c,a);if !b {return 2;}
    bytes_store32(image_pixels(b)+w*h*4-4,0xff000000);
    let f=image_flow(c,a,b);
    if !f || image_error(c) {return 3;}
    let out=image_interpolate_flow(c,a,b,f,32768);
    if !out || image_error(c) || image_width(out)!=w || image_height(out)!=h {return 4;}
    if load8(image_pixels(out)+w*h*4-1)!=255 {return 5;}
    image_flow_free(f);image_free(out);image_free(b);image_free(a);
    return 0;
}
fn mt_limit_full(c) {
    let a=image_create(c,8000,5000,0);if !a {return 6;}
    bytes_fill(image_pixels(a),255,160000000);
    let b=image_clone(c,a);if !b {return 7;}
    // An isolated translating patch and a stationary corner prevent an
    // exact-scroll shortcut. This exercises the full projected grid.
    bytes_store32(image_pixels(a),0xff000000);bytes_store32(image_pixels(b),0xff000000);
    let y=0;
    while y<96 {
        let p=(2450+y)*32000+3960*4;
        let x=0;
        while x<96 {
            let rgba=0xff000000|(((x*37+y*43+x*y*3)&127)*0x10101);
            bytes_store32(image_pixels(a)+p+4*x,rgba);
            bytes_store32(image_pixels(b)+p+4*x+64,rgba);x=x+1;
        }
        y=y+1;
    }
    let f=image_flow(c,a,b);
    if !f || image_error(c) || image_flow_cut(f) {return 8;}
    let out=image_interpolate_flow(c,a,b,f,32768);
    if !out || image_error(c) {return 9;}
    let sample=2498*32000+4008*4;
    if bytes_load32(image_pixels(out)+sample+32)!=bytes_load32(image_pixels(a)+sample) {return 10;}
    if bytes_load32(image_pixels(out)+159999996)!=0xffffffff {return 11;}
    image_flow_free(f);image_free(out);image_free(b);image_free(a);
    return 0;
}
fn mt_limit_pressure(c) {
    // At 64 MiB the two frames and first pyramid level fit. The next level
    // does not. Repeating the operation checks that partial results unwind.
    let a=image_create(c,2600,2460,0);if !a {return 12;}
    bytes_fill(image_pixels(a),255,2600*2460*4);
    let b=image_clone(c,a);if !b {return 13;}
    bytes_store32(image_pixels(b),0xff000000);
    let k=0;
    while k<4 {
        if image_flow(c,a,b) || !image_error(c) {return 14;}
        k=k+1;
    }
    let scratch=alloc(14000000);if scratch<=0 {return 15;}
    syscall(11,scratch,14000000,0,0,0,0);image_free(b);
    // The output now fits, but the history allocation cannot succeed.
    let s=image_stabilizer(c,2600,2460,8);if !s {return 16;}
    k=0;
    while k<4 {
        if image_stabilize(c,s,a) || !image_error(c) {return 17;}
        k=k+1;
    }
    scratch=alloc(39000000);if scratch<=0 {return 18;}
    syscall(11,scratch,39000000,0,0,0,0);
    image_stabilizer_free(s);image_free(a);

    // At HD size, keep just enough room for the result but not for its
    // projected grid. The borrowed flow must survive a failed interpolation.
    a=image_create(c,1920,1080,0);if !a {return 19;}
    bytes_fill(image_pixels(a),255,1920*1080*4);
    b=image_clone(c,a);if !b {return 20;}
    bytes_store32(image_pixels(b),0xff000000);
    let f=image_flow(c,a,b);if !f {return 21;}
    scratch=alloc(39000000);if scratch<=0 {return 22;}
    if image_interpolate_flow(c,a,b,f,32768) || !image_error(c) {return 23;}
    let check=alloc(8400000);if check<=0 {return 24;}
    syscall(11,check,8400000,0,0,0,0);syscall(11,scratch,39000000,0,0,0,0);
    let out=image_interpolate_flow(c,a,b,f,32768);if !out || image_error(c) {return 25;}
    image_free(out);image_flow_free(f);image_free(a);image_free(b);return 0;
}
fn main(argc,argv) {
    let c=image_context_scalar();if !c {return 26;}
    let code=0;let pressure=0;
    if argc==2 {
        let arg=load64(argv+8);let i=0;
        while load8(arg+i) && load8(arg+i)==load8("pressure"+i) {i=i+1;}
        pressure=i==8 && !load8(arg+i);
    }
    if pressure {code=mt_limit_pressure(c);}
    else {
        code=mt_limit_axis(c,1,16384);
        if !code {code=mt_limit_axis(c,16384,1);}
        if !code {code=mt_limit_full(c);}
    }
    image_context_free(c);return code;
}
