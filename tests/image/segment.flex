import "../../libs/test.flex";
import "../../libs/image/segment.flex";
import "../../scripts/lib/host.flex";
import "segment-cut.flex";

global seg_test_scores=0;
fn seg_test_score(value,minimum,name) {
    if seg_test_scores {h_print(2,h_cat3(name,"  ",h_cat(h_int(value),"\n")));}
    return ft_ge(value,minimum,name);
}

// Two different silhouettes, camera positions and frame sizes. The hollow
// center of the first shape deliberately falls in the middle of its prompt.
fn seg_test_shape(frame,x,y) {
    if !frame {
        let u=x-85;let v=y-66;
        if u>36 && u<=56 && v>= -4 && v<=4 {return 1;}
        return 25*u*u+36*v*v<=44100 && u*u+v*v>196;
    }
    let u=x-148;let v=y-74;
    let a=u+v;let b=u-v;
    if a*a+5*b*b<=4900 || 7*a*a+b*b<=3600 {
        return (u-12)*(u-12)+(v-14)*(v-14)>64;
    }
    return (x-41)*(x-41)+(y-103)*(y-103)<=289;
}

fn seg_test_rgb(r,g,b) {return 0xff000000|r|(g<<8)|(b<<16);}

// Mode 0 has several foreground and background materials, diagonal stripes,
// cast shadows, sensor noise and a same-color distractor outside the box.
// Mode 1 changes only the orientation of a two-color weave. Mode 2 has
// strongly overlapping color distributions with independent channel noise.
fn seg_test_scene(c,frame,mode) {
    let w=180;let h=136;
    if frame {w=237;h=151;}
    let i=image_create(c,w,h,0);
    ft_assert(i,"scene allocation");
    let p=image_pixels(i);
    let seed=5943+frame*7143;
    let y=0;
    while y<h {
        let x=0;
        while x<w {
            let fg=seg_test_shape(frame,x,y);
            seed=seg_test_next(seed);
            let r=0;let g=0;let b=0;
            if !mode {
                let light=x*27/w-y*23/h+frame*6;
                if (y+x/3+frame*9)%43<8 {light=light-21;}
                r=light+((seed>>8)&31)-16;
                g=light+((seed>>16)&31)-16;
                b=light+((seed>>24)&31)-16;
                if fg || (!frame && x>=8 && x<26 && y>=70 && y<89) {
                    if (x+y+frame*5)%24<6 {r=r+55;g=g+159;b=b+158;}
                    else if y<h/2 {r=r+196;g=g+66;b=b+64;}
                    else {r=r+203;g=g+155;b=b+49;}
                }else {
                    let tile=((x+y/4)/21+3*(y/13)+frame)%4;
                    if !tile {r=r+65;g=g+113;b=b+70;}
                    else if tile==1 {r=r+81;g=g+99;b=b+163;}
                    else if tile==2 {r=r+169;g=g+134;b=b+103;}
                    else {r=r+96;g=g+82;b=b+74;}
                }
            }else if mode==1 {
                let stripe=(x/2)&1;
                if fg {stripe=(y/2)&1;}
                let level=64+stripe*120+frame*3;
                r=level+((seed>>8)&7);
                g=level+((seed>>16)&7);
                b=level+((seed>>24)&7);
            }else {
                let level=115+17*fg;
                r=level+((seed>>8)&63)-32;
                g=level+((seed>>16)&63)-32;
                b=level+((seed>>24)&63)-32;
            }
            bytes_store32(p,seg_test_rgb(r,g,b));
            p=p+4;x=x+1;
        }
        y=y+1;
    }
    return i;
}

fn seg_test_marks(c) {
    let marks=image_create(c,180,136,1);
    ft_assert(marks,"stroke allocation");
    let p=image_pixels(marks);
    let x=0;
    while x<180 {
        bytes_store32(p+(16*180+x)*4,0xff000000);
        bytes_store32(p+(118*180+x)*4,0xff000000);
        x=x+1;
    }
    let y=43;
    while y<90 {
        bytes_store32(p+(y*180+64)*4,0xffffffff);
        bytes_store32(p+(y*180+107)*4,0xffffffff);
        y=y+1;
    }
    return marks;
}

