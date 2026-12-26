// Optional real-photo regression. Run from the repository root with the
// shared image restoration fixtures. Only the box or strokes enter fitting.
import "../../libs/image.flex";
import "../../scripts/lib/host.flex";

// Hand-drawn outline of the visible eye, including its dark rim. Interpolate
// the left and exclusive right edges between the annotated scan lines.
fn seg_photo_span(rows,y0,left0,right0,y1,left1,right1) {
    let y=y0;
    while y<y1 {
        store8(rows+y*2,(left0*(y1-y)+left1*(y-y0))/(y1-y0));
        store8(rows+y*2+1,(right0*(y1-y)+right1*(y-y0))/(y1-y0));
        y=y+1;
    }
    return 0;
}

fn seg_photo_iou(mask) {
    let rows=alloc(256);h_assert(rows>0,"eye outline allocation");
    seg_photo_span(rows,26,49,68,28,43,74);
    seg_photo_span(rows,28,43,74,32,32,84);
    seg_photo_span(rows,32,32,84,40,31,94);
    seg_photo_span(rows,40,31,94,48,30,102);
    seg_photo_span(rows,48,30,102,52,30,104);
    seg_photo_span(rows,52,30,104,60,32,106);
    seg_photo_span(rows,60,32,106,72,39,109);
    seg_photo_span(rows,72,39,109,80,48,110);
    seg_photo_span(rows,80,48,110,84,54,110);
    seg_photo_span(rows,84,54,110,88,63,103);
    seg_photo_span(rows,88,63,103,91,74,84);
    let common=0;let total=0;let k=0;
    while k<128*128 {
        let row=rows+(k/128)*2;
        let eye=k%128>=load8(row) && k%128<load8(row+1);
        let got=load8(image_pixels(mask)+4*k)==255;
        common=common+(eye && got);
        total=total+(eye || got);
        k=k+1;
    }
    syscall(11,rows,256,0,0,0,0);
    return common*1000/total;
}

fn main(argc,argv) {
    h_environment(argc,argv);
    let c=image_context_scalar();h_assert(c,"image context");
    let photo=image_load(c,"tests/image/restore-data/chelsea.png");
    h_assert(photo,image_error(c));
    h_assert(image_width(photo)==128 && image_height(photo)==128,"eye crop size");
    let box=image_segment(c,photo,22,19,89,79);
    h_assert(box,image_error(c));
    let labels=image_create(c,128,128,1);h_assert(labels,image_error(c));
    let p=image_pixels(labels);
    let k=10;
    while k<118 {
        bytes_store32(p+4*(k*128+17),0xff000000);
        bytes_store32(p+4*(15*128+k),0xff000000);
        bytes_store32(p+4*(108*128+k),0xff000000);
        if k>=40 && k<=94 {bytes_store32(p+4*(55*128+k),0xffffffff);}
        k=k+1;
    }
    let strokes=image_segment_scribbles(c,photo,labels);
    h_assert(strokes,image_error(c));
    let cutout=image_apply_mask(c,photo,box);
    h_assert(cutout && image_has_alpha(cutout),"cutout alpha");
    k=0;
    while k<128*128 {
        let expected=0;
        if load8(image_pixels(box)+k*4) {expected=bytes_load32(image_pixels(photo)+k*4);}
        h_assert(bytes_load32(image_pixels(cutout)+k*4)==expected,"mask application");
        k=k+1;
    }
    let a=seg_photo_iou(box);let b=seg_photo_iou(strokes);
    h_print(1,h_cat3("Eye IoU (thousandths), box ",h_int(a),h_cat3(", strokes ",h_int(b),"\n")));
    image_free(cutout);image_free(strokes);image_free(labels);image_free(box);
    image_free(photo);image_context_free(c);
    h_assert(a>=880 && b>=880,"eye segmentation overlap");
    h_reset(0);
    return 0;
}
