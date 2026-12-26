import "core.flex";
import "vp8.flex";
import "vp8enc.flex";
import "webp-lossless.flex";
import "webp-encode.flex";

// RIFF WebP (RFC 9649 section 2). A chunk's length excludes its alignment
// byte. All slices, including nested ANMF chunks, end at their parent bound.
fn wp_u24(p) {return im_le16(p)|(load8(p+2)<<16);}
fn wp_put24(p,v) {store8(p,v);store8(p+1,v>>8);store8(p+2,v>>16);return 0;}
fn wp_chunk_size(p,n) {
    if n<8 {return -1;}
    let size=bytes_load32(p+4);
    if size+(size&1)>n-8 {return -1;}
    if (size&1) && load8(p+8+size) {return -1;}
    return size;
}

fn wp_apply_alpha(c,i,p,n) {
    let w=image_width(i);let h=image_height(i);let stride=image_stride(i);
    let filter=(load8(p)>>2)&3;
    let step=1;let source=p+1;let plane=0;
    if load8(p)&1 {
        plane=wpl_load(c,p+1,n-1,w,h);
        if !plane {return 0;}
        source=image_pixels(plane)+1;step=4;
    }
    let dst=image_pixels(i)+3;let y=0;
    while y<h {
        let x=0;
        while x<w {
            let a=load8(source);
            if filter {a=a+wp_alpha_predict(dst,stride,x,y,filter);}
            store8(dst,a);dst=dst+4;source=source+step;x=x+1;
        }
        y=y+1;
    }
    image_free(plane);store64(i+40,1);
    return 1;
}

// mode 0 is a still, 1 decodes the first animation frame, 2 validates the
// structure and dimensions of subsequent frames without decoding them.
fn wp_frame(c,p,n,width,height,mode) {
    let alpha=0;let alpha_size=0;let data=0;let size=0;let lossless=0;
    while n {
        let len=wp_chunk_size(p,n);
        if len<0 {return im_fail(c,"Truncated WebP chunk");}
        let tag=bytes_load32(p);
        if tag==0x48504c41 { // ALPH
            if !width || alpha || data || len<2 {return im_fail(c,"Invalid WebP alpha chunk");}
            alpha=p+8;alpha_size=len;
            let flags=load8(alpha);
            if (flags&3)>1 || ((flags>>4)&3)>1 || (!(flags&1) && len!=width*height+1) {
                return im_fail(c,"Unsupported or truncated WebP alpha plane");
            }
        }else if tag==0x20385056 || tag==0x4c385056 { // VP8 / VP8L
            if data {return im_fail(c,"Duplicate WebP image chunk");}
            data=p+8;size=len;lossless=tag==0x4c385056;
        }else if tag==0x58385056 || tag==0x464d4e41 || (tag==0x4d494e41 && mode) {
            return im_fail(c,"Unexpected WebP frame chunk");
        }else if tag==0x50434349 && (alpha || data) {
            return im_fail(c,"Misplaced WebP color profile");
        }
        let step=8+len+(len&1);p=p+step;n=n-step;
    }
    if !data {return im_fail(c,"Missing WebP image chunk");}
    let w=0;let h=0;let hint=0;
    if lossless {
        if alpha || size<6 || load8(data)!=47 || (load8(data+4)&224) {
            return im_fail(c,"Invalid WebP lossless header");
        }
        let header=bytes_load32(data+1);
        w=(header&16383)+1;h=((header>>14)&16383)+1;hint=(header>>28)&1;
    }else {
        if size<10 || (load8(data)&1) || wp_u24(data+3)!=0x2a019d {
            return im_fail(c,"Invalid WebP VP8 key frame");
        }
        w=im_le16(data+6)&16383;h=im_le16(data+8)&16383;
    }
    if !im_valid(w,h) || (width && (w!=width || h!=height)) {
        return im_fail(c,"Invalid or inconsistent WebP dimensions");
    }
    if mode==2 {return 1;}
    if lossless {
        let out=wpl_load(c,data+5,size-5,w,h);
        if !out {return 0;}
        return wpl_rgba(out,hint);
    }
    let out=im_decode_vp8(c,data,size);if !out {return 0;}
    if image_width(out)!=w || image_height(out)!=h {
        image_free(out);return im_fail(c,"Inconsistent VP8 output dimensions");
    }
    if alpha && !wp_apply_alpha(c,out,alpha,alpha_size) {image_free(out);return 0;}
    return out;
}