// Evaluate over the whole image, including holes, disconnected objects and
// pixels outside the rectangle. Return intersection/union in thousandths.
fn seg_test_iou(mask,frame) {
    ft_assert(mask,"segmentation result");
    let w=180;let h=136;
    if frame {w=237;h=151;}
    ft_require_eq(image_width(mask),w,"mask width");
    ft_require_eq(image_height(mask),h,"mask height");
    ft_eq(image_has_alpha(mask),0,"opaque mask");
    let common=0;let total=0;let bad=0;
    let p=image_pixels(mask);
    let y=0;
    while y<h {
        let x=0;
        while x<w {
            let want=seg_test_shape(frame,x,y);
            let v=bytes_load32(p);
            if v!=0xff000000 && v!=0xffffffff {bad=bad+1;}
            let got=v==0xffffffff;
            common=common+(want && got);
            total=total+(want || got);
            p=p+4;x=x+1;
        }
        y=y+1;
    }
    ft_eq(bad,0,"binary opaque grayscale RGBA8");
    return common*1000/total;
}

fn seg_test_transfer(c,mode) {
    let train=seg_test_scene(c,0,mode);
    let labels=seg_test_marks(c);
    let model=image_segment_train(c,train,labels);
    ft_assert(model,"learn appearance");
    // Keep the images fixed and reverse just the user's example classes.
    let k=0;
    while k<180*136 {
        let p=image_pixels(labels)+k*4;
        if load8(p+3) {bytes_store32(p,bytes_load32(p)^0xffffff);}
        k=k+1;
    }
    let inverse=image_segment_train(c,train,labels);
    ft_assert(inverse,"learn reversed classes");
    image_free(train);image_free(labels);
    let held=seg_test_scene(c,1,mode);
    let mask=image_segment_apply(c,held,model);
    let other=image_segment_apply(c,held,inverse);
    let again=image_segment_apply(c,held,model);
    ft_assert(mask && again && other,"apply the two independent models");
    image_segment_model_free(model);image_segment_model_free(inverse);image_free(held);
    ft_bytes_eq(image_pixels(mask),image_pixels(again),237*151*4,"repeatable inference");
    let flipped=0;k=0;
    while k<237*151 {
        if load8(image_pixels(mask)+4*k)!=load8(image_pixels(other)+4*k) {flipped=flipped+1;}
        k=k+1;
    }
    ft_ge(flipped,237*151*99/100,"reversing the labels reverses the classification");
    let result=seg_test_iou(mask,1);
    image_free(mask);image_free(again);image_free(other);
    return result;
}

fn seg_test_box(c) {
    let i=seg_test_scene(c,0,0);
    let copy=image_clone(c,i);
    let box=image_segment(c,i,36,23,112,88);
    seg_test_score(seg_test_iou(box,0),970,"hollow multicolor subject, box IoU x 1000");
    let labels=seg_test_marks(c);
    let marks=image_segment_scribbles(c,i,labels);
    seg_test_score(seg_test_iou(marks,0),900,"sparse stroke IoU x 1000");
    let learned=image_segment_train(c,i,box);
    ft_assert(learned,"use the predicted mask as dense labels");
    ft_bytes_eq(image_pixels(i),image_pixels(copy),180*136*4,"input is unchanged");
    image_free(copy);image_free(i);image_free(box);
    image_free(labels);image_free(marks);
    let held=seg_test_scene(c,1,0);
    let predicted=image_segment_apply(c,held,learned);
    seg_test_score(seg_test_iou(predicted,1),970,"transfer from a box prediction IoU x 1000");
    image_free(predicted);image_free(held);image_segment_model_free(learned);
    seg_test_score(seg_test_transfer(c,0),970,"held-out shape and colors IoU x 1000");
    return 0;
}

fn seg_test_texture(c) {
    let i=seg_test_scene(c,0,1);
    let box=image_segment(c,i,36,23,112,88);
    seg_test_score(seg_test_iou(box,0),900,"same palette, different texture IoU x 1000");
    image_free(i);image_free(box);
    seg_test_score(seg_test_transfer(c,1),900,"held-out texture IoU x 1000");
    return 0;
}

