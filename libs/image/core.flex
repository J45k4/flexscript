import "../../lib/bytes.flex";
import "native-x86.flex";

// Context: error, optional RX page, three accelerated entry points and a
// 48-byte descriptor shared by resize/orientation. Codecs own their scratch.
// Images: width, height, stride, pixels, allocation bytes, has alpha (48 bytes).
// Encoded buffers: data, length, allocation bytes, format, width, height (48).
fn image_error(c) {if c<=0 {return "Image context allocation failed";}return load64(c);}
fn im_fail(c,message) {if c>0 {store64(c,message);}return 0;}
fn im_ok(c) {if c>0 {store64(c,0);}return 0;}
fn image_width(i) {return load64(i);}
fn image_height(i) {return load64(i+8);}
fn image_stride(i) {return load64(i+16);}
fn image_pixels(i) {return load64(i+24);}
fn image_has_alpha(i) {return load64(i+40);}
fn im_valid(w,h) {return w>0 && h>0 && w<=40000000/h;}
// Image operations take owned packed RGBA8 handles. Only the explicit
// plane importer and the encoders accept a different row stride.
fn im_image_valid(i) {
    if i<=0 {return 0;}
    let w=image_width(i);let h=image_height(i);let alpha=image_has_alpha(i);
    return im_valid(w,h) && image_stride(i)==4*w && load64(i+32)==4*w*h &&
           image_pixels(i)>0 && (alpha==0 || alpha==1);
}
fn im_luma(p) {return (77*load8(p)+150*load8(p+1)+29*load8(p+2)+128)>>8;}
fn image_create(c,w,h,alpha) {
    if c<=0 {return 0;}
    im_ok(c);
    if !im_valid(w,h) {return im_fail(c,"Image dimensions exceed 40 megapixels");}
    let i=alloc(48);let p=alloc(w*h*4);
    if i<=0 || p<=0 {if i>0 {syscall(11,i,48,0,0,0,0);}if p>0 {syscall(11,p,w*h*4,0,0,0,0);}return im_fail(c,"Cannot allocate image");}
    store64(i,w);store64(i+8,h);store64(i+16,w*4);store64(i+24,p);
    store64(i+32,w*h*4);store64(i+40,alpha!=0);return i;
}
fn image_free(i) {if i>0 {syscall(11,load64(i+24),load64(i+32),0,0,0,0);syscall(11,i,48,0,0,0,0);}return 0;}
fn image_clone(c,i) {
    if c<=0 || !im_image_valid(i) {return im_fail(c,"Invalid image");}
    let out=image_create(c,load64(i),load64(i+8),load64(i+40));
    if out {bytes_copy(load64(out+24),load64(i+24),load64(i+32));}return out;
}
// Copy a borrowed top-down RGBA8 plane, including a padded camera or
// framebuffer row. The last row need not include its trailing padding.
fn image_from_rgba(c,w,h,alpha,p,stride,n) {
    if p<=0 || !im_valid(w,h) || stride<4*w || n<4*w || h-1>(n-4*w)/stride ||
       p>0x7fffffffffffffff-(h-1)*stride-(4*w-1) {
        return im_fail(c,"Invalid RGBA plane, stride or size");
    }
    let out=image_create(c,w,h,alpha);if !out {return 0;}
    let dst=image_pixels(out);
    if stride==4*w {bytes_copy(dst,p,w*h*4);}
    else {
        let y=0;
        while y<h {bytes_copy(dst+y*4*w,p+y*stride,4*w);y=y+1;}
    }
    return out;
}
fn image_blob_data(b) {return load64(b);}
fn image_blob_size(b) {return load64(b+8);}
fn image_blob_width(b) {return load64(b+32);}
fn image_blob_height(b) {return load64(b+40);}
fn image_blob_quality(b) {return load64(b+24)>>8;}
fn image_blob_free(b) {if b {syscall(11,load64(b),load64(b+16),0,0,0,0);syscall(11,b,48,0,0,0,0);}return 0;}
fn im_blob(c,n,format) {
    if n<1 || n>67108864 {return im_fail(c,"Encoded image exceeds 64 MiB");}
    let b=alloc(48);let p=alloc(n);
    if b<=0 || p<=0 {if b>0 {syscall(11,b,48,0,0,0,0);}if p>0 {syscall(11,p,n,0,0,0,0);}return im_fail(c,"Cannot allocate encoded image");}
    store64(b,p);store64(b+8,n);store64(b+16,n);store64(b+24,format);return b;
}
fn im_be16(p) {return (load8(p)<<8)|load8(p+1);}
fn im_be32(p) {return (im_be16(p)<<16)|im_be16(p+2);}
fn im_le16(p) {return load8(p)|(load8(p+1)<<8);}
fn im_t16(p,be) {if be {return im_be16(p);}return im_le16(p);}
fn im_t32(p,be) {if be {return im_be32(p);}return bytes_load32(p);}

