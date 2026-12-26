// Held-out evaluation. This file imports the public operations and the
// frozen model. Nothing here is an input to the trainer.
import "../../libs/image/restore.flex";
import "../../libs/image/png.flex";
import "../../libs/image/resize.flex";
import "../../scripts/lib/host.flex";

fn irq_photo(c,name) {
    let data=h_read(h_cat3("tests/image/restore-data/",name,".png"));
    let image=im_decode_png(c,data,h_file_size);
    h_assert(image,image_error(c));
    h_assert(image_width(image)==128 && image_height(image)==128,"Evaluation crop dimensions");
    return image;
}

// Two independent targets, a chirped wave pattern and a colored contour
// map. Both use a closed-form surface instead of the training scene rasterizer.
fn irq_wave(v) {
    let a=v&511;if a>255 {a=511-a;}return a;
}
fn irq_pattern(c,kind) {
    let image=image_create(c,128,128,0);h_assert(image,image_error(c));
    let dst=image_pixels(image);let y=0;
    while y<128 {
        let x=0;
        while x<128 {
            let d=(x-52)*(x-52)+(y-71)*(y-71);
            let t=irq_wave(9*x+13*y);let u=irq_wave(d/3+9*y);
            let r=(t+u)/2;let g=irq_wave(4*x-10*y+d/5);let b=255-u;
            if kind {
                let band=(d+3*t)/410;
                r=(band*53+31)&255;g=(band*79+47)&255;b=(5*x+3*y)&255;
                if (d+3*t)%410<42 {r=32;g=36;b=42;}
            }
            bytes_store32(dst,r|(g<<8)|(b<<16)|0xff000000);dst=dst+4;x=x+1;
        }
        y=y+1;
    }
    return image;
}

// Independent per-channel uniform noise, with a different RNG and noise
// law from the twelve-uniform training mixture. The radii for strengths
// 25, 50 and 100 are 13, 27 and 55 levels respectively.
fn irq_noisy(c,clean,strength) {
    let image=image_clone(c,clean);h_assert(image,image_error(c));
    let state=0x94ea1127+strength;let radius=strength*554/1000;
    let p=image_pixels(image);let end=p+load64(image+32);
    while p<end {
        let k=0;
        while k<3 {
            state=(state^(state<<13))&0xffffffff;
            state=state^(state>>17);state=(state^(state<<5))&0xffffffff;
            let v=load8(p+k)+state%(2*radius+1)-radius;
            if v<0 {v=0;}if v>255 {v=255;}
            store8(p+k,v);k=k+1;
        }
        p=p+4;
    }
    return image;
}

fn irq_error(clean,estimate) {
    h_assert(estimate && image_width(estimate)==image_width(clean) &&
             image_height(estimate)==image_height(clean),"Restoration result dimensions");
    let q=image_pixels(clean);let p=image_pixels(estimate);
    let end=p+load64(clean+32);let error=0;
    while p<end {
        let r=load8(p)-load8(q);let g=load8(p+1)-load8(q+1);let b=load8(p+2)-load8(q+2);
        error=error+r*r+g*g+b*b;
        h_assert(load8(p+3)==255,"Opaque restoration changed coverage");
        p=p+4;q=q+4;
    }
    return error;
}

// 10*log10(255^2 / MSE), rounded to hundredths of a decibel. The ratio
// is normalized to [1,2), then successive squares give 20 fractional bits.
fn irq_psnr(error,samples) {
    if !error {return "inf";}
    let full=samples*65025;let log=0;
    while 2*error<=full {error=error*2;log=log+1048576;}
    let x=(full<<23)/error;let bit=524288;
    while bit {
        x=(x*x)>>23;
        if x>=16777216 {x=x>>1;log=log+bit;}
        bit=bit>>1;
    }
    let scaled=(log*301030+524288000)/1048576000;
    let separator=".";if scaled%100<10 {separator=".0";}
    return h_cat3(h_int(scaled/100),separator,h_int(scaled%100));
}

fn irq_report(label,baseline,learned,n) {
    h_print(1,label);h_print(1,"  ");
    h_print(1,irq_psnr(baseline,n));h_print(1," -> ");h_print(1,irq_psnr(learned,n));
    h_print(1," dB  RGB SSE ");h_print(1,h_int(baseline));h_print(1," -> ");
    h_print(1,h_int(learned));h_print(1,"\n");return 0;
}

fn irq_example(c,clean,label,totals) {
    let low=image_resize(c,clean,64,64);h_assert(low,image_error(c));
    let base=image_resize(c,low,128,128);h_assert(base,image_error(c));
    let sr=image_super_resolution(c,low);h_assert(sr,image_error(c));
    let before=irq_error(clean,base);let after=irq_error(clean,sr);
    irq_report(h_cat(label," 2x"),before,after,128*128*3);
    store64(totals,load64(totals)+before);store64(totals+8,load64(totals+8)+after);
    image_free(low);image_free(base);image_free(sr);
    let j=0;
    while j<4 {
        let strength=25;
        if j==1 {strength=37;}else if j==2 {strength=50;}else if j==3 {strength=100;}
        let noisy=irq_noisy(c,clean,strength);
        let restored=image_denoise(c,noisy,strength);h_assert(restored,image_error(c));
        before=irq_error(clean,noisy);after=irq_error(clean,restored);
        let q=totals+16*(j+1);
        store64(q,load64(q)+before);store64(q+8,load64(q+8)+after);
        if strength==50 {irq_report(h_cat(label," denoise 50"),before,after,128*128*3);}
        image_free(noisy);image_free(restored);j=j+1;
    }
    image_free(clean);return 0;
}

fn irq_summary(label,totals,count) {
    let n=128*128*3*count;let j=0;
    while j<5 {
        let method="2x";
        if j==1 {method="denoise 25";}else if j==2 {method="denoise 37";}
        else if j==3 {method="denoise 50";}else if j==4 {method="denoise 100";}
        let before=load64(totals+16*j);let after=load64(totals+16*j+8);
        irq_report(h_cat3(label," ",method),before,after,n);
        if !j {h_assert(10*after<=9*before,"2x must cut held-out squared error by at least 10%");}
        else {h_assert(5*after<=3*before,"Denoise must cut held-out squared error by at least 40%");}
        j=j+1;
    }
    return 0;
}

fn irq_evaluate(c) {
    let natural=h_zero(h_take(80),80);let procedural=h_zero(h_take(80),80);
    irq_example(c,irq_photo(c,"astronaut"),"astronaut",natural);
    irq_example(c,irq_photo(c,"chelsea"),"chelsea",natural);
    irq_example(c,irq_photo(c,"gravel"),"gravel",natural);
    irq_example(c,irq_photo(c,"text"),"text",natural);
    irq_example(c,irq_pattern(c,0),"waves",procedural);
    irq_example(c,irq_pattern(c,1),"contours",procedural);
    irq_summary("held-out crops",natural,4);irq_summary("procedural",procedural,2);
    return 0;
}