fn seg_test_noise(c) {
    let train=seg_test_scene(c,0,2);
    let box=image_segment(c,train,36,23,112,88);
    let full=image_segment(c,train,0,0,180,136);
    seg_test_score(seg_test_iou(box,0),900,"low contrast, high noise box IoU x 1000");
    seg_test_score(seg_test_iou(full,0),850,"low contrast, whole-image prompt IoU x 1000");
    image_free(box);image_free(full);
    let truth=image_create(c,180,136,0);
    ft_assert(truth,"dense labels");
    let k=0;
    while k<180*136 {
        let fg=seg_test_shape(0,k%180,k/180);
        bytes_store32(image_pixels(truth)+k*4,0xff000000+fg*0xffffff);
        k=k+1;
    }
    let model=image_segment_train(c,train,truth);
    ft_assert(model,"dense mask training");
    image_free(train);image_free(truth);
    let held=seg_test_scene(c,1,2);
    let mask=image_segment_apply(c,held,model);
    seg_test_score(seg_test_iou(mask,1),940,"held-out low contrast, high noise IoU x 1000");
    image_free(held);image_free(mask);image_segment_model_free(model);
    return 0;
}

fn seg_test_inputs(c) {
    let i=image_create(c,9,7,0);
    let marks=image_create(c,9,7,1);
    let wrong=image_create(c,7,9,1);
    ft_assert(i && marks && wrong,"input allocation");
    let k=0;
    while k<9*7 {bytes_store32(image_pixels(i)+4*k,0xff000000);k=k+1;}
    ft_eq(image_segment(c,0,0,0,1,1),0,"missing source");
    ft_eq(image_segment(c,i,-1,0,2,2),0,"negative origin");
    ft_eq(image_segment(c,i,0,0,0,1),0,"empty prompt");
    ft_eq(image_segment(c,i,8,6,2,1),0,"crosses right side");
    ft_eq(image_segment(c,i,7,6,1,2),0,"crosses bottom");
    ft_eq(image_segment(c,i,2,0,9223372036854775807,1),0,"overflowing width");
    ft_eq(image_segment(c,i,0,9223372036854775807,1,4),0,"overflowing origin");
    ft_ok(image_error(c),"invalid prompt diagnostic");
    ft_eq(image_segment_train(c,i,wrong),0,"transposed labels");
    ft_eq(image_segment_train(c,i,0),0,"missing labels");
    ft_eq(image_segment_apply(c,i,0),0,"missing model");
    ft_eq(image_segment_train(c,i,marks),0,"empty labels");
    let p=image_pixels(marks);
    bytes_store32(p+4,0xffffffff);
    bytes_store32(p+8,0xff808080);
    ft_eq(image_segment_scribbles(c,i,marks),0,"gray is unmarked");
    ft_str_has(image_error(c),"background","missing class diagnostic");
    bytes_store32(p+12,0xff000000);
    store64(wrong+16,4);
    ft_eq(image_segment(c,wrong,0,0,1,1),0,"malformed stride");
    let hard=image_segment_scribbles(c,i,marks);
    ft_assert(hard,"conflicting labels on identical colors");
    ft_eq(image_error(c),0,"success clears previous error");
    ft_eq(bytes_load32(image_pixels(hard)+4),0xffffffff,"hard foreground");
    ft_eq(bytes_load32(image_pixels(hard)+12),0xff000000,"hard background");
    ft_eq(bytes_load32(p+8),0xff808080,"stroke input unchanged");
    ft_eq(image_segment_model_free(0),0,"null release");
    image_free(hard);image_free(wrong);image_free(marks);image_free(i);
    return 0;
}

