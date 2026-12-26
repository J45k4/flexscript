import "core.flex";
import "segment-model.flex";
import "segment-cut.flex";

// Output is a new, full-size, opaque RGBA8 mask. Only copy the inner part
// of overlapping cuts, keeping tile boundaries away from the written pixels.
fn im_seg_emit(out,nodes,tx,ty,tw,th,x,y,right,bottom) {
    let row=y;
    while row<bottom {
        let dst=image_pixels(out)+row*image_stride(out)+x*4;
        let p=nodes+((row-ty)*tw+x-tx)*16;
        let col=x;
        while col<right {
            let fg=bytes_load32(p+8)<tw*th;
            bytes_store32(dst,0xff000000+fg*0xffffff);
            p=p+16;dst=dst+4;col=col+1;
        }
        row=row+1;
    }
    return 0;
}

fn im_seg_solve(c,i,model,labels,x,y,w,h,bias) {
    let out=image_create(c,image_width(i),image_height(i),0);
    if !out {return 0;}
    if w!=image_width(i) || h!=image_height(i) {
        let p=image_pixels(out)+3;
        let end=image_pixels(out)+image_stride(out)*image_height(out);
        while p<end {store8(p,255);p=p+4;}
    }
    // At most 1536^2 * 20 bytes (45 MiB), even for a 40 MP frame.
    let cols=w;let rows=h;let cap=w*h;
    if cap>1536*1536 {
        cols=1408;rows=1408;
        let maxw=1536;let maxh=1536;
        if w<maxw {maxw=w;}
        if h<maxh {maxh=h;}
        cap=maxw*maxh;
    }
    let nodes=alloc(cap*20);
    if nodes<=0 {
        image_free(out);
        return im_fail(c,"Cannot allocate segmentation graph");
    }
    let top=y;
    while top<y+h {
        let bottom=top+rows;if bottom>y+h {bottom=y+h;}
        let ty=top-64;if ty<y {ty=y;}
        let th=bottom+64-ty;if ty+th>y+h {th=y+h-ty;}
        let left=x;
        while left<x+w {
            let right=left+cols;if right>x+w {right=x+w;}
            let tx=left-64;if tx<x {tx=x;}
            let tw=right+64-tx;if tx+tw>x+w {tw=x+w-tx;}
            im_seg_graph(nodes,i,model,labels,tx,ty,tw,th,bias);
            im_seg_cut(nodes,tw,th);
            im_seg_emit(out,nodes,tx,ty,tw,th,left,top,right,bottom);
            left=right;
        }
        top=bottom;
    }
    syscall(11,nodes,cap*20,0,0,0,0);
    return out;
}

// Train a reusable appearance model from opaque white foreground and
// opaque black background. Other pixels in the label image are unknown.
fn image_segment_train(c,i,labels) {
    if c<=0 {return 0;}
    im_ok(c);
    if !im_image_valid(i) || !im_image_valid(labels) ||
       image_width(i)!=image_width(labels) || image_height(i)!=image_height(labels) {
        return im_fail(c,"Segmentation requires labels matching the image size");
    }
    return im_seg_learn(c,i,labels,0,0,image_width(i),image_height(i));
}

// Apply a fitted model to another frame. No training positions are used.
fn image_segment_apply(c,i,model) {
    if c<=0 {return 0;}
    im_ok(c);
    if !im_image_valid(i) || model<=0 {return im_fail(c,"Segmentation requires an image and a fitted model");}
    return im_seg_solve(c,i,model,0,0,0,image_width(i),image_height(i),0);
}

// Learn from strokes and enforce them as hard constraints in this frame.
fn image_segment_scribbles(c,i,labels) {
    let model=image_segment_train(c,i,labels);
    if !model {return 0;}
    let out=im_seg_solve(c,i,model,labels,0,0,image_width(i),image_height(i),0);
    image_segment_model_free(model);
    return out;
}

// The box is a half-open search region. A half-bit background prior
// discounts colors common to both the ring and the noisy positive set.
fn image_segment(c,i,x,y,w,h) {
    if c<=0 {return 0;}
    im_ok(c);
    if !im_image_valid(i) || x<0 || y<0 || w<1 || h<1 || x>image_width(i)-w || y>image_height(i)-h {
        return im_fail(c,"Invalid segmentation rectangle");
    }
    let model=im_seg_learn(c,i,0,x,y,w,h);
    if !model {return 0;}
    let out=im_seg_solve(c,i,model,0,x,y,w,h,8);
    image_segment_model_free(model);
    return out;
}
