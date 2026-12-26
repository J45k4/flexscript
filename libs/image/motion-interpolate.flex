import "motion-model.flex";
import "motion-sample.flex";

// Only treat a global model as a second visible surface when it explains
// at least three quarters of the maximum weighted agreement. Otherwise a
// single bright layer can pull unrelated pixels into the camera warp.
fn im_motion_dominant(f) {return load64(f+96)>=192;}

// Forward-project each grid center to the requested instant. Four nearby
// tiles receive a vote weighted by proximity and forward/backward agreement.
// Keep independent winners from A and B, plus a competing non-camera motion
// so a moving foreground can cross a stationary, well-textured background.
fn im_motion_project(f,map,side,t) {
    let count=load64(f+40);let step=load64(f+16);let cols=load64(f+24);let rows=load64(f+32);
    let w=load64(f);let h=load64(f+8);let camera=im_motion_dominant(f);
    let p=f+128+side*count*32;let i=0;let sign=1-2*side;
    while i<count {
        let x=im_motion_min(w-1,(i%cols)*step+step/2);
        let y=im_motion_min(h-1,(i/cols)*step+step/2);
        let dx=load64(p);let dy=load64(p+8);
        let tx=x*256+((dx*t+32768)>>16)-step*128;
        let ty=y*256+((dy*t+32768)>>16)-step*128;
        let left=(tx>>8)/step;let top=(ty>>8)/step;
        if tx<0 {left= -1;}
        if ty<0 {top= -1;}
        let confidence=load64(p+24);
        let close=load64(p+16)<128 && (confidence>12 || camera);
        let different=0;
        if camera && (confidence>=48 || close) {
            let gx=load64(f+64)+((load64(f+80)*(x-w/2)-load64(f+88)*(y-h/2))>>8);
            let gy=load64(f+72)+((load64(f+80)*(y-h/2)+load64(f+88)*(x-w/2))>>8);
            different=im_motion_abs(sign*dx-gx)+im_motion_abs(sign*dy-gy)>384;
        }
        let quality=16+confidence+48*close;
        // Long, inconsistent tracks would transport unrelated colours
        // far across the frame. Let other observations fill those tiles.
        let accept=quality>=24 || im_motion_abs(dx)+im_motion_abs(dy)<=6144;
        let row=top;
        while accept && row<=top+1 {
            let col=left;
            while col<=left+1 {
                if col>=0 && col<cols && row>=0 && row<rows {
                    let dist=im_motion_abs(tx-col*step*256)+im_motion_abs(ty-row*step*256);
                    let weight=quality*(512*step-dist);
                    let tile=map+(row*cols+col)*48;let slot=tile+side*16;
                    if weight>load64(slot+8) {store64(slot,p);store64(slot+8,weight);}
                    if different && weight>load64(tile+40) {
                        store64(tile+32,p);store64(tile+40,weight);
                    }
                }
                col=col+1;
            }
            row=row+1;
        }
        p=p+32;i=i+1;
    }
    return 0;
}
fn im_motion_difference(p,q) {
    let a=p>>24;let b=q>>24;
    let d=im_motion_abs((p&255)-(q&255))+im_motion_abs(((p>>8)&255)-((q>>8)&255))
         +im_motion_abs(((p>>16)&255)-((q>>16)&255));
    if a==255 && b==255 {return d;}
    return d*im_motion_min(a,b)/255+3*im_motion_abs(a-b);
}
fn im_motion_inside(i,x,y) {
    return x>=0 && y>=0 && x<=(load64(i)-1)*256 && y<=(load64(i+8)-1)*256;
}
// A confident track leaving this location is evidence *against* its
// endpoint being visible background. The newly revealed surface often has
// no match at all in the other frame.
fn im_motion_departure(f,x,y,dx,dy,side) {
    if !im_motion_inside(f,x,y) {return 512;}
    let p=im_motion_grid_at(f,x>>8,y>>8)+side*32*load64(f+40);
    let d=im_motion_abs(dx-load64(p))+im_motion_abs(dy-load64(p+8));
    if d<=256 {return 0;}
    return (load64(p+24)+48*(load64(p+16)<128))*im_motion_min(512,d-256)/512;
}
fn im_motion_uncovered(f,x,y,gx,gy) {
    let ca=im_motion_departure(f,x,y,gx,gy,0);
    let cb=im_motion_departure(f,x+gx,y+gy,-gx,-gy,1);
    if ca>2*cb+12 {return 2;}
    if cb>2*ca+12 {return 1;}
    return 0;
}
// Near a motion boundary, compare both inverse warps. A low colour residual
// is evidence for a visible pair. Where the background is visible from just
// one end, prefer the observation whose flow agrees with that trajectory.
fn im_motion_boundary(a,b,t,x,y,p,q,gx,gy,ax,ay,visible) {
    let error=im_motion_difference(p,q);
    if error<=15 {return im_motion_mix(p,q,t);}
    let u=x-ax;let v=y-ay;let bx=u+gx;let by=v+gy;
    if !im_motion_inside(a,u,v) || !im_motion_inside(b,bx,by) {return im_motion_mix(p,q,t);}
    let left=im_motion_sample(a,u,v);let right=im_motion_sample(b,bx,by);
    let alt=im_motion_difference(left,right);
    if alt>54 && visible==1 {return left;}
    if alt>54 && visible==2 {return right;}
    if alt+12<error {return im_motion_mix(left,right,t);}
    return im_motion_mix(p,q,t);
}
fn im_motion_resolve(f,t,x0,y0,tile) {
    let w=load64(f);let h=load64(f+8);let step=load64(f+16);
    let x1=im_motion_min(w,x0+step);let y1=im_motion_min(h,y0+step);
    let cx=(x0+x1)/2-w/2;let cy=(y0+y1)/2-h/2;
    let gx=load64(f+64)+((load64(f+80)*cx-load64(f+88)*cy)>>8);
    let gy=load64(f+72)+((load64(f+80)*cy+load64(f+88)*cx)>>8);
    // Evaluate the model at the target, solving for the source position
    // implicit in target = source + t * displacement(source).
    if load64(f+80) || load64(f+88) {
        let scale=65536+((load64(f+80)*t+32768)>>16);
        let turn=(load64(f+88)*t+32768)>>16;let norm=scale*scale+turn*turn;
        let old=gx;
        gx=im_motion_round((scale*old+turn*gy)*65536,norm);
        gy=im_motion_round((scale*gy-turn*old)*65536,norm);
    }
    let dx=0;let dy=0;
    if im_motion_dominant(f) {dx=gx;dy=gy;}
    let forward=load64(tile);let back=load64(tile+16);
    let wa=load64(tile+8);let wb=load64(tile+24);
    if forward && back && im_motion_abs(load64(forward)+load64(back))+
                          im_motion_abs(load64(forward+8)+load64(back+8))<=384 {
        dx=im_motion_round(wa*load64(forward)-wb*load64(back),wa+wb);
        dy=im_motion_round(wa*load64(forward+8)-wb*load64(back+8),wa+wb);
    }else if wa>wb {dx=load64(forward);dy=load64(forward+8);}
    else if back {dx= -load64(back);dy= -load64(back+8);}
    let other=load64(tile+32);
    if other && load64(tile+40)*4>=im_motion_max(wa,wb) &&
       im_motion_abs(dx-gx)+im_motion_abs(dy-gy)<256 {
        let sign=1;
        if other>=f+128+load64(f+40)*32 {sign= -1;}
        dx=sign*load64(other);dy=sign*load64(other+8);
    }
    store64(tile,dx);store64(tile+8,dy);store64(tile+16,gx);store64(tile+24,gy);
    store64(tile+32,im_motion_max(wa,wb)/(512*step));
    return 0;
}
// A weak global fit means local motion needs to stand on its own. Look
// for trajectories supported by nearby observations in the projected
// grid. Keep coherent translations exact, including small moving objects.
// Store the new vectors in the unused camera slots at +16 and +24 so that
// results are independent of scan order and need no extra image storage.
fn im_motion_consensus(f,map) {
    let cols=load64(f+24);let rows=load64(f+32);let stride=cols*48;
    let y=0;let tile=map;
    while y<rows {
        let x=0;
        while x<cols {
            let dx=load64(tile);let dy=load64(tile+8);let quality=load64(tile+32);
            let u=dx;let v=dy;
            let first=tile-stride*(y>0)-48*(x>0);
            let last=first+stride*((y>0)+(y+1<rows));
            let width=48*(1+(x>0)+(x+1<cols));
            let support=0;let sx=0;let sy=0;let weight=0;
            while first<=last {
                let p=first;let end=p+width;
                while p<end {
                    let a=load64(p);let b=load64(p+8);let q=load64(p+32);
                    if q>=24 {
                        sx=sx+a*q;sy=sy+b*q;weight=weight+q;
                        if p!=tile && im_motion_abs(a-dx)+im_motion_abs(b-dy)<512 {support=support+1;}
                    }
                    p=p+48;
                }
                first=first+stride;
            }
            if weight<48 {u=0;v=0;}
            else if !support || (quality<32 && support<3) {
                u=im_motion_round(sx,weight);v=im_motion_round(sy,weight);
            }
            store64(tile+16,u);store64(tile+24,v);
            tile=tile+48;x=x+1;
        }
        y=y+1;
    }
    return 0;
}
fn im_motion_near(tile,p) {
    if im_motion_abs(load64(tile)-load64(p))+im_motion_abs(load64(tile+8)-load64(p+8))>384 {return tile;}
    return p;
}
fn im_motion_prediction(a,b,t,x,y,tile) {
    let dx=load64(tile);let dy=load64(tile+8);
    let u=x-((dx*t+32768)>>16);let v=y-((dy*t+32768)>>16);
    if !im_motion_inside(a,u,v) {return im_motion_sample(b,u+dx,v+dy);}
    let p=im_motion_sample(a,u,v);
    if !im_motion_inside(b,u+dx,v+dy) {return p;}
    return im_motion_mix(p,im_motion_sample(b,u+dx,v+dy),t);
}
fn im_motion_same_vector(p,q) {
    return load64(p)==load64(q) && load64(p+8)==load64(q+8);
}
// Blend overlapping predictions instead of interpolating unrelated vectors
// across a motion boundary. Use the center of each projected tile as a knot.
fn im_motion_overlap(a,b,out,f,t,x0,y0,tile) {
    let w=load64(f);let h=load64(f+8);let step=load64(f+16);
    let x1=im_motion_min(w,x0+step);let y1=im_motion_min(h,y0+step);
    let stride=48*load64(f+24);let y=y0;
    while y<y1 {
        let fy=2*(y-y0)+1-step;let dy=stride*(y1<h);
        if fy<0 {dy= -stride*(y0>0);fy= -fy;}
        let x=x0;let dst=image_pixels(out)+4*(y*w+x);
        while x<x1 {
            let fx=2*(x-x0)+1-step;let dx=48*(x1<w);
            if fx<0 {dx= -48*(x0>0);fx= -fx;}
            let sx=x*256;let sy=y*256;
            let u=im_motion_prediction(a,b,t,sx,sy,tile);
            let v=u;let r=u;
            if !im_motion_same_vector(tile,tile+dx) {v=im_motion_prediction(a,b,t,sx,sy,tile+dx);}
            if !im_motion_same_vector(tile,tile+dy) {r=im_motion_prediction(a,b,t,sx,sy,tile+dy);}
            let s=r;
            if !im_motion_same_vector(tile+dy,tile+dy+dx) {s=im_motion_prediction(a,b,t,sx,sy,tile+dy+dx);}
            let value=u;
            if u!=v || u!=r || u!=s {value=im_motion_bilinear(u,v,r,s,fx*128/step,fy*128/step);}
            bytes_store32(dst,value);
            dst=dst+4;x=x+1;
        }
        y=y+1;
    }
    return 0;
}
fn im_motion_tile(a,b,out,f,t,x0,y0,tile) {
    let w=load64(f);let h=load64(f+8);let step=load64(f+16);
    let x1=im_motion_min(w,x0+step);let y1=im_motion_min(h,y0+step);
    let gx=load64(tile+16);let gy=load64(tile+24);
    let dx=load64(tile);let dy=load64(tile+8);
    let xx=0;let xy=0;let yx=0;let yy=0;
    // A local plane follows slowly varying rotation, zoom and deformation.
    // Avoid mixing across a motion edge or blurring exact pixel translations.
    if (dx&255) || (dy&255) {
        let stride=load64(f+24)*48;
        let left=im_motion_near(tile,tile-48*(x0>0));
        let right=im_motion_near(tile,tile+48*(x1<w));
        let top=im_motion_near(tile,tile-stride*(y0>0));
        let bottom=im_motion_near(tile,tile+stride*(y1<h));
        xx=im_motion_round(load64(right)-load64(left),2*step);
        xy=im_motion_round(load64(bottom)-load64(top),2*step);
        yx=im_motion_round(load64(right+8)-load64(left+8),2*step);
        yy=im_motion_round(load64(bottom+8)-load64(top+8),2*step);
        dx=(4*dx+load64(left)+load64(right)+load64(top)+load64(bottom)+4)>>3;
        dy=(4*dy+load64(left+8)+load64(right+8)+load64(top+8)+load64(bottom+8)+4)>>3;
    }
    let boundary=im_motion_abs(dx-gx)+im_motion_abs(dy-gy)>256;
    let agx=(gx*t+32768)>>16;let agy=(gy*t+32768)>>16;
    let visible=im_motion_uncovered(f,((x0+x1)/2)*256-agx,((y0+y1)/2)*256-agy,gx,gy);
    let y=y0;
    while y<y1 {
        let pos=(y*w+x0)*4;let dest=image_pixels(out)+pos;let x=x0;
        if !dx && !dy && !boundary && !xx && !xy && !yx && !yy {
            let left=image_pixels(a)+pos;let right=image_pixels(b)+pos;
            while x<x1 {
                let p=bytes_load32(left);let q=bytes_load32(right);let value=0;
                if visible && im_motion_difference(p,q)>54 {
                    value=p;if visible==2 {value=q;}
                    if !(value>>24) {value=0;}
                }else {value=im_motion_mix(p,q,t);}
                bytes_store32(dest,value);
                left=left+4;right=right+4;dest=dest+4;x=x+1;
            }
        }else {
            let vx=dx+xx*(x0-(x0+x1)/2)+xy*(y-(y0+y1)/2);
            let vy=dy+yx*(x0-(x0+x1)/2)+yy*(y-(y0+y1)/2);
            while x<x1 {
                let u=x*256-((vx*t+32768)>>16);let bx=u+vx;
                let v=y*256-((vy*t+32768)>>16);let by=v+vy;
                let p=im_motion_sample(a,u,v);let q=im_motion_sample(b,bx,by);let value=0;
                if !im_motion_inside(a,u,v) {value=q;}
                else if !im_motion_inside(b,bx,by) {value=p;}
                else if boundary {value=im_motion_boundary(a,b,t,x*256,y*256,p,q,gx,gy,agx,agy,visible);}
                else if visible && im_motion_difference(p,q)>54 {value=p;if visible==2 {value=q;}}
                else {value=im_motion_mix(p,q,t);}
                bytes_store32(dest,value);dest=dest+4;x=x+1;vx=vx+xx;vy=vy+yx;
            }
        }
        y=y+1;
    }
    return 0;
}
// On a verified integer translation both warped samples coincide throughout
// the overlap. Sample just one endpoint there and the visible one at edges.
fn im_motion_scroll_frame(a,b,out,f,t) {
    let w=load64(f);let h=load64(f+8);
    let dx=load64(f+64);let dy=load64(f+72);
    let ax=(dx*t+32768)>>16;let ay=(dy*t+32768)>>16;
    let left=im_motion_max(0,(ax+255)>>8);let right=w+im_motion_min(0,ax>>8);
    let dst=image_pixels(out);let y=0;
    while y<h {
        let v=y*256-ay;
        if v<0 || v>(h-1)*256 {
            im_motion_shift_line(b,dst,dx-ax,v+dy,w);
        }else {
            if left {im_motion_shift_line(b,dst,dx-ax,v+dy,left);}
            im_motion_shift_line(a,dst+4*left,left*256-ax,v,right-left);
            if right<w {im_motion_shift_line(b,dst+4*right,right*256-ax+dx,v+dy,w-right);}
        }
        dst=dst+w*4;y=y+1;
    }
    return 0;
}
fn image_interpolate_flow(c,a,b,f,t) {
    if c<=0 {return 0;}
    im_ok(c);
    if !im_motion_pair(c,a,b) {return 0;}
    let w=image_width(a);let h=image_height(a);
    if !im_motion_field(f,w,h) {return im_fail(c,"Interpolation needs a matching motion field");}
    if t<0 || t>65536 {return im_fail(c,"Interpolation time must be 0 to 65536");}
    if !t || (load64(f+48) && t<32768) {return image_clone(c,a);}
    if t==65536 || load64(f+48) {return image_clone(c,b);}
    if load64(f+56) {return image_clone(c,a);}
    let out=image_create(c,w,h,image_has_alpha(a) || image_has_alpha(b));
    if !out {return 0;}
    if load64(f+112) {im_motion_scroll_frame(a,b,out,f,t);return out;}
    let bytes=load64(f+40)*48;let map=alloc(bytes);
    if map<=0 {image_free(out);return im_fail(c,"Cannot allocate projected motion grid");}
    im_motion_project(f,map,0,t);im_motion_project(f,map,1,65536-t);
    let step=load64(f+16);let y=0;let tile=map;
    while y<h {
        let x=0;
        while x<w {
            im_motion_resolve(f,t,x,y,tile);
            tile=tile+48;x=x+step;
        }
        y=y+step;
    }
    let camera=im_motion_dominant(f);
    if !camera {im_motion_consensus(f,map);}
    tile=map;y=0;
    while y<h {
        let x=0;
        while x<w {
            if camera {im_motion_tile(a,b,out,f,t,x,y,tile);}
            else {im_motion_overlap(a,b,out,f,t,x,y,tile+16);}
            tile=tile+48;x=x+step;
        }
        y=y+step;
    }
    syscall(11,map,bytes,0,0,0,0);
    return out;
}
fn image_interpolate(c,a,b,t) {
    if c<=0 {return 0;}
    im_ok(c);
    if !im_motion_pair(c,a,b) {return 0;}
    if t<0 || t>65536 {return im_fail(c,"Interpolation time must be 0 to 65536");}
    if !t {return image_clone(c,a);}
    if t==65536 {return image_clone(c,b);}
    let f=image_flow(c,a,b);
    if !f {return 0;}
    let out=image_interpolate_flow(c,a,b,f,t);
    image_flow_free(f);return out;
}