fn seg_test_alpha(c) {
    let i=image_create(c,1,11,1);
    ft_assert(i,"single column");
    let p=image_pixels(i);
    let j=0;
    while j<11 {
        let pixel=0x0000ffff;
        if j>=2 && j<8 {pixel=0xff00ffff;}
        bytes_store32(p+j*4,pixel);
        j=j+1;
    }
    let a=image_segment(c,i,0,0,1,11);
    ft_assert(a,"whole-image prompt");
    bytes_store32(p,0x00ff0000);
    bytes_store32(p+4,0x00ff0000);
    let b=image_segment(c,i,0,0,1,11);
    ft_assert(b,"alternate hidden RGB");
    ft_bytes_eq(image_pixels(a),image_pixels(b),44,"hidden RGB is ignored");
    j=0;
    while j<11 {
        let want=0xff000000;
        if j>=2 && j<8 {want=0xffffffff;}
        ft_eq(bytes_load32(image_pixels(a)+4*j),want,"alpha edge");
        j=j+1;
    }
    image_free(a);image_free(b);image_free(i);
    i=image_create(c,5,1,0);ft_assert(i,"single row");p=image_pixels(i);
    j=0;
    while j<4 {bytes_store32(p+j*4,0xff000000);j=j+1;}
    bytes_store32(p+16,0xff00ffff);
    let one=image_segment(c,i,4,0,1,1);
    ft_assert(one,"single-pixel box at the edge");
    image_free(i);
    ft_eq(bytes_load32(image_pixels(one)+16),0xffffffff,"selected pixel");
    ft_eq(bytes_load32(image_pixels(one)+12),0xff000000,"exterior is opaque black");
    image_free(one);
    return 0;
}

fn seg_test_tiles(c,maximum) {
    // Both core boundaries pass through a high-contrast hollow object.
    let w=1589;let h=1531;
    if maximum {w=8000;h=5000;}
    let i=image_create(c,w,h,0);
    ft_assert(i,"large frame");
    let k=0;
    while k<w*h {
        let x=k%w-1408;let y=k/w-1408;
        let d=x*x+y*y;
        let v=0xffa02312;
        if d>=21*21 && d<=102*102 {v=0xff32a8fc;}
        bytes_store32(image_pixels(i)+4*k,v);
        k=k+1;
    }
    let mask=0;
    if maximum {
        mask=image_segment(c,i,0,0,w,h);
    }else {
        let labels=image_create(c,w,h,1);
        ft_assert(labels,"large label image");
        bytes_store32(image_pixels(labels),0xff000000);
        bytes_store32(image_pixels(labels)+4*(1408*w+1450),0xffffffff);
        mask=image_segment_scribbles(c,i,labels);
        image_free(labels);
    }
    ft_assert(mask,"overlapping cuts");
    let mismatches=0;
    k=0;
    while k<w*h {
        let want=0xff000000;
        if load8(image_pixels(i)+4*k)==252 {want=0xffffffff;}
        if bytes_load32(image_pixels(mask)+4*k)!=want {mismatches=mismatches+1;}
        k=k+1;
    }
    ft_eq(mismatches,0,"no missing rows or tile seams on the ring");
    image_free(i);image_free(mask);
    return 0;
}

fn main(argc,argv) {
    ft_init(argc,argv);
    let arg=1;let maximum=0;
    while arg<argc {
        if h_equal(load64(argv+arg*8),"--scores") {seg_test_scores=1;}
        if h_equal(load64(argv+arg*8),"--max-size") {maximum=1;}
        arg=arg+1;
    }
    let c=image_context_scalar();
    ft_assert(c,"image context");
    if ft_case("exhaustive cuts") {seg_test_cut();ft_end();}
    if ft_case("box, scribbles and transfer") {seg_test_box(c);ft_end();}
    if ft_case("texture discrimination") {seg_test_texture(c);ft_end();}
    if ft_case("noisy dense labels") {seg_test_noise(c);ft_end();}
    if ft_case("diagnostics and hard strokes") {seg_test_inputs(c);ft_end();}
    if ft_case("alpha, whole-image and tiny prompts") {seg_test_alpha(c);ft_end();}
    if ft_case("bounded workspace and tiling") {seg_test_tiles(c,0);ft_end();}
    if maximum && ft_case("40 megapixels") {seg_test_tiles(c,1);ft_end();}
    image_context_free(c);h_reset(0);
    return ft_summary();
}
