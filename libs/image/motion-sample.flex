import "motion-flow.flex";

// Colours stay straight RGBA8 in memory. Apply alpha to the weights before
// accumulating RGB to avoid bleeding hidden colours into visible edges.
fn im_motion_mix(p,q,t) {
    if p==q {if !(p>>24) {return 0;}return p;}
    let u=65536-t;
    if (p&q)>=0xff000000 {
        let rb=((p&255)|((p&0xff0000)<<16))*u+((q&255)|((q&0xff0000)<<16))*t;
        let g=(p&0xff00)*u+(q&0xff00)*t;
        rb=rb+0x0000800000008000;
        return 0xff000000|((rb>>16)&255)|(((g+0x800000)>>16)&0xff00)|((rb>>32)&0xff0000);
    }
    u=u*(p>>24);t=t*(q>>24);
    let sum=u+t;let a=(sum+32768)>>16;
    if !a {return 0;}
    let r=((p&255)*u+(q&255)*t+sum/2)/sum;
    let g=(((p>>8)&255)*u+((q>>8)&255)*t+sum/2)/sum;
    let b=(((p>>16)&255)*u+((q>>16)&255)*t+sum/2)/sum;
    return r|(g<<8)|(b<<16)|(a<<24);
}
fn im_motion_bilinear(p,q,r,s,fx,fy) {
    let u=(256-fx)*(256-fy);let v=fx*(256-fy);let z=(256-fx)*fy;let t=fx*fy;
    if (p&q&r&s)>=0xff000000 {
        let rb=((p&255)|((p&0xff0000)<<16))*u+((q&255)|((q&0xff0000)<<16))*v
              +((r&255)|((r&0xff0000)<<16))*z+((s&255)|((s&0xff0000)<<16))*t;
        let g=(p&0xff00)*u+(q&0xff00)*v+(r&0xff00)*z+(s&0xff00)*t;
        rb=rb+0x0000800000008000;
        return 0xff000000|((rb>>16)&255)|(((g+0x800000)>>16)&0xff00)|((rb>>32)&0xff0000);
    }
    u=u*(p>>24);v=v*(q>>24);z=z*(r>>24);t=t*(s>>24);
    let sum=u+v+z+t;let alpha=(sum+32768)>>16;
    if !alpha {return 0;}
    let red=((p&255)*u+(q&255)*v+(r&255)*z+(s&255)*t+sum/2)/sum;
    let green=(((p>>8)&255)*u+((q>>8)&255)*v+((r>>8)&255)*z+((s>>8)&255)*t+sum/2)/sum;
    let blue=(((p>>16)&255)*u+((q>>16)&255)*v+((r>>16)&255)*z+((s>>16)&255)*t+sum/2)/sum;
    return red|(green<<8)|(blue<<16)|(alpha<<24);
}
fn im_motion_sample(i,x,y) {
    x=im_motion_clip(x,0,(load64(i)-1)*256);
    y=im_motion_clip(y,0,(load64(i+8)-1)*256);
    let stride=load64(i+16);
    let pos=load64(i+24)+(y>>8)*stride+(x>>8)*4;
    let p=bytes_load32(pos);let fx=x&255;let fy=y&255;
    if !fx && !fy {if !(p>>24) {return 0;}return p;}
    if !fy {return im_motion_mix(p,bytes_load32(pos+4),fx<<8);}
    if !fx {return im_motion_mix(p,bytes_load32(pos+stride),fy<<8);}
    return im_motion_bilinear(p,bytes_load32(pos+4),bytes_load32(pos+stride),bytes_load32(pos+stride+4),fx,fy);
}

// A translated scanline has constant interpolation weights. Clamp just the
// two exterior spans and copy the interior in bulk for opaque integer pans.
fn im_motion_shift_line(i,dst,x,y,n) {
    let w=image_width(i);let stride=image_stride(i);
    y=im_motion_clip(y,0,(image_height(i)-1)*256);
    let fx=x&255;let fy=y&255;let start=x>>8;
    let left=im_motion_clip(-start,0,n);
    let right=im_motion_clip(w-start-(fx!=0),left,n);
    let k=0;
    if left {
        let v=im_motion_sample(i,0,y);
        while k<left {bytes_store32(dst+k*4,v);k=k+1;}
    }
    if right>left {
        let p=image_pixels(i)+(y>>8)*stride+(start+left)*4;
        if !fx && !fy {
            if !image_has_alpha(i) {bytes_copy(dst+left*4,p,(right-left)*4);k=right;}
            else {
                while k<right {
                    let v=bytes_load32(p);if !(v>>24) {v=0;}
                    bytes_store32(dst+k*4,v);p=p+4;k=k+1;
                }
            }
        }else if !fx || !fy {
            let delta=4;if !fx {delta=stride;}
            let t=(fx+fy)<<8;
            while k<right {
                bytes_store32(dst+k*4,im_motion_mix(bytes_load32(p),bytes_load32(p+delta),t));
                p=p+4;k=k+1;
            }
        }else {
            while k<right {
                let v=im_motion_bilinear(bytes_load32(p),bytes_load32(p+4),
                        bytes_load32(p+stride),bytes_load32(p+stride+4),fx,fy);
                bytes_store32(dst+k*4,v);p=p+4;k=k+1;
            }
        }
    }
    if k<n {
        let v=im_motion_sample(i,(w-1)*256,y);
        while k<n {bytes_store32(dst+k*4,v);k=k+1;}
    }
    return 0;
}
