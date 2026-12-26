import "motion-model.flex";
import "motion-sample.flex";

// State stores dimensions, smoothing period, owned previous frame, current
// correction, optional crop per edge, scratch for the proposed correction.
fn image_stabilizer(c,w,h,smoothing) {
    if c<=0 {return 0;}
    im_ok(c);
    if !im_motion_valid(w,h) {return im_fail(c,"Invalid stabilization dimensions");}
    if smoothing<1 || smoothing>240 {return im_fail(c,"Stabilization smoothing must be 1 to 240 frames");}
    let s=alloc(112);
    if s<=0 {return im_fail(c,"Cannot allocate stabilizer");}
    store64(s,w);store64(s+8,h);store64(s+16,smoothing);return s;
}
fn image_stabilizer_reset(s) {
    if s>0 {image_free(load64(s+24));bytes_fill(s+24,0,40);}
    return 0;
}
fn image_stabilizer_free(s) {
    if s>0 {image_stabilizer_reset(s);syscall(11,s,112,0,0,0,0);}
    return 0;
}
fn image_stabilizer_crop(c,s,permille) {
    if c<=0 {return 0;}
    im_ok(c);
    if s<=0 || permille<0 || permille>200 {return im_fail(c,"Crop per edge must be 0 to 200 per thousand");}
    store64(s+64,permille);return 1;
}

// Compose output->previous with previous->current, then move the virtual
// camera 1/period of the remaining distance toward the observed camera.
// Damp rotation and zoom as well as translation. Store the inverse sampling
// map, avoiding an unbounded cumulative path even for a long continuous pan.
fn im_motion_correction(s,f) {
    let next=s+80;let period=load64(s+16);
    if !f || load64(f+48) || period==1 {bytes_fill(next,0,32);return 0;}
    let scale=65536+load64(f+80);let turn=load64(f+88);
    let oldx=load64(s+32);let oldy=load64(s+40);
    let olda=65536+load64(s+48);let oldb=load64(s+56);
    let tx=load64(f+64)*256+((scale*oldx-turn*oldy+32768)>>16);
    let ty=load64(f+72)*256+((scale*oldy+turn*oldx+32768)>>16);
    let a=((scale*olda-turn*oldb+32768)>>16)-65536;
    let b=(scale*oldb+turn*olda+32768)>>16;
    let mix=(period-1)*65536/period;
    // Bound the worst corner displacement in each axis. A fixed field of
    // view prevents the "breathing" caused by a frame-dependent crop.
    let w=load64(s);let h=load64(s+8);
    let mx=im_motion_abs(tx)+(im_motion_abs(a)*w+im_motion_abs(b)*h)/2;
    let my=im_motion_abs(ty)+(im_motion_abs(a)*h+im_motion_abs(b)*w)/2;
    if mx {mix=im_motion_min(mix,im_motion_max(w,16)*536870912/mx);}
    if my {mix=im_motion_min(mix,im_motion_max(h,16)*536870912/my);}
    store64(next,(tx*mix+32768)>>16);store64(next+8,(ty*mix+32768)>>16);
    store64(next+16,(a*mix+32768)>>16);store64(next+24,(b*mix+32768)>>16);
    return 0;
}
fn im_motion_warp(c,i,m,crop) {
    let tx=load64(m);let ty=load64(m+8);let a=load64(m+16);let b=load64(m+24);
    if !tx && !ty && !a && !b && !crop {return image_clone(c,i);}
    let w=image_width(i);let h=image_height(i);
    let out=image_create(c,w,h,image_has_alpha(i));
    if !out {return 0;}
    let step=65536+a;
    if crop {
        let zoom=1000-2*crop;
        step=im_motion_round(step*zoom,1000);b=im_motion_round(b*zoom,1000);
    }
    let baseX=(w/2)*65536+tx-step*(w/2)+b*(h/2);
    let baseY=(h/2)*65536+ty-step*(h/2)-b*(w/2);
    let p=image_pixels(out);let y=0;
    if step==65536 && !b {
        while y<h {
            im_motion_shift_line(i,p,(tx+128)>>8,((ty+128)>>8)+y*256,w);
            p=p+4*w;y=y+1;
        }
        return out;
    }
    while y<h {
        let xq=baseX;let yq=baseY;let end=p+w*4;
        while p<end {
            bytes_store32(p,im_motion_sample(i,(xq+128)>>8,(yq+128)>>8));
            xq=xq+step;yq=yq+b;p=p+4;
        }
        baseX=baseX-b;baseY=baseY+step;y=y+1;
    }
    return out;
}
fn image_stabilize_flow(c,s,frame,f) {
    if c<=0 {return 0;}
    im_ok(c);
    if s<=0 || !im_motion_image(frame) || !im_motion_size(frame,load64(s),load64(s+8)) {
        return im_fail(c,"Frame does not match stabilizer dimensions");
    }
    let previous=load64(s+24);
    if f && (!previous || !im_motion_field(f,load64(s),load64(s+8))) {
        return im_fail(c,"Stabilization needs a matching previous-to-current flow");
    }
    let owned=0;
    if !f && previous && load64(s+16)>1 {
        owned=im_motion_estimate(c,previous,frame,1);
        if !owned {return 0;}
        f=owned;
    }
    im_motion_correction(s,f);image_flow_free(owned);
    let out=im_motion_warp(c,frame,s+80,load64(s+64));
    if !out {return 0;}
    // Only advance after both output and history are available. A caller
    // may immediately reuse the input buffer for decoding the next frame.
    if !previous {
        previous=image_clone(c,frame);
        if !previous {image_free(out);return 0;}
        store64(s+24,previous);
    }else {
        bytes_copy(image_pixels(previous),image_pixels(frame),load64(s)*load64(s+8)*4);
        store64(previous+40,image_has_alpha(frame));
    }
    bytes_copy(s+32,s+80,32);
    return out;
}
fn image_stabilize(c,s,frame) {return image_stabilize_flow(c,s,frame,0);}
