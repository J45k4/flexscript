// Shared command syntax. Both native tools apply operations left to right.
import "../../libs/image/io.flex";
import "host.flex";

fn fi_filter_help(fd) {
    h_print(fd,"  .png, .jpg/.jpeg (default 90), .webp (default 0 lossless, 1..100 lossy)\n");
    h_print(fd,"  --resize W H   --fit SIDE   --orient 1..8   --grayscale   --equalize\n");
    h_print(fd,"  --threshold LEVEL   --adaptive R OFFSET   --otsu   --sobel   --canny LOW HIGH\n");
    h_print(fd,"  --sharpen AMOUNT   (0..256)   --mask MASK\n");
    h_print(fd,"  --convolve SIDE DIVISOR BIAS WEIGHTS...    --unsharp R AMOUNT THRESHOLD\n");
    h_print(fd,"  --gaussian R   --box R   --median R   --bilateral R SPACE COLOR\n");
    h_print(fd,"  --erode R   --dilate R   --open R   --close R   --denoise 0..100   --super\n");
    return 0;
}
fn fi_arg(args) {
    let pos=load64(args);
    h_assert(pos<load64(args+8),"missing image argument");
    store64(args,pos+8);return load64(pos);
}
fn fi_more(args) {return load64(args)<load64(args+8);}
fn fi_int(args) {
    let s=fi_arg(args);
    if load8(s)==45 {return -h_number(s+1);}
    return h_number(s);
}
fn fi_require(c,obj) {
    if !obj {h_die(image_error(c));}
    return obj;
}
fn fi_load(c,args) {return fi_require(c,image_load(c,fi_arg(args)));}
fn fi_default_quality(path) {
    if im_suffix(path,h_len(path),"webp",4) {return 0;}
    return 90;
}
fn fi_quality(args) {
    let q=fi_int(args);h_assert(q>=0 && q<=100,"quality must be 0 to 100");return q;
}
// Header holds side, divisor and bias, followed by signed row-major taps.
fn fi_kernel(args) {
    let side=fi_int(args);
    h_assert(side>0 && side<=15 && (side&1),"convolution requires an odd side from 1 to 15");
    let k=h_take(24+8*side*side);
    store64(k,side);store64(k+8,fi_int(args));store64(k+16,fi_int(args));
    let j=0;
    while j<side*side {store64(k+24+8*j,fi_int(args));j=j+1;}
    return k;
}
