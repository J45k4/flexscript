import "../../lib/f64-math.flex";

// Binomial row 2*r sums to 2^(2*r). Both passes write RGBA8 and round
// independently. Traverse the output in row order even in the vertical pass.
fn im_filter_gaussian_pass(src,dst,w,h,r,axis,weights,vertical) {
    let shift=2*r;let half=1<<(shift-1);
    let y=0;
    while y<h {
        let offsets=0;
        if vertical {offsets=im_filter_offsets(axis,h,y,r);}
        let x=0;
        while x<w {
            if !vertical {offsets=im_filter_offsets(axis,w,x,r);}
            let red=half;let green=half;let blue=half;let j=0;
            while j<=2*r {
                let p=src+load64(offsets+j*8);let weight=load64(weights+j*8);
                red=red+weight*load8(p);
                green=green+weight*load8(p+1);
                blue=blue+weight*load8(p+2);
                j=j+1;
            }
            store8(dst,red>>shift);store8(dst+1,green>>shift);store8(dst+2,blue>>shift);
            store8(dst+3,load8(src+3));
            src=src+4;dst=dst+4;x=x+1;
        }
        y=y+1;
    }
    return 0;
}
fn image_gaussian(c,i,radius) {
    if !im_filter_begin(c,i) {return 0;}
    if radius<0 || radius>11 {return im_fail(c,"Gaussian radius must be 0 to 11");}
    if !radius {return image_clone(c,i);}
    let w=image_width(i);let h=image_height(i);let side=2*radius+1;
    let axis=side*side*8;let extra=side*8+w*h*4;
    let plan=im_filter_plan(c,i,radius,extra);if !plan {return 0;}
    let out=im_filter_output(c,i);
    if out {
        let weights=plan+2*axis;let temp=weights+side*8;
        let value=1;let j=0;
        while j<side {
            store64(weights+8*j,value);
            value=value*(2*radius-j)/(j+1);j=j+1;
        }
        im_filter_gaussian_pass(image_pixels(i),temp,w,h,radius,plan,weights,0);
        im_filter_gaussian_pass(temp,image_pixels(out),w,h,radius,plan+axis,weights,1);
    }
    im_filter_release(plan,2*axis+extra);
    return out;
}

// Reuse the owned blur for the result. The luma gate switches all three
// channels together to suppress sharpening in low-contrast, noisy areas.
fn image_unsharp_mask(c,i,radius,amount,threshold) {
    if !im_filter_begin(c,i) {return 0;}
    if radius<0 || radius>11 || amount<0 || amount>1024 || threshold<0 || threshold>255 {
        return im_fail(c,"Invalid unsharp mask radius, amount or threshold");
    }
    if !amount || !radius {return image_clone(c,i);}
    let out=image_gaussian(c,i,radius);if !out {return 0;}
    let src=image_pixels(i);let dst=image_pixels(out);let end=src+load64(i+32);
    while src<end {
        let delta=im_luma(src)-im_luma(dst);
        if delta<0 {delta=-delta;}
        if delta>=threshold {
            let channel=0;
            while channel<3 {
                let v=load8(src+channel);
                let detail=im_filter_round((v-load8(dst+channel))*amount,256);
                store8(dst+channel,im_filter_clamp(v+detail,256));
                channel=channel+1;
            }
        }else {bytes_store32(dst,bytes_load32(src));}
        src=src+4;dst=dst+4;
    }
    return out;
}

// Box means and adaptive thresholds share a single scan of the image.
// Each vertical sum (at most 127*255) fits in a 16-bit lane. Accumulate
// horizontally in 32-bit lanes so only the final 2D result is rounded.
fn im_filter_box_sample(p,adaptive) {
    if adaptive {return im_luma(p);}
    return im_filter_rgb16(p);
}
fn im_filter_box_copies(pos,length,r) {
    let count=1;
    if !pos {count=count+r;}
    if pos==length-1 {count=count+r-pos;}
    return count;
}
fn im_filter_box(c,i,r,adaptive,offset) {
    let w=image_width(i);let h=image_height(i);
    let length=w;let lines=h;let step=4;let pitch=w*4;
    // Bound workspace at 256 KiB, even for a 40-megapixel panorama.
    if w>32768 {length=h;lines=w;step=w*4;pitch=4;}
    let columns=im_filter_alloc(c,length*8);if !columns {return 0;}
    let out=im_filter_output(c,i);
    if !out {im_filter_release(columns,length*8);return 0;}
    let src=image_pixels(i);let dst=image_pixels(out);
    let area=(2*r+1)*(2*r+1);let mask=0x0000ffff0000ffff;
    let j=0;
    while j<=r && j<lines {
        let row=src+j*pitch;let copies=im_filter_box_copies(j,lines,r);
        let x=0;
        while x<length {
            let column=columns+8*x;
            store64(column,load64(column)+copies*im_filter_box_sample(row+x*step,adaptive));
            x=x+1;
        }
        j=j+1;
    }
    let y=0;
    while y<lines {
        if y {
            let top=src+pitch*im_filter_clamp(y-r-1,lines);
            let bottom=src+pitch*im_filter_clamp(y+r,lines);
            let x=0;
            while x<length {
                let column=columns+8*x;
                let drop=im_filter_box_sample(top+x*step,adaptive);
                let add=im_filter_box_sample(bottom+x*step,adaptive);
                store64(column,load64(column)-drop+add);
                x=x+1;
            }
        }
        let rb=0;let green=0;j=0;
        while j<=r && j<length {
            let v=load64(columns+8*j);let copies=im_filter_box_copies(j,length,r);
            rb=rb+copies*(v&mask);green=green+copies*((v>>16)&65535);
            j=j+1;
        }
        let x=0;
        while x<length {
            let at=y*pitch+x*step;
            if adaptive {
                let pass=(im_luma(src+at)+offset)*area>=rb;
                bytes_store32(dst+at,pass*0xffffff|(load8(src+at+3)<<24));
            }else {
                store8(dst+at,((rb&0xffffffff)+area/2)/area);
                store8(dst+at+1,(green+area/2)/area);
                store8(dst+at+2,((rb>>32)+area/2)/area);
                store8(dst+at+3,load8(src+at+3));
            }
            let drop=load64(columns+8*im_filter_clamp(x-r,length));
            let add=load64(columns+8*im_filter_clamp(x+r+1,length));
            rb=rb-(drop&mask)+(add&mask);
            green=green-((drop>>16)&65535)+((add>>16)&65535);
            x=x+1;
        }
        y=y+1;
    }
    im_filter_release(columns,length*8);
    return out;
}
fn image_box_blur(c,i,radius) {
    if !im_filter_begin(c,i) {return 0;}
    if radius<0 || radius>63 {return im_fail(c,"Box radius must be 0 to 63");}
    if !radius {return image_clone(c,i);}
    return im_filter_box(c,i,radius,0,0);
}
fn image_adaptive_threshold(c,i,radius,offset) {
    if !im_filter_begin(c,i) {return 0;}
    if radius<1 || radius>63 || offset< -255 || offset>255 {
        return im_fail(c,"Adaptive threshold radius must be 1 to 63, offset -255 to 255");
    }
    return im_filter_box(c,i,radius,1,offset);
}

