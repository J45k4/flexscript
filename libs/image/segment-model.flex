// One class histogram has 32^3 RGB bins and 32^2 texture bins. Training
// accumulates Q28 counts in 64-bit words. A fitted model only needs one
// biased, signed log likelihood ratio per bin and retains no source pixels.
fn im_seg_bins() {return 32768+1024;}

fn image_segment_model_free(model) {
    if model>0 {syscall(11,model,im_seg_bins(),0,0,0,0);}
    return 0;
}

fn im_seg_label(p) {
    let v=bytes_load32(p);
    if v==0xffffffff {return 1;}
    if v==0xff000000 {return 0;}
    return -1;
}

fn im_seg_color(p,alpha) {
    let v=bytes_load32(p);
    if !alpha {return v|0xff000000;}
    if !(v>>24) {return 0;}
    return v;
}

fn im_seg_rgb(v) {
    return ((v>>3)&31)|((v>>6)&992)|((v>>9)&31744);
}

fn im_seg_diff(a,b) {
    let r=(a&255)-(b&255);
    let g=((a>>8)&255)-((b>>8)&255);
    let blue=((a>>16)&255)-((b>>16)&255);
    let opacity=(a>>24)-(b>>24);
    return r*r+g*g+blue*blue+opacity*opacity;
}

// Joint horizontal/vertical log gradient energy. This distinguishes, for
// example, two fabrics with similar colors and different weave directions.
fn im_seg_texture(p,v,x,y,w,h,stride,alpha) {
    let dx=1;let dy=1;
    if x>0 {dx=dx+im_seg_diff(v,im_seg_color(p-4,alpha));}
    if x+1<w {dx=dx+im_seg_diff(v,im_seg_color(p+4,alpha));}
    if y>0 {dy=dy+im_seg_diff(v,im_seg_color(p-stride,alpha));}
    if y+1<h {dy=dy+im_seg_diff(v,im_seg_color(p+stride,alpha));}
    return 32768+word_high_bit(dx)+word_high_bit(dy)*32;
}

// Separable exponential density estimate. A forward and a backward
// recurrence give each sample weight 2^(-distance) on this axis.
fn im_seg_smooth(hist,n,step) {
    let base=0;
    while base<n {
        let line=0;
        while line<step {
            let p=hist+(base+line)*8;
            let inc=step*8;
            let at=p+inc;
            while at<p+32*inc {
                store64(at,load64(at)+(load64(at-inc)>>1));
                at=at+inc;
            }
            let back=0;
            at=at-inc;
            while at>p {
                let sum=load64(at)+(back>>1);
                store64(at,sum);
                back=sum-(load64(at-inc)>>1);
                at=at-inc;
            }
            store64(p,load64(p)+(back>>1));
            line=line+1;
        }
        base=base+32*step;
    }
    return 0;
}

fn im_seg_density(hist) {
    im_seg_smooth(hist,32768,1);
    im_seg_smooth(hist,32768,32);
    im_seg_smooth(hist,32768,1024);
    im_seg_smooth(hist+32768*8,1024,1);
    im_seg_smooth(hist+32768*8,1024,32);
    return 0;
}

// Piecewise linear log2 in sixteenths of a bit, for positive counts.
fn im_seg_log(v) {
    let k=word_high_bit(v);
    return k*16+((v<<4)>>k)-16;
}

fn im_seg_fit(model,bg,fg,nb,nf) {
    im_seg_density(bg);
    im_seg_density(fg);
    let balance=im_seg_log(nb)-im_seg_log(nf);
    let j=0;
    while j<im_seg_bins() {
        // A shared density floor avoids confident extrapolation far from
        // both sets of examples. Texture contributes at most two bits.
        let floor=256;let limit=112;
        if j>=32768 {floor=65536;limit=32;}
        let score=im_seg_log(load64(fg+j*8)+nf*floor)-im_seg_log(load64(bg+j*8)+nb*floor)+balance;
        if j>=32768 {score=score/2;}
        if score>limit {score=limit;}
        if score< -limit {score= -limit;}
        store8(model+j,128+score);
        j=j+1;
    }
    return 0;
}

// With a box, the interior is a noisy positive sample and the surrounding
// ring is a negative sample. With labels, only explicitly marked pixels
// participate. Class normalization makes short and long strokes comparable.
fn im_seg_learn(c,i,labels,x,y,w,h) {
    let iw=image_width(i);let ih=image_height(i);
    let stride=image_stride(i);let alpha=image_has_alpha(i);
    let left=0;let top=0;let right=iw;let bottom=ih;
    let marks=0;let pitch=0;
    if labels {
        marks=image_pixels(labels);pitch=image_stride(labels);
    }else if w==iw && h==ih {
        // A whole-image prompt has no exterior. Use its rim as a weak
        // background example, without pinning any border pixel in the cut.
        if w>=3 {x=1+w/24;w=w-2*x;}
        if h>=3 {y=1+h/24;h=h-2*y;}
    }else {
        // Prefer nearby context so that unrelated regions elsewhere in
        // the scene cannot swamp the appearance along the box boundary.
        let short=w;if h<short {short=h;}
        let pad=4+short/16;
        if x>pad {left=x-pad;}
        if y>pad {top=y-pad;}
        if x+w+pad<iw {right=x+w+pad;}
        if y+h+pad<ih {bottom=y+h+pad;}
    }
    let bytes=im_seg_bins()*16;
    let bg=alloc(bytes);
    if bg<=0 {return im_fail(c,"Cannot allocate segmentation histograms");}
    let fg=bg+bytes/2;
    let nb=0;let nf=0;
    let row=top;
    while row<bottom {
        let p=image_pixels(i)+row*stride+left*4;
        let col=left;
        while col<right {
            let label=0;
            if marks {label=im_seg_label(marks+row*pitch+col*4);}
            else if col>=x && col<x+w && row>=y && row<y+h {label=1;}
            if label>=0 {
                let hist=bg;
                if label {hist=fg;nf=nf+1;}else {nb=nb+1;}
                let v=im_seg_color(p,alpha);
                if v {
                    let a=hist+im_seg_rgb(v)*8;
                    let b=hist+im_seg_texture(p,v,col,row,iw,ih,stride,alpha)*8;
                    store64(a,load64(a)+(1<<28));
                    store64(b,load64(b)+(1<<28));
                }
            }
            p=p+4;col=col+1;
        }
        row=row+1;
    }
    let model=0;
    if nb && nf {
        model=alloc(im_seg_bins());
        if model<=0 {model=im_fail(c,"Cannot allocate segmentation model");}
        else {im_seg_fit(model,bg,fg,nb,nf);}
    }else {im_fail(c,"Segmentation requires both foreground and background examples");}
    syscall(11,bg,bytes,0,0,0,0);
    return model;
}
