// Native training inputs. The held-out images and generator live only in
// tests/image/restore-quality.flex. The trainer never opens the test inputs.
import "lib/host.flex";
import "../libs/image/png.flex";
import "../libs/image/restore-features.flex";

global irt_state=0;
fn irt_random(n) {
    irt_state=(1664525*irt_state+1013904223)&0xffffffff;
    return ((irt_state>>8)*n)>>24;
}

fn irt_photo(c,name) {
    let data=h_read(h_cat3("tests/image/restore-data/",name,".png"));
    let image=im_decode_png(c,data,h_file_size);
    h_assert(image,image_error(c));
    h_assert(image_width(image)==128 && image_height(image)==128,"Training crop dimensions");
    return image;
}

// Generate center-aligned low resolution examples at all four sampling
// origins. Round the two-dimensional 2x2 average only once.
fn irt_reduce(c,image,ox,oy) {
    let w=(image_width(image)-ox)/2;let h=(image_height(image)-oy)/2;
    let out=image_create(c,w,h,0);h_assert(out,image_error(c));
    let stride=image_stride(image);let dst=image_pixels(out);let y=0;
    while y<h {
        let q=image_pixels(image)+(2*y+oy)*stride+4*ox;let x=0;
        while x<w {
            let k=0;
            while k<3 {
                let a=q+k;let b=a+stride;
                store8(dst+k,(load8(a)+load8(a+4)+load8(b)+load8(b+4)+2)>>2);
                k=k+1;
            }
            store8(dst+3,255);dst=dst+4;q=q+8;x=x+1;
        }
        y=y+1;
    }
    return out;
}

// Original procedural scenes. Draw subpixel lines, tilted rectangles and
// ellipses over color gradients, then integrate four samples per pixel.
fn irt_scene(c,id) {
    irt_state=43111+id*1109;
    let canvas=image_create(c,256,256,0);h_assert(canvas,image_error(c));
    let pixels=image_pixels(canvas);let y=0;
    while y<256 {
        let x=0;
        while x<256 {
            let v=(x*(id+1)+y*(6-id))/7;
            let q=pixels+4*(256*y+x);
            store8(q,v);store8(q+1,192-v/2);store8(q+2,255-v);store8(q+3,255);
            x=x+1;
        }
        y=y+1;
    }
    let layer=0;
    while layer<72 {
        let cx=irt_random(256);let cy=irt_random(256);
        let dx=irt_random(65)-32;let dy=32;
        if layer&1 {dy=dx;dx=32;}
        let w=4+irt_random(53);let h=5+irt_random(55);
        if layer%3==1 {h=1+irt_random(5);}
        let rgb=irt_random(16777216)|0xff000000;
        y=0;
        while y<256 {
            let x=0;
            while x<256 {
                let u=dx*(x-cx)+dy*(y-cy);let v=dx*(y-cy)-dy*(x-cx);
                if u<0 {u=-u;}if v<0 {v=-v;}
                if u<w*32 && v<h*32 {
                    if layer%3 || (u*h)*(u*h)+(v*w)*(v*w)<(w*h*32)*(w*h*32) {
                        bytes_store32(pixels+4*(y*256+x),rgb);
                    }
                }
                x=x+1;
            }
            y=y+1;
        }
        layer=layer+1;
    }
    let result=irt_reduce(c,canvas,0,0);image_free(canvas);return result;
}

fn irt_source(c,index) {
    if index==0 {return irt_photo(c,"camera");}
    if index==1 {return irt_photo(c,"coffee");}
    if index==2 {return irt_photo(c,"brick");}
    if index==3 {return irt_photo(c,"grass");}
    return irt_scene(c,index-4);
}

fn irt_strength(level) {
    if !level {return 10;}return level*25;
}

// A sum of twelve centered uniform bytes has standard deviation nearly
// 256. Scaling it by 32*strength/100 generates the requested noise level.
fn irt_noise(strength) {
    let sum=-1530;let j=0;
    while j<12 {sum=sum+irt_random(256);j=j+1;}
    let n=sum*strength*32;
    if n<0 {return (n-12800)/25600;}
    return (n+12800)/25600;
}

fn irt_noisy(c,clean,id,level,shared) {
    let noisy=image_clone(c,clean);h_assert(noisy,image_error(c));
    let strength=irt_strength(level);let p=image_pixels(noisy);
    irt_state=711171+id*1511+level*53+shared;
    let end=p+load64(noisy+32);
    while p<end {
        let noise=irt_noise(strength);
        store8(p,imr_clip(load8(p)+noise));
        if !shared {noise=irt_noise(strength);}
        store8(p+1,imr_clip(load8(p+1)+noise));
        if !shared {noise=irt_noise(strength);}
        store8(p+2,imr_clip(load8(p+2)+noise));p=p+4;
    }
    return noisy;
}
