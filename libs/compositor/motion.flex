import "core.flex";

// Q16 coordinates and exact bilinear weights. Clamp at the last pixel
// center, including when a dimension is one. Round only the final result.
fn comp__bilinear(a,b,c,d,wa,wb,wc,wd) {
    return (a*wa+b*wb+c*wc+d*wd+0x80000000)>>32;
}

fn comp__sample(w,h,src,x,y) {
    x=comp__clamp(x,0,(w-1)<<16);y=comp__clamp(y,0,(h-1)<<16);
    let s=x>>16;let t=y>>16;
    let p=src+(t*w+s)*8;
    let right=(s+1<w)*8;let down=(t+1<h)*w*8;
    let a=load64(p);let b=load64(p+right);let c=load64(p+down);let d=load64(p+down+right);
    let u=x&65535;let v=y&65535;
    let wa=(65536-u)*(65536-v);let wb=u*(65536-v);
    let wc=(65536-u)*v;let wd=u*v;
    return comp_pack(comp__bilinear(comp_r(a),comp_r(b),comp_r(c),comp_r(d),wa,wb,wc,wd),
                     comp__bilinear(comp_g(a),comp_g(b),comp_g(c),comp_g(d),wa,wb,wc,wd),
                     comp__bilinear(comp_b(a),comp_b(b),comp_b(c),comp_b(d),wa,wb,wc,wd));
}

// The destination-to-source radial map is p' = p * (1 + k1*r^2 + k2*r^4).
// Signed Q16 coefficients. One radius spans half the longer image side.
fn comp_distort(w,h,src,dst,k1,k2) {
    if !comp__size(w,h) || src<=0 || dst<=0 || dst==src ||
       k1< -262144 || k1>262144 || k2< -262144 || k2>262144 {return 0;}
    let side=w;if h>w {side=h;}
    let i=0;
    while i<w*h {
        let x=i%w;let y=i/w;let dx=2*x+1-w;let dy=2*y+1-h;
        let r2=((dx*dx+dy*dy)<<16)/(side*side);
        let delta=((k1+((k2*r2)>>16))*r2)>>16;
        let sx=(x<<16)+dx*delta/2;let sy=(y<<16)+dy*delta/2;
        let c=0;
        if sx>=0 && sx<=((w-1)<<16) && sy>=0 && sy<=((h-1)<<16) {
            c=comp__sample(w,h,src,sx,sy);
        }
        store64(dst+i*8,c);
        i=i+1;
    }
    return 1;
}

// Symmetric shutter in Q12 frame intervals. Motion is Q16 pixels per frame.
fn comp_motion_blur(w,h,src,motion,dst,shutter,samples) {
    if !comp__size(w,h) || src<=0 || motion<=0 || dst<=0 || dst==src || dst==motion ||
       shutter<0 || shutter>16384 || samples<1 || samples>64 {return 0;}
    let i=0;
    while i<w*h {
        let v=load64(motion+i*8);
        if !v || !shutter || samples==1 {store64(dst+i*8,load64(src+i*8));}
        else {
            let x=(i%w)<<16;let y=(i/w)<<16;
            let vx=comp_motion_x(v)*shutter;let vy=comp_motion_y(v)*shutter;
            let j=0;let r=0;let g=0;let b=0;
            while j<samples {
                let t=2*j+1-samples;
                let c=comp__sample(w,h,src,x+vx*t/(8192*samples),y+vy*t/(8192*samples));
                r=r+comp_r(c);g=g+comp_g(c);b=b+comp_b(c);
                j=j+1;
            }
            let half=samples>>1;
            store64(dst+i*8,comp_pack((r+half)/samples,(g+half)/samples,(b+half)/samples));
        }
        i=i+1;
    }
    return 1;
}