// Bounded TIFF IFD0 metadata. Invalid/missing orientation has no pixel effect.
fn im_tiff(p,n) {
    if n<8 {return 1;}let be=load8(p)==77 && load8(p+1)==77;
    if !be && !(load8(p)==73 && load8(p+1)==73) {return 1;}
    if im_t16(p+2,be)!=42 {return 1;}let at=im_t32(p+4,be);
    if at<8 || at>n-2 {return 1;}let count=im_t16(p+at,be);at=at+2;
    if count>(n-at)/12 {return 1;}let i=0;while i<count {
        let entry=p+at+i*12;
        if im_t16(entry,be)==274 && im_t16(entry+2,be)==3 && im_t32(entry+4,be)==1 {
            let value=im_t16(entry+8,be);if value>=1 && value<=8 {return value;}return 1;
        }i=i+1;
    }return 1;
}
fn im_exif(p,n) {if n>=6 && bytes_load32(p)==0x66697845 && im_le16(p+4)==0 {p=p+6;n=n-6;}return im_tiff(p,n);}
fn image_orientation(p,n) {
    if p<=0 || n<1 || n>67108864 {return 1;}
    if n>=2 && load8(p)==255 && load8(p+1)==216 {
        let at=2;while at<n {
            if load8(p+at)!=255 {return 1;}while at<n && load8(p+at)==255 {at=at+1;}
            if at>=n {return 1;}let marker=load8(p+at);at=at+1;
            if marker==218 || marker==217 {return 1;}
            if marker!=1 && !(marker>=208 && marker<=215) {
                if at>n-2 {return 1;}let len=im_be16(p+at);if len<2 || len>n-at {return 1;}
                if marker==225 {let o=im_exif(p+at+2,len-2);if o!=1 {return o;}}at=at+len;
            }
        }
    }else if n>=8 && bytes_load32(p)==0x474e5089 && bytes_load32(p+4)==0x0a1a0a0d {
        let at=8;while at<=n-12 {let len=im_be32(p+at);if len>n-at-12 {return 1;}
            if bytes_load32(p+at+4)==0x444e4549 {return 1;}
            if bytes_load32(p+at+4)==0x66495865 {return im_exif(p+at+8,len);}at=at+len+12;
        }
    }else if n>=12 && bytes_load32(p)==0x46464952 && bytes_load32(p+8)==0x50424557 {
        let size=bytes_load32(p+4)+8;if size>n || size<12 {return 1;}n=size;
        let at=12;while at<=n-8 {let tag=bytes_load32(p+at);let len=bytes_load32(p+at+4);
            if len>n-at-8 {return 1;}if tag==0x46495845 {return im_exif(p+at+8,len);}at=at+8+len+(len&1);
        }
    }return 1;
}
fn image_orient(c,i,o) {
    if c<=0 || !im_image_valid(i) {return im_fail(c,"Invalid image");}
    if o<1 || o>8 {return im_fail(c,"Invalid image orientation");}
    if o==1 {return image_clone(c,i);}
    let w=load64(i);let h=load64(i+8);let ow=w;let oh=h;if o>=5 {ow=h;oh=w;}
    let out=image_create(c,ow,oh,load64(i+40));if !out {return 0;}
    // Resolve each orientation to an affine walk once, outside the pixel loop.
    let start=load64(i+24);let dx=4;let dy=w*4;
    if o==2 {start=start+(w-1)*4;dx=-4;}
    else if o==3 {start=start+(w*h-1)*4;dx=-4;dy=-w*4;}
    else if o==4 {start=start+(h-1)*w*4;dy=-w*4;}
    else if o==5 {dx=w*4;dy=4;}
    else if o==6 {start=start+(h-1)*w*4;dx=-w*4;dy=4;}
    else if o==7 {start=start+(w*h-1)*4;dx=-w*4;dy=-4;}
    else if o==8 {start=start+(w-1)*4;dx=w*4;dy=-4;}
    let dest=load64(out+24);
    if load64(c+32) {
        let args=c+40;store64(args,start);store64(args+8,dest);store64(args+16,ow);store64(args+24,oh);store64(args+32,dx);store64(args+40,dy);
        native_call1(load64(c+32),args);return out;
    }
    let y=0;while y<oh {let source=start;let x=0;while x<ow {
        bytes_store32(dest,bytes_load32(source));source=source+dx;dest=dest+4;x=x+1;
    }start=start+dy;y=y+1;}return out;
}

// The scalar context never requests executable pages. Enable the optional
// x86 pixel kernels later with image_acceleration(c,1) if desired.
fn image_context_scalar() {
    let c=alloc(88);if c<=0 {return 0;}
    return c;
}
fn image_context() {
    let c=image_context_scalar();
    if c {image_acceleration(c,1);}
    return c;
}
fn image_context_free(c) {
    if c<=0 {return 0;}
    if load64(c+8) {syscall(11,load64(c+8),4096,0,0,0,0);}
    syscall(11,c,88,0,0,0,0);return 0;
}
