import "restore-quality.flex";

fn irtest_output(c,src,dst,scale) {
    h_assert(dst,image_error(c));
    h_assert(!image_error(c),"Successful restoration left a stale error");
    h_assert(src!=dst && image_pixels(src)!=image_pixels(dst),"Restoration must return owned pixels");
    h_assert(image_width(dst)==scale*image_width(src) && image_height(dst)==scale*image_height(src) &&
             image_stride(dst)==4*image_width(dst) && image_has_alpha(dst)==image_has_alpha(src),
             "Incorrect restored RGBA layout");
    return 0;
}

fn irtest_bad(c,i) {
    h_assert(!image_denoise(c,i,50) && image_error(c),"Denoise accepted a bad image");
    h_assert(!image_super_resolution(c,i) && image_error(c),"Super-resolution accepted a bad image");
    return 0;
}

fn irtest_contract(c) {
    irtest_bad(c,0);
    let src=image_create(c,1,1,1);h_assert(src,image_error(c));
    bytes_store32(image_pixels(src),0x0044ee11);
    h_assert(!image_denoise(0,src,50) && !image_super_resolution(0,src),"Missing image context");
    h_assert(!image_denoise(c,src,-1) && image_error(c),"Negative strength");
    h_assert(!image_denoise(c,src,101) && image_error(c),"Oversized strength");
    let clone=image_denoise(c,src,0);irtest_output(c,src,clone,1);
    h_assert(bytes_load32(image_pixels(clone))==0x0044ee11,"Strength zero changed invisible RGB");
    store8(image_pixels(clone),0);
    h_assert(load8(image_pixels(src))==17,"Strength zero aliased its source");
    image_free(clone);
    // Forged headers are rejected before accessing their claimed pixel span.
    let fake=h_take(48);bytes_copy(fake,src,48);
    store64(fake,9223372036854775807);irtest_bad(c,fake);store64(fake,1);
    store64(fake+8,0);irtest_bad(c,fake);store64(fake+8,1);
    store64(fake+16,3);irtest_bad(c,fake);store64(fake+16,4);
    store64(fake+32,3);irtest_bad(c,fake);store64(fake+32,4);
    store64(fake+40,2);irtest_bad(c,fake);store64(fake+40,0);
    store64(fake+24,0);irtest_bad(c,fake);store64(fake+24,image_pixels(src));
    store64(fake,10000001);store64(fake+16,40000004);store64(fake+32,40000004);
    h_assert(!image_super_resolution(c,fake) && image_error(c),"2x output above 40 MP");
    image_free(src);return 0;
}

fn irtest_fixed(c,w,h,alpha,rgba) {
    let image=image_create(c,w,h,alpha);h_assert(image,image_error(c));
    let i=0;
    while i<w*h {bytes_store32(image_pixels(image)+4*i,rgba);i=i+1;}
    let expected=rgba;if !(rgba>>24) {expected=0;}
    let scale=1;
    while scale<=2 {
        let out=0;
        if scale==1 {out=image_denoise(c,image,100);}else {out=image_super_resolution(c,image);}
        irtest_output(c,image,out,scale);
        i=0;
        while i<scale*scale*w*h {
            h_assert(bytes_load32(image_pixels(out)+4*i)==expected,"Constant field changed");i=i+1;
        }
        image_free(out);scale=scale+1;
    }
    image_free(image);return 0;
}

// Independently compute the 2x coverage, clamping each source coordinate.
fn irtest_alpha(image,x,y) {
    let w=image_width(image);let h=image_height(image);let sum=0;
    let xx=x/2;let yy=y/2;let dx=-1;let dy=-1;
    if x&1 {dx=1;}if y&1 {dy=1;}
    let j=0;
    while j<2 {
        let i=0;
        while i<2 {
            let sx=xx+i*dx;let sy=yy+j*dy;
            if sx<0 || sx>=w {sx=xx;}if sy<0 || sy>=h {sy=yy;}
            let v=load8(image_pixels(image)+4*(sy*w+sx)+3);
            sum=sum+v*(3-2*i)*(3-2*j);i=i+1;
        }
        j=j+1;
    }
    return (sum+8)/16;
}