fn wp_animation(c,p,n,w,h,alpha) {
    let anim=0;let first=0;let first_size=0;
    while n {
        let len=wp_chunk_size(p,n);
        if len<0 {return im_fail(c,"Truncated animated WebP chunk");}
        let tag=bytes_load32(p);
        if tag==0x4d494e41 { // ANIM
            if anim || len!=6 {return im_fail(c,"Invalid WebP animation header");}
            anim=1;
        }else if tag==0x464d4e41 { // ANMF
            if !anim || len<24 {return im_fail(c,"Invalid WebP animation frame");}
            let frame=p+8;
            let fw=wp_u24(frame+6)+1;let fh=wp_u24(frame+9)+1;
            if wp_u24(frame)*2+fw>w || wp_u24(frame+3)*2+fh>h {
                return im_fail(c,"WebP frame exceeds canvas");
            }
            if !first {first=frame;first_size=len;}
            else if !wp_frame(c,frame+16,len-16,fw,fh,2) {return 0;}
        }else if tag==0x58385056 || tag==0x48504c41 || tag==0x20385056 ||
                 tag==0x4c385056 || (tag==0x50434349 && anim) {
            return im_fail(c,"Unexpected WebP animation chunk");
        }
        let step=8+len+(len&1);p=p+step;n=n-step;
    }
    if !first {return im_fail(c,"Missing WebP animation frame");}
    let x=wp_u24(first)*2;let y=wp_u24(first+3)*2;
    let fw=wp_u24(first+6)+1;let fh=wp_u24(first+9)+1;
    let image=wp_frame(c,first+16,first_size-16,fw,fh,1);
    if !image || (fw==w && fh==h) {return image;}
    // The ANIM background is a display hint. An alpha canvas starts on
    // transparent black. For RGB-only animation, expand the unused black
    // area to opaque RGBA just like the other RGB pixels. Both blend modes
    // retain the first frame's straight-alpha values. Disposal happens later.
    let transparent=alpha || image_has_alpha(image);
    let canvas=image_create(c,w,h,transparent);
    if canvas {
        if !transparent {
            let a=image_pixels(canvas)+3;let end=image_pixels(canvas)+w*h*4;
            while a<end {store8(a,255);a=a+4;}
        }
        let row=0;let dst=image_pixels(canvas)+(y*w+x)*4;
        while row<fh {
            bytes_copy(dst+row*w*4,image_pixels(image)+row*fw*4,fw*4);
            row=row+1;
        }
    }
    image_free(image);return canvas;
}

fn im_decode_webp(c,p,n) {
    if c<=0 {return 0;}
    im_ok(c);
    if p<=0 || n<20 || n>67108864 || bytes_load32(p)!=0x46464952 || bytes_load32(p+8)!=0x50424557 {
        return im_fail(c,"Invalid WebP RIFF header");
    }
    let declared=bytes_load32(p+4);
    if declared<12 || declared>n-8 || (declared&1) {return im_fail(c,"Invalid WebP RIFF size");}
    p=p+12;n=declared-4;
    let w=0;let h=0;let flags=0;
    if bytes_load32(p)==0x58385056 { // VP8X
        let len=wp_chunk_size(p,n);
        if len<10 {return im_fail(c,"Invalid WebP extended header");}
        flags=load8(p+8);w=wp_u24(p+12)+1;h=wp_u24(p+15)+1;
        if !im_valid(w,h) {return im_fail(c,"WebP canvas exceeds 40 megapixels");}
        let step=8+len+(len&1);p=p+step;n=n-step;
    }
    let out=0;
    if flags&2 {out=wp_animation(c,p,n,w,h,flags&16);}
    else {out=wp_frame(c,p,n,w,h,0);}
    if out && (flags&16) {store64(out+40,1);}
    return out;
}

fn wp_put_chunk(p,tag,blob) {
    let n=image_blob_size(blob);
    bytes_store32(p,tag);bytes_store32(p+4,n);
    bytes_copy(p+8,image_blob_data(blob),n);
    if n&1 {store8(p+8+n,0);}
    return p+8+n+(n&1);
}
fn wp_pack(c,i,quality,frame,alpha) {
    let w=image_width(i);let h=image_height(i);
    let size=image_blob_size(frame);let n=20+size+(size&1);
    if alpha {let len=image_blob_size(alpha);n=n+26+len+(len&1);}
    let out=im_blob(c,n,3|(quality<<8));if !out {return 0;}
    store64(out+32,w);store64(out+40,h);
    let p=image_blob_data(out);
    bytes_store32(p,0x46464952);bytes_store32(p+4,n-8);bytes_store32(p+8,0x50424557);
    p=p+12;
    if alpha {
        bytes_store32(p,0x58385056);bytes_store32(p+4,10);bytes_store32(p+8,16);
        wp_put24(p+12,w-1);wp_put24(p+15,h-1);
        p=wp_put_chunk(p+18,0x48504c41,alpha);
    }
    if quality {wp_put_chunk(p,0x20385056,frame);}
    else {wp_put_chunk(p,0x4c385056,frame);}
    return out;
}
fn image_encode_webp(c,i,quality) {
    if c<=0 {return 0;}
    im_ok(c);
    if quality<0 || quality>100 {return im_fail(c,"WebP quality must be 0 to 100");}
    if i<=0 || image_pixels(i)<=0 {return im_fail(c,"Missing WebP image");}
    let w=image_width(i);let h=image_height(i);let limit=16384;
    if quality {limit=16383;}
    if !im_valid(w,h) || w>limit || h>limit {return im_fail(c,"Invalid WebP image dimensions");}
    let stride=image_stride(i);let size=load64(i+32);
    if stride<w*4 || size<w*4 || h-1>(size-w*4)/stride {
        return im_fail(c,"Invalid WebP source plane");
    }
    let transparent=0;let y=0;
    while y<h && !transparent {
        let p=image_pixels(i)+stride*y+3;let end=p+w*4;
        while p<end && load8(p)==255 {p=p+4;}
        transparent=p<end;y=y+1;
    }
    let frame=0;let alpha=0;
    if quality {
        frame=im_encode_vp8(c,i,quality);if !frame {return 0;}
        if transparent {
            alpha=wple_payload(c,i,1,1);
            if !alpha {image_blob_free(frame);return 0;}
        }
    }else {frame=wple_payload(c,i,0,transparent);if !frame {return 0;}}
    let out=wp_pack(c,i,quality,frame,alpha);
    image_blob_free(frame);image_blob_free(alpha);return out;
}