fn comp__matches(i,j,depth,other_z,ids,other_ids,tolerance) {
    if ids && load64(ids+i*8)!=load64(other_ids+j*8) {return 0;}
    if !depth {return 1;}
    let a=load64(depth+i*8);let b=load64(other_z+j*8);
    if a<=0 || b<=0 {return a==b;}
    let error=(a>>12)*tolerance+(((a&4095)*tolerance)>>12);
    return comp__abs(a-b)<=error;
}

// Clip history to the range of the current same-surface 3x3 neighborhood.
fn comp__clip_history(w,h,current,depth,ids,tolerance,pixel,history) {
    let c=load64(current+pixel*8);
    let r0=comp_r(c);let g0=comp_g(c);let b0=comp_b(c);
    let r1=r0;let g1=g0;let b1=b0;
    let x=pixel%w;let y=pixel/w;
    let j=comp__clamp(y-1,0,h-1);
    while j<=y+1 && j<h {
        let i=comp__clamp(x-1,0,w-1);
        while i<=x+1 && i<w {
            let tap=j*w+i;
            if tap!=pixel && comp__matches(pixel,tap,depth,depth,ids,ids,tolerance) {
                c=load64(current+tap*8);
                let r=comp_r(c);let g=comp_g(c);let b=comp_b(c);
                if r<r0 {r0=r;}if r>r1 {r1=r;}
                if g<g0 {g0=g;}if g>g1 {g1=g;}
                if b<b0 {b0=b;}if b>b1 {b1=b;}
            }
            i=i+1;
        }
        j=j+1;
    }
    return comp_pack(comp__clamp(comp_r(history),r0,r1),
                     comp__clamp(comp_g(history),g0,g1),
                     comp__clamp(comp_b(history),b0,b1));
}

// Renderer motion = current minus previous in pixels (positive Y down).
// Reject individual bilinear taps across depth/ID changes, and reduce the
// history weight by lost coverage. No history is retained between calls.
fn comp_temporal(w,h,current,previous,motion,depth,previous_z,ids,previous_ids,dst,weight,tolerance) {
    if !comp__size(w,h) || current<=0 || dst<=0 || previous<0 || motion<0 ||
       weight<0 || weight>4096 || tolerance<0 || tolerance>4096 {return 0;}
    if !previous || !weight {bytes_copy(dst,current,w*h*8);return 1;}
    if depth<0 || previous_z<0 || ids<0 || previous_ids<0 ||
       (!depth)!=(!previous_z) || (!ids)!=(!previous_ids) ||
       dst==current || dst==previous || dst==motion || dst==depth || dst==previous_z ||
       dst==ids || dst==previous_ids {return 0;}
    let i=0;
    while i<w*h {
        let now=load64(current+i*8);let result=now;
        let x=(i%w)<<16;let y=(i/w)<<16;
        if motion {
            let v=load64(motion+i*8);
            x=x-comp_motion_x(v);y=y-comp_motion_y(v);
        }
        if x>=0 && x<=((w-1)<<16) && y>=0 && y<=((h-1)<<16) {
            let base=(y>>16)*w+(x>>16);let u=x&65535;let v=y&65535;
            let k=0;let total=0;let r=0;let g=0;let b=0;
            while k<4 {
                let wx=65536-u;let wy=65536-v;
                if k&1 {wx=u;}
                if k&2 {wy=v;}
                let t=wx*wy;
                let tap=base+(k&1)+(k>>1)*w;
                if t && comp__matches(i,tap,depth,previous_z,ids,previous_ids,tolerance) {
                    let c=load64(previous+tap*8);
                    r=r+t*comp_r(c);g=g+t*comp_g(c);b=b+t*comp_b(c);total=total+t;
                }
                k=k+1;
            }
            if total {
                let half=total>>1;
                let history=comp_pack((r+half)/total,(g+half)/total,(b+half)/total);
                if history!=now {
                    history=comp__clip_history(w,h,current,depth,ids,tolerance,i,history);
                    result=comp__mix(now,history,(weight*total+0x80000000)>>32);
                }
            }
        }
        store64(dst+i*8,result);i=i+1;
    }
    return 1;
}