fn irtest_transparency(c) {
    let a=image_create(c,13,9,1);h_assert(a,image_error(c));
    let b=image_create(c,13,9,1);h_assert(b,image_error(c));
    let t=0;
    while t<117 {
        let alpha=(t*113+1)&255;if t%4==0 {alpha=0;}
        let v=0x3044ea|(alpha<<24);let u=v;
        if !alpha {v=0xff0000;u=0x00ff28;}
        bytes_store32(image_pixels(a)+4*t,v);bytes_store32(image_pixels(b)+4*t,u);t=t+1;
    }
    let original=image_clone(c,a);h_assert(original,image_error(c));
    let scale=1;
    while scale<=2 {
        let result=0;let other=0;
        if scale==1 {result=image_denoise(c,a,67);other=image_denoise(c,b,67);}
        else {result=image_super_resolution(c,a);other=image_super_resolution(c,b);}
        irtest_output(c,a,result,scale);irtest_output(c,b,other,scale);
        h_assert(h_bytes(image_pixels(result),image_pixels(other),load64(result+32)),
                 "Hidden RGB leaked into restoration");
        let i=0;
        while i<117*scale*scale {
            let alpha=0;
            if scale==1 {alpha=load8(image_pixels(a)+4*i+3);}
            else {alpha=irtest_alpha(a,i%26,i/26);}
            let expected=0;if alpha {expected=0x3044ea|(alpha<<24);}
            h_assert(bytes_load32(image_pixels(result)+4*i)==expected,"Coverage or visible color changed");
            i=i+1;
        }
        image_free(result);image_free(other);scale=scale+1;
    }
    h_assert(h_bytes(image_pixels(a),image_pixels(original),117*4),"Restoration modified source");
    image_free(original);image_free(a);image_free(b);return 0;
}

// Exercise all reflections and transposes, including sign changes of
// diagonal edge phases, non-square boundaries and mixed transparency.
fn irtest_symmetries(c,alpha) {
    let src=image_create(c,23,17,alpha);h_assert(src,image_error(c));
    let y=0;
    while y<17 {
        let x=0;
        while x<23 {
            let a=255;if alpha {a=(x*119+y*71)&255;if (x+y)%11==0 {a=0;}}
            let v=19;if (x+y)%9<3 || x-y>=10 {v=235;}
            let color=v|(((3*v+8*x)&255)<<8)|(((v+9*y)&255)<<16)|(a<<24);
            bytes_store32(image_pixels(src)+4*(23*y+x),color);x=x+1;
        }
        y=y+1;
    }
    let sr=image_super_resolution(c,src);irtest_output(c,src,sr,2);
    let dn=image_denoise(c,src,37);irtest_output(c,src,dn,1);
    let turn=2;
    while turn<=8 {
        let oriented=image_orient(c,src,turn);h_assert(oriented,image_error(c));
        let expected=image_orient(c,sr,turn);h_assert(expected,image_error(c));
        let actual=image_super_resolution(c,oriented);irtest_output(c,oriented,actual,2);
        h_assert(h_bytes(image_pixels(expected),image_pixels(actual),load64(actual+32)),
                 "2x result depended on image orientation");
        image_free(actual);image_free(expected);
        expected=image_orient(c,dn,turn);h_assert(expected,image_error(c));
        actual=image_denoise(c,oriented,37);irtest_output(c,oriented,actual,1);
        h_assert(h_bytes(image_pixels(expected),image_pixels(actual),load64(actual+32)),
                 "Denoising depended on image orientation");
        image_free(actual);image_free(expected);image_free(oriented);turn=turn+1;
    }
    image_free(sr);image_free(dn);image_free(src);return 0;
}

// Every signed row must retain an exact unit DC response after quantization.
fn irtest_weights() {
    let weights=h_take(21600);imr_super_weights(weights);let row=0;
    while row<108 {
        let sum=0;let k=0;
        while k<25 {sum=sum+load64(weights+200*row+8*k);k=k+1;}
        h_assert(sum==4096,"Non-unit 2x filter row");row=row+1;
    }
    let strength=0;
    while strength<=100 {
        imr_denoise_weights(weights,strength);let k=0;
        while k<168 {
            let v=load64(weights+k*8);
            h_assert(v>= -32768 && v<=32767 && (strength || !v),"Denoise interpolation");
            k=k+1;
        }
        strength=strength+1;
    }
    return 0;
}

fn main() {
    let c=image_context_scalar();h_assert(c,"Restoration test context");
    irtest_contract(c);irtest_weights();
    irtest_fixed(c,1,1,0,0xff557298);irtest_fixed(c,1,9,1,0x0109ceff);
    irtest_fixed(c,13,1,1,0x86ee217a);irtest_fixed(c,5,5,1,0x00ef00ff);
    irtest_transparency(c);irtest_symmetries(c,0);irtest_symmetries(c,1);
    h_print(1,"PASS restoration ownership, limits, strengths, constants, coverage and symmetries\n");
    irq_evaluate(c);image_context_free(c);h_reset(0);return 0;
}
