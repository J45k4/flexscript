import "../../libs/image/motion.flex";
import "../../libs/test.flex";

// All fixtures and ground truth are generated here. These tests need no
// codecs, external files, display, GPU or third-party image library.
fn mt_abs(n) {if n<0 {return -n;}return n;}
fn mt_pixel(i,x,y) {return bytes_load32(image_pixels(i)+y*image_stride(i)+x*4);}
fn mt_texture(x,y) {
    let v=((x*10007+y*290011)*1664525+1013904223)&0xffffffff;
    v=v*(v^0x42183211);
    return 0xff000000|((v>>19)&0x007f7f7f);
}
fn mt_frame(c,w,h,dx,dy) {
    let i=image_create(c,w,h,0);ft_assert(i,image_error(c));
    let p=image_pixels(i);let y=0;
    while y<h {
        let x=0;
        while x<w {
            bytes_store32(p,mt_texture(x-dx,y-dy));
            p=p+4;x=x+1;
        }
        y=y+1;
    }
    return i;
}
fn mt_solid(c,w,h,rgba,alpha) {
    let i=image_create(c,w,h,alpha);ft_assert(i,image_error(c));
    let p=image_pixels(i);let end=p+w*h*4;
    while p<end {bytes_store32(p,rgba);p=p+4;}
    return i;
}
fn mt_panel(i,x0,y0,w,h,color) {
    let y=0;
    while y<h {
        let p=image_pixels(i)+(y0+y)*image_stride(i)+x0*4;let x=0;
        while x<w {
            let rgba=color;
            if !rgba {rgba=mt_texture(x,y)|0x00808080;}
            bytes_store32(p,rgba);p=p+4;x=x+1;
        }
        y=y+1;
    }
    return 0;
}
fn mt_same(a,b,msg) {
    ft_assert(a && b,msg);
    ft_ne(a,b,"independently owned image");
    ft_ne(image_pixels(a),image_pixels(b),"independently owned pixels");
    ft_eq(image_width(a),image_width(b),"width preserved");
    ft_eq(image_height(a),image_height(b),"height preserved");
    ft_bytes_eq(image_pixels(a),image_pixels(b),image_width(a)*image_height(a)*4,msg);
    return 0;
}
// Unnormalized RGB absolute error, either for a single result or for the
// naive half-way blend of two endpoints. Exclude only the requested margins.
fn mt_error(a,b,truth,x0,y0,x1,y1) {
    let total=0;let y=y0;
    while y<y1 {
        let offset=image_stride(a)*y+4*x0;
        let p=image_pixels(a)+offset;let q=0;
        if b {q=image_pixels(b)+offset;}
        let ref=image_pixels(truth)+offset;let end=p+4*(x1-x0);
        while p<end {
            let k=0;
            while k<3 {
                let v=load8(p+k);
                if b {v=(v+load8(q+k)+1)/2;}
                total=total+mt_abs(v-load8(ref+k));k=k+1;
            }
            p=p+4;q=q+4;ref=ref+4;
        }
        y=y+1;
    }
    return total;
}
fn mt_pan(c) {
    let w=137;let h=91;
    let a=mt_frame(c,w,h,0,0);let b=mt_frame(c,w,h,-12,8);
    let f=image_flow(c,a,b);ft_assert(f,image_error(c));
    ft_eq(image_flow_width(f),w,"flow width");ft_eq(image_flow_height(f),h,"flow height");
    ft_eq(image_flow_cut(f),0,"translation is not a cut");
    ft_eq(image_flow_dx(f,64,43),-12*65536,"leftward Q16 displacement");
    ft_eq(image_flow_dy(f,64,43),8*65536,"downward Q16 displacement");
    ft_eq(image_flow_reverse_dx(f,52,51),12*65536,"reverse horizontal motion");
    ft_eq(image_flow_reverse_dy(f,52,51),-8*65536,"reverse vertical motion");
    ft_gt(image_flow_confidence(f,64,43),200,"high-confidence interior track");
    ft_gt(image_flow_reverse_confidence(f,52,51),200,"high-confidence inverse track");
    ft_eq(image_flow_confidence(f,1,44),0,"track leaves frame");
    ft_eq(image_flow_dx(f,w,0),0,"outside flow has no displacement");
    ft_eq(image_flow_reverse_confidence(f,0,-1),0,"outside flow has no confidence");
    let k=1;
    while k<=3 {
        let truth=mt_frame(c,w,h,-3*k,2*k);
        let out=image_interpolate_flow(c,a,b,f,k*16384);ft_assert(out,image_error(c));
        ft_eq(mt_error(out,0,truth,0,8,w,h-8),0,"quarter-step trajectory including revealed columns");
        image_free(out);image_free(truth);k=k+1;
    }
    let start=image_interpolate(c,a,b,0);let end=image_interpolate_flow(c,a,b,f,65536);
    mt_same(start,a,"t=0 clone");mt_same(end,b,"t=1 clone");
    image_free(start);image_free(end);image_free(a);image_free(b);
    ft_eq(image_flow_dx(f,64,43),-12*65536,"field outlives inputs");image_flow_free(f);
    return 0;
}
fn mt_objects(c) {
    let a=mt_frame(c,160,104,0,0);let b=image_clone(c,a);let truth=image_clone(c,a);
    mt_panel(a,18,14,32,28,0);mt_panel(b,38,22,32,28,0);mt_panel(truth,28,18,32,28,0);
    mt_panel(a,105,66,30,24,0);mt_panel(b,87,56,30,24,0);mt_panel(truth,96,61,30,24,0);
    let f=image_flow(c,a,b);ft_assert(f,image_error(c));
    ft_eq(image_flow_cut(f),0,"independent objects tracked over stationary texture");
    ft_lt(mt_abs(image_flow_dx(f,34,28)-20*65536),32768,"first object travels right");
    ft_lt(mt_abs(image_flow_dy(f,34,28)-8*65536),32768,"first object travels down");
    ft_lt(mt_abs(image_flow_dx(f,120,78)+18*65536),32768,"second object travels left");
    ft_lt(mt_abs(image_flow_dy(f,120,78)+10*65536),32768,"second object travels up");
    ft_lt(mt_abs(image_flow_dx(f,80,40)),16384,"stationary background");
    ft_gt(image_flow_confidence(f,34,28),image_flow_confidence(f,60,30),"occluded background has lower confidence");
    let out=image_interpolate_flow(c,a,b,f,32768);ft_assert(out,image_error(c));
    let direct=image_interpolate(c,a,b,32768);
    mt_same(direct,out,"reuse yields identical compensation");
    let compensated=mt_error(out,0,truth,0,0,160,104);
    let blend=mt_error(a,b,truth,0,0,160,104);
    ft_lt(compensated*3,blend,"sharp midpoint beats blending by more than 3x");
    ft_eq(mt_pixel(out,45,32),mt_pixel(truth,45,32),"moving texture is sharp");
    ft_eq(mt_pixel(out,22,30),mt_pixel(truth,22,30),"newly visible background comes from B");
    ft_eq(mt_pixel(out,65,34),mt_pixel(truth,65,34),"background still visible comes from A");
    image_free(direct);image_free(out);image_flow_free(f);image_free(truth);image_free(a);image_free(b);return 0;
}
// Three independent moving layers plus a near highlight that changes
// intensity. No single global camera path can represent these tracks.
fn mt_layers(c,t) {
    let a=image_create(c,192,132,0);ft_assert(a,image_error(c));
    let y=0;
    while y<132 {
        let x=0;
        while x<192 {
            let dx=6;let dy=1;
            if y>=44 {dx= -5;dy= -2;}
            if y>=88 {dx=3;dy=5;}
            let p=mt_texture(x-dx*t,y-dy*t);
            if x>74-3*t && x<115-3*t && y>19+t && y<113+t {
                p=mt_texture(x+3*t,y-t)|0x00808080;
                if y>=54+t && y<74+t {p=0xff000000|((180+64*t)*65793);}
            }
            bytes_store32(image_pixels(a)+4*(y*192+x),p);x=x+1;
        }
        y=y+1;
    }
    return a;
}
fn mt_parallax(c) {
    let a=mt_layers(c,-1);let b=mt_layers(c,1);let ref=mt_layers(c,0);
    let f=image_flow(c,a,b);ft_assert(f,image_error(c));
    ft_eq(image_flow_cut(f),0,"parallax is continuous motion");
    let mid=image_interpolate_flow(c,a,b,f,32768);ft_assert(mid,image_error(c));
    let error=mt_error(mid,0,ref,8,6,184,126);
    let blend=mt_error(a,b,ref,8,6,184,126);
    ft_lt(error*4,blend,"separate trajectories beat a blend under parallax");
    image_free(mid);image_flow_free(f);image_free(a);image_free(b);image_free(ref);return 0;
}
// Unrelated scenes with similar dark and light patches can have a low
// patch error even though very few tracks agree in both directions.
fn mt_night(c,side) {
    let a=image_create(c,192,128,0);ft_assert(a,image_error(c));
    let y=0;
    while y<128 {
        let x=0;
        while x<192 {
            let u=x-94;let v=y-63;let r=u*u+v*v;
            let l=12+(x+3*y)/30;if side {l=7+(4*x-y+128)/35;}
            if side && ((x+2*y)%89<20 || x>155) {l=l+140+(x%10);}
            if !side && ((r<3600 && r>1850) || (x>30 && x<60 && y>29 && y<89)) {l=l+154+(y%9);}
            bytes_store32(image_pixels(a)+4*(y*192+x),0xff000000|l*65793);
            x=x+1;
        }
        y=y+1;
    }
    return a;
}
fn mt_night_cut(c) {
    let a=mt_night(c,0);let b=mt_night(c,1);
    let f=image_flow(c,a,b);ft_assert(f,image_error(c));
    ft_eq(image_flow_cut(f),1,"unrelated shots with matching background levels");
    image_flow_free(f);image_free(a);image_free(b);return 0;
}
fn mt_fractional(c) {
    let a=mt_frame(c,144,96,0,0);let b=image_clone(c,a);
    let p=image_pixels(b);let y=0;
    while y<96 {
        let x=0;
        while x<144 {
            // Half-pixel optical displacement of (3.5,-2). Components of
            // mt_texture are <=127 so adding two channels cannot carry.
            let v=mt_texture(x-3,y+2)+mt_texture(x-4,y+2);
            bytes_store32(p,0xff000000|((v>>1)&0x007f7f7f));
            p=p+4;x=x+1;
        }
        y=y+1;
    }
    let f=image_flow(c,a,b);ft_assert(f,image_error(c));
    let error=0;let count=0;y=16;
    while y<80 {
        let x=16;
        while x<128 {
            error=error+mt_abs(image_flow_dx(f,x,y)-229376)+mt_abs(image_flow_dy(f,x,y)+131072);
            count=count+1;x=x+4;
        }
        y=y+4;
    }
    ft_lt(error,count*19661,"mean subpixel displacement error below 0.3 pixel");
    image_flow_free(f);image_free(a);image_free(b);return 0;
}
fn mt_alpha(c) {
    let a=mt_solid(c,65,43,0x000000ff,1);let b=mt_solid(c,65,43,0x000000ff,1);
    mt_panel(a,14,10,16,20,0xff00ff00);mt_panel(b,19,10,16,20,0xff00ff00);
    let middle=image_interpolate(c,a,b,32768);ft_assert(middle,image_error(c));
    ft_eq(image_has_alpha(middle),1,"preserve declared alpha");
    ft_eq(mt_pixel(middle,16,17),0x8000ff00,"half-covered edge has no hidden red");
    ft_eq(mt_pixel(middle,20,17),0xff00ff00,"fully covered object remains opaque");
    ft_eq(mt_pixel(middle,0,0),0,"transparent interpolation canonicalizes hidden colour");
    image_free(middle);image_free(a);image_free(b);
    a=mt_solid(c,1,1,0x000000ff,1);b=mt_solid(c,1,1,0xffff0000,0);
    middle=image_interpolate(c,a,b,32768);ft_assert(middle,image_error(c));
    ft_eq(mt_pixel(middle,0,0),0x80ff0000,"temporal weights include alpha");
    image_free(middle);image_free(a);image_free(b);return 0;
}
fn mt_chroma(c) {
    // Both colours have 77*R + 150*G + 29*B = 11550.
    let a=mt_solid(c,96,64,0xff004d00,0);let b=image_clone(c,a);
    mt_panel(a,20,20,24,16,0xff000096);mt_panel(b,34,14,24,16,0xff000096);
    let f=image_flow(c,a,b);ft_assert(f,image_error(c));
    ft_eq(image_flow_dx(f,32,28),14*65536,"isoluminant colour motion x");
    ft_eq(image_flow_dy(f,32,28),-6*65536,"isoluminant colour motion y");
    let out=image_interpolate_flow(c,a,b,f,32768);ft_assert(out,image_error(c));
    ft_eq(mt_pixel(out,27,17),0xff000096,"moving saturated colour remains sharp");
    ft_eq(mt_pixel(out,26,17),0xff004d00,"background adjacent to colour edge");
    image_free(out);image_flow_free(f);image_free(a);image_free(b);return 0;
}
fn mt_static_cut(c) {
    let a=mt_frame(c,119,77,0,0);let copy=image_clone(c,a);
    let f=image_flow(c,a,copy);ft_assert(f,image_error(c));
    ft_eq(image_flow_dx(f,15,32),0,"static horizontal flow");
    ft_eq(image_flow_dy(f,15,32),0,"static vertical flow");
    let out=image_interpolate_flow(c,a,copy,f,29641);
    mt_same(out,a,"static interpolation is byte-exact");
    image_free(out);image_flow_free(f);image_free(copy);
    let b=mt_solid(c,119,77,0xffeffaff,0);mt_panel(b,47,24,8,11,0xffc0bfe0);
    f=image_flow(c,a,b);ft_assert(f,image_error(c));
    ft_eq(image_flow_cut(f),1,"detect hard scene change");
    ft_eq(image_flow_confidence(f,15,32),0,"a cut has no reliable tracks");
    out=image_interpolate_flow(c,a,b,f,32767);mt_same(out,a,"cut holds earlier scene");
    image_free(out);out=image_interpolate_flow(c,a,b,f,32768);mt_same(out,b,"cut switches at half time");
    image_free(out);image_flow_free(f);
    let s=image_stabilizer(c,119,77,8);ft_assert(s,image_error(c));
    out=image_stabilize(c,s,a);mt_same(out,a,"first frame unchanged");image_free(out);
    out=image_stabilize(c,s,a);mt_same(out,a,"static stabilization is byte-exact");image_free(out);
    let moved=mt_frame(c,119,77,4,0);
    out=image_stabilize(c,s,moved);ft_assert(out,image_error(c));image_free(out);image_free(moved);
    out=image_stabilize(c,s,b);mt_same(out,b,"cut clears a pending correction");
    image_free(out);image_stabilizer_free(s);image_free(a);image_free(b);return 0;
}
fn mt_jitter(c) {
    let w=176;let h=112;let s=image_stabilizer(c,w,h,8);ft_assert(s,image_error(c));
    let fixed=mt_frame(c,w,h,0,0);let raw=0;let stable=0;let k=0;
    while k<10 {
        let dx=0;let dy=0;
        if k {dx=3;dy= -2;if !(k&1) {dx= -3;dy=2;}}
        let input=mt_frame(c,w,h,dx,dy);
        // Disagreeing foreground tracks should not drag the camera.
        mt_panel(input,22+k*8,42,50,42,0);
        let out=image_stabilize(c,s,input);ft_assert(out,image_error(c));
        raw=raw+mt_error(input,0,fixed,16,12,w-16,35);
        stable=stable+mt_error(out,0,fixed,16,12,w-16,35);
        if k==1 {ft_eq(mt_pixel(out,w-1,0),mt_pixel(input,w-1,0),"edge pixels extend outside frame");}
        image_free(input);image_free(out);k=k+1;
    }
    ft_lt(stable*2,raw,"smoothing suppresses camera jitter despite moving foreground");
    image_stabilizer_reset(s);
    let first=image_stabilize_flow(c,s,fixed,0);mt_same(first,fixed,"reset discards history");image_free(first);
    let next=mt_frame(c,w,h,4,-2);let f=image_flow(c,fixed,next);ft_assert(f,image_error(c));
    let out=image_stabilize_flow(c,s,next,f);ft_assert(out,image_error(c));
    ft_eq(image_flow_dx(f,48,20),4*65536,"stabilizer borrows external flow");
    image_flow_free(f);
    let other=image_stabilizer(c,w,h,8);
    first=image_stabilize(c,other,fixed);image_free(first);
    first=image_stabilize(c,other,next);mt_same(first,out,"reused and internal pan estimates agree");
    image_free(first);image_free(out);image_stabilizer_free(other);image_stabilizer_free(s);
    image_free(fixed);image_free(next);return 0;
}
fn mt_rotation(c) {
    let w=192;let h=128;let base=mt_frame(c,w,h,0,0);let next=image_clone(c,base);
    let p=image_pixels(next);let y=0;
    while y<h {
        let x=0;
        while x<w {
            // Sample a separately generated similarity transform. The
            // observed camera moves clockwise and zooms in by about 3%.
            let u=x+((3*(y-h/2)-2*(x-w/2)+32)>>6);
            let v=y+((-3*(x-w/2)-2*(y-h/2)+32)>>6);
            bytes_store32(p,mt_texture(u,v));p=p+4;x=x+1;
        }
        y=y+1;
    }
    let s=image_stabilizer(c,w,h,16);ft_assert(s,image_error(c));
    let first=image_stabilize(c,s,base);image_free(first);
    let out=image_stabilize(c,s,next);ft_assert(out,image_error(c));
    let raw=mt_error(next,0,base,12,12,w-12,h-12);
    let stable=mt_error(out,0,base,12,12,w-12,h-12);
    ft_lt(stable*4,raw*3,"compensate rotation and zoom, including away from frame center");
    image_free(out);image_stabilizer_free(s);image_free(base);image_free(next);return 0;
}
fn mt_follow(c) {
    let s=image_stabilizer(c,112,64,8);ft_assert(s,image_error(c));
    let off=image_stabilizer(c,112,64,1);ft_assert(off,image_error(c));
    let k=0;
    while k<=12 {
        let frame=mt_frame(c,112,64,4*k,0);
        let out=image_stabilize(c,s,frame);ft_assert(out,image_error(c));
        if k<2 {
            let raw=image_stabilize(c,off,frame);
            mt_same(raw,frame,"period one follows moving input without lag");image_free(raw);
        }
        if k==1 {
            // After a four-pixel pan the smoothed path moves half a pixel.
            let x=0;
            while x<3 {
                let expected=(load8(image_pixels(frame)+4*59+x)+load8(image_pixels(frame)+4*60+x)+1)/2;
                ft_eq(load8(image_pixels(out)+4*56+x),expected,"first pan correction is 3.5 pixels");
                x=x+1;
            }
        }
        if k==12 {
            ft_eq(mt_pixel(out,56,32),mt_pixel(frame,70,32),"sustained pan follows within the correction bound");
        }
        image_free(out);image_free(frame);k=k+1;
    }
    image_stabilizer_free(off);image_stabilizer_free(s);return 0;
}
fn mt_bounds(c) {
    let a=mt_frame(c,32,19,0,0);let b=mt_frame(c,33,19,0,0);
    ft_eq(image_flow(c,a,b),0,"reject unequal frame sizes");
    ft_ok(image_error(c),"invalid flow sets diagnostic");
    ft_eq(image_interpolate(c,0,a,0),0,"missing frames rejected before cloning endpoints");
    ft_eq(image_interpolate(c,a,a,-1),0,"reject negative time");
    ft_eq(image_interpolate(c,a,a,65537),0,"reject time above 1");
    ft_eq(image_stabilizer(c,0,1,8),0,"reject zero width");
    ft_eq(image_stabilizer(c,16385,1,8),0,"reject excessive width");
    ft_eq(image_stabilizer(c,10240,4096,8),0,"respect pixel budget");
    ft_eq(image_stabilizer(c,32,19,0),0,"smoothing below range");
    ft_eq(image_stabilizer(c,32,19,241),0,"smoothing above range");
    let f=image_flow(c,b,b);ft_assert(f,image_error(c));
    ft_eq(image_interpolate_flow(c,a,a,f,1),0,"wrong field dimensions");
    ft_eq(image_interpolate_flow(c,a,a,0,1),0,"missing field");
    ft_eq(image_interpolate_flow(c,a,a,a,1),0,"image is not a motion field");
    ft_eq(image_interpolate_flow(c,b,b,f,-1),0,"reuse validates time");
    let s=image_stabilizer(c,32,19,1);ft_assert(s,image_error(c));
    ft_eq(image_stabilize(c,s,b),0,"wrong input size does not advance history");
    ft_eq(image_stabilize_flow(c,s,a,f),0,"wrong stabilization flow");
    let stride=image_stride(a);store64(a+16,stride+1);
    ft_eq(image_flow(c,a,a),0,"reject invalid source stride");
    ft_eq(image_stabilize(c,s,a),0,"reject invalid history source");
    store64(a+16,stride);
    let out=image_stabilize(c,s,a);mt_same(out,a,"period one is passthrough");
    ft_eq(image_error(c),0,"success clears previous diagnostic");image_free(out);
    ft_eq(image_stabilizer_crop(c,s,201),0,"reject excessive crop");
    ft_eq(image_stabilizer_crop(c,s,-1),0,"reject negative crop");
    ft_eq(image_stabilizer_crop(c,s,125),1,"configure fixed crop");
    out=image_stabilize(c,s,a);ft_assert(out,image_error(c));
    ft_eq(mt_pixel(out,0,9),mt_pixel(a,4,9),"12.5 percent crop at left edge");
    ft_eq(image_width(out),32,"fixed crop preserves dimensions");
    image_free(out);image_stabilizer_free(s);image_flow_free(f);image_free(a);image_free(b);
    image_flow_free(0);image_stabilizer_free(0);
    let n=1;
    while n<=9 {
        let w=n;let h=10-n;
        a=mt_frame(c,w,h,0,0);b=mt_frame(c,w,h,1,-1);
        out=image_interpolate(c,a,b,16000);ft_assert(out,image_error(c));
        ft_eq(mt_pixel(out,w-1,h-1)>>24,255,"tiny frame edges remain opaque");
        image_free(out);image_free(a);image_free(b);n=n+1;
    }
    return 0;
}
fn mt_hd(c) {
    let w=1920;let h=1080;
    let a=mt_frame(c,w,h,0,0);let b=mt_frame(c,w,h,8,-4);
    mt_panel(a,520,360,144,80,0);mt_panel(b,500,372,144,80,0);
    let f=image_flow(c,a,b);ft_assert(f,image_error(c));
    ft_lt(mt_abs(image_flow_dx(f,1024,325)-8*65536),32768,"HD background pan");
    ft_lt(mt_abs(image_flow_dx(f,592,400)+20*65536),32768,"HD subject moving against pan");
    let out=image_interpolate_flow(c,a,b,f,32768);ft_assert(out,image_error(c));
    ft_eq(mt_pixel(out,1024,325),mt_texture(1020,327),"HD midpoint background remains sharp");
    ft_eq(mt_pixel(out,582,406),mt_pixel(a,592,400),"HD midpoint subject remains sharp");
    image_free(out);image_flow_free(f);
    let s=image_stabilizer(c,w,h,8);ft_assert(s,image_error(c));
    out=image_stabilize(c,s,a);image_free(out);
    out=image_stabilize(c,s,b);ft_assert(out,image_error(c));
    ft_eq(mt_pixel(out,1000,0)>>24,255,"HD stabilization preserves opacity");
    image_stabilizer_free(s);image_free(out);image_free(a);image_free(b);return 0;
}
fn main(argc,argv) {
    ft_init(argc,argv);let c=image_context_scalar();ft_assert(c,"image context");
    if ft_case("signed motion and reusable quarter trajectories") {mt_pan(c);ft_end();}
    if ft_case("two moving objects and uncovered background") {mt_objects(c);ft_end();}
    if ft_case("parallax across independent layers") {mt_parallax(c);ft_end();}
    if ft_case("dark shots with unrelated motion") {mt_night_cut(c);ft_end();}
    if ft_case("subpixel optical flow") {mt_fractional(c);ft_end();}
    if ft_case("premultiplied spatial and temporal alpha") {mt_alpha(c);ft_end();}
    if ft_case("isoluminant colour motion") {mt_chroma(c);ft_end();}
    if ft_case("static images and scene cuts") {mt_static_cut(c);ft_end();}
    if ft_case("stabilize jitter with moving foreground") {mt_jitter(c);ft_end();}
    if ft_case("stabilize rotation and zoom") {mt_rotation(c);ft_end();}
    if ft_case("follow a sustained pan with bounded lag") {mt_follow(c);ft_end();}
    if ft_case("validation, crop, ownership and small dimensions") {mt_bounds(c);ft_end();}
    if ft_case("HD camera and opposing foreground") {mt_hd(c);ft_end();}
    image_context_free(c);return ft_summary();
}