// Use Flexscript binary64 only to build the tables. Beyond 15 in the
// exponent the Q20 weight always rounds to zero.
fn im_filter_weight(distance2,sigma) {
    if distance2>30*sigma*sigma {return 0;}
    let exponent=f64_div(f64_from_i64(-distance2),f64_from_i64(2*sigma*sigma));
    return f64_to_i64_round(f64_mul(f64_exp(exponent),f64_from_i64(1048576)));
}
fn im_filter_bilateral_tables(space,range,r,sigma_space,sigma_color) {
    let d=0;
    while d<=255 {
        let weight=im_filter_weight(d*d,sigma_color);
        store64(range+8*d,weight);store64(range-8*d,weight);
        d=d+1;
    }
    let y=-r;
    while y<=r {
        let x=-r;
        while x<=r {
            store64(space,im_filter_weight(x*x+y*y,sigma_space));
            space=space+8;x=x+1;
        }
        y=y+1;
    }
    return 0;
}
fn image_bilateral(c,i,radius,sigma_space,sigma_color) {
    if !im_filter_begin(c,i) {return 0;}
    if radius<0 || radius>7 || sigma_space<1 || sigma_space>255 ||
       sigma_color<1 || sigma_color>255 {
        return im_fail(c,"Bilateral radius must be 0 to 7, sigmas 1 to 255");
    }
    if !radius {return image_clone(c,i);}
    let w=image_width(i);let h=image_height(i);let side=2*radius+1;
    let axis=side*side*8;let extra=axis+511*8;
    let plan=im_filter_plan(c,i,radius,extra);if !plan {return 0;}
    let out=im_filter_output(c,i);
    if !out {im_filter_release(plan,2*axis+extra);return 0;}
    let space=plan+2*axis;let range=space+axis+255*8;
    im_filter_bilateral_tables(space,range,radius,sigma_space,sigma_color);
    let src=image_pixels(i);let dst=image_pixels(out);
    let y=0;
    while y<h {
        let ys=im_filter_offsets(plan+axis,h,y,radius);let x=0;
        while x<w {
            let xs=im_filter_offsets(plan,w,x,radius);
            let rt=range-8*load8(src);let gt=range-8*load8(src+1);let bt=range-8*load8(src+2);
            let red=0;let green=0;let blue=0;let total=0;
            let spatial=space;let dy=0;
            while dy<side {
                let row=src+load64(ys+8*dy);let dx=0;
                while dx<side {
                    let p=row+load64(xs+8*dx);
                    let a=load8(p);let b=load8(p+1);let d=load8(p+2);
                    // RGB range factors multiply exactly in Q60. Round once
                    // to Q26 before adding the spatial factor. Q46 leaves
                    // headroom even for 225 taps of white, and centre > 0.
                    let color=load64(rt+8*a)*load64(gt+8*b)*load64(bt+8*d);
                    let weight=((color+(1<<33))>>34)*load64(spatial);
                    total=total+weight;
                    red=red+a*weight;green=green+b*weight;blue=blue+d*weight;
                    spatial=spatial+8;dx=dx+1;
                }
                dy=dy+1;
            }
            store8(dst,(red+total/2)/total);
            store8(dst+1,(green+total/2)/total);
            store8(dst+2,(blue+total/2)/total);
            store8(dst+3,load8(src+3));
            src=src+4;dst=dst+4;x=x+1;
        }
        y=y+1;
    }
    im_filter_release(plan,2*axis+extra);
    return out;
}
