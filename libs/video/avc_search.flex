// Motion estimation for progressive P partitions. All coordinates in the
// interface are pixels except the H.264 vectors, which are quarter samples.
import "avc_inter.flex";

// Each 16-bit lane holds 256 + d, so bit 8 selects max(d,0).
// Use |d| = 2*max(d,0) - d and reduce four adjacent-pair sums at once.
fn avce_me_pos4(v) {
    return v&(((v>>8)&0x0001000100010001)*255);
}
fn avce_me_sad8(a,b) {
    let m=0x00ff00ff00ff00ff;let h=0x0100010001000100;
    let even=((a&m)|h)-(b&m);let odd=(((a>>8)&m)|h)-((b>>8)&m);
    let pairs=2*(avce_me_pos4(even)+avce_me_pos4(odd)+h)-even-odd;
    return ((pairs*0x0001000100010001)>>48)&65535;
}
fn avce_me_sad(a,b,sa,sb,bw,bh,limit) {
    let total=0;
    while bh {
        total=total+avce_me_sad8(load64(a),load64(b));
        if bw==16 {total=total+avce_me_sad8(load64(a+8),load64(b+8));}
        if total>=limit {return total;}
        a=a+sa;b=b+sb;bh=bh-1;
    }
    return total;
}

// Scratch layout in bytes
// 0/8/16  best SAD, cost and packed vector
// 24..104 source block, reference frame, w, h, x, y, bw, bh, MVP x/y, lambda
// 256     local grid, reused for 1024-byte integer, H, V and diagonal planes
// 4352    unrounded horizontal sums in 64-byte rows
// 5888    edge block or decoder's single-candidate workspace
fn avce_me_lambda(qp) {
    // Round 2^((QP-12)/6) to a whole SAD unit, with a minimum of one.
    let scale=(0xe4cbb5a18f80>>(8*(qp%6)))&255;
    let v=((scale<<(qp/6))+256)>>9;
    if !v {return 1;}return v;
}
fn avce_me_bits(d) {
    // Both signs of a nonzero MVD have the same Exp-Golomb length.
    if d<0 {d= -d;}
    return 1+2*word_high_bit(2*d+1);
}
fn avce_me_rate(s,dx,dy) {
    let bits=avce_me_bits(dx-load64(s+88))+avce_me_bits(dy-load64(s+96));
    return bits*load64(s+104);
}
fn avce_me_keep(s,dx,dy,sad,rate) {
    if sad+rate<load64(s+8) {
        store64(s,sad);store64(s+8,sad+rate);store64(s+16,avc_mv_xy(dx,dy));
    }
    return 0;
}

// Replicate a rectangular patch, including displacements that put the
// entire partition off one side of the picture.
fn avce_me_edge(dst,ref,w,h,x,y,stride,bw,bh) {
    let left=0;if x<0 {left=vid_min(-x,bw);}
    let end=bw;if x+bw>w {end=w-x;if end<0 {end=0;}}
    while bh {
        let p=ref+w*avc_mc_edge(y,h);
        if left {bytes_fill(dst,load8(p),left);}
        if left<end {bytes_copy(dst+left,p+x+left,end-left);}
        if end<bw {bytes_fill(dst+end,load8(p+w-1),bw-end);}
        dst=dst+stride;y=y+1;bh=bh-1;
    }
    return 0;
}
fn avce_me_integer(s,dx,dy) {
    if dx< -64 || dx>64 || dy< -32 || dy>32 {return 0;}
    let rate=avce_me_rate(s,4*dx,4*dy);let limit=load64(s+8)-rate;
    if limit<=0 {return 0;}
    let w=load64(s+40);let h=load64(s+48);
    let x=load64(s+56)+dx;let y=load64(s+64)+dy;
    let bw=load64(s+72);let bh=load64(s+80);
    let b=load64(s+32)+y*w+x;let stride=w;
    if x<0 || y<0 || x+bw>w || y+bh>h {
        b=s+5888;stride=bw;
        avce_me_edge(b,load64(s+32),w,h,x,y,bw,bw,bh);
    }
    let sad=avce_me_sad(load64(s+24),b,w,stride,bw,bh,limit);
    return avce_me_keep(s,4*dx,4*dy,sad,rate);
}

// Screen a grid with two separated eight-sample strips. The two best
// displacements still have to win on the entire block. Extend a local
// search window once if it straddles the picture boundary (at most 24x24).
// The wide, coarse grid only visits blocks entirely inside the picture.
fn avce_me_grid(s,cx,cy,rx,ry,step) {
    let x=load64(s+56);let y=load64(s+64);let w=load64(s+40);
    let bw=load64(s+72);let bh=load64(s+80);
    let x0=cx-rx;let x1=cx+rx;let y0=cy-ry;let y1=cy+ry;
    if x0< -64 {x0= -64;}if x1>64 {x1=64;}
    if y0< -32 {y0= -32;}if y1>32 {y1=32;}
    let h=load64(s+48);
    let offset=(bh>>2)*w;let gap=(bh>>1)*w+bw-8;
    let a=load64(s+24)+offset;let a0=load64(a);let a1=load64(a+gap);
    let ref=load64(s+32)+y*w+x+offset;
    if step==1 && (x+x0<0 || y+y0<0 || x+x1+bw>w || y+y1+bh>h) {
        let stride=bw+x1-x0;
        avce_me_edge(s+256,load64(s+32),w,h,x+x0,y+y0,stride,stride,bh+y1-y0);
        w=stride;ref=s+256+((bh>>2)-y0)*w-x0;gap=(bh>>1)*w+bw-8;
    }else {
        while x0< -x {x0=x0+step;}while y0< -y {y0=y0+step;}
        x1=vid_min(x1,w-x-bw);y1=vid_min(y1,h-y-bh);
    }
    let px=load64(s+88);let py=load64(s+96);let scale=load64(s+104)*16;
    let best=2147483647;let bx=0;let by=0;let dy=y0;
    let next=2147483647;let nx=0;let ny=0;
    while dy<=y1 {
        let row=ref+dy*w;let yr=avce_me_bits(4*dy-py);let dx=x0;
        while dx<=x1 {
            let t=avce_me_sad8(a0,load64(row+dx))+avce_me_sad8(a1,load64(row+gap+dx));
            // Scale the 16-sample estimate to the partition area.
            let cost=t*bw*bh+(yr+avce_me_bits(4*dx-px))*scale;
            if cost<best {
                next=best;nx=bx;ny=by;best=cost;bx=dx;by=dy;
            }else if cost<next {next=cost;nx=dx;ny=dy;}
            dx=dx+step;
        }
        dy=dy+step;
    }
    if best<2147483647 {avce_me_integer(s,bx,by);}
    if next<2147483647 && load64(s)>bw*bh {avce_me_integer(s,nx,ny);}
    return 0;
}

// For a poor initial match, also look between the coarse grid points.
// Compare three spaced samples at eight displacements per word. A large
// mismatch on a high-contrast macroblock merits a looser comparison for
// fractional pans. Rank hits on two vertically averaged strips and cap
// their count in repetitive areas.
fn avce_me_sweep(s) {
    let w=load64(s+40);let h=load64(s+48);let x=load64(s+56);let y=load64(s+64);
    let bw=load64(s+72);let bh=load64(s+80);let offset=(bh>>2)*w;let gap=(bh>>1)*w+bw-8;
    let x0= -vid_min(x,64);let x1=vid_min(w-x-bw,64);
    let y0= -vid_min(y,32);let y1=vid_min(h-y-bh,32);
    let a=load64(s+24)+offset;let b=load64(s+32)+(y+y0)*w+x+offset;
    let ones=0x0101010101010101;let high=0x8080808080808080;
    let u=load8(a)*ones;let v=load8(a+gap)*ones;let z=load8(a+(gap>>1))*ones;
    let mask=0xfcfcfcfcfcfcfcfc;let n=24;
    if bw*bh==256 && load64(s)>24*bw*bh && avce_me_sad8(load64(a),load64(a+gap))>280 {
        mask=0xc0c0c0c0c0c0c0c0;n=192;
    }
    let a0=avc_mc_average(load64(a),load64(a+w));
    let a1=avc_mc_average(load64(a+gap),load64(a+gap+w));
    let best=2147483647;let dy=y0;
    while dy<=y1 && n>0 {
        let dx=x0;
        while dx<=x1 && n>0 {
            let p=b+dx;
            let d=((load64(p)^u)|(load64(p+gap)^v)|(load64(p+(gap>>1))^z))&mask;
            let hits=(d-ones)&(~d)&high;
            while hits && n {
                let bit=word_high_bit(hits);let i=dx+(bit>>3);
                if i<=x1 {
                    let q=b+i;
                    let t=avce_me_sad8(a0,avc_mc_average(load64(q),load64(q+w)))
                         +avce_me_sad8(a1,avc_mc_average(load64(q+gap),load64(q+gap+w)));
                    if t<best {
                        best=t;avce_me_integer(s,i,dy);
                        if !load64(s) {return 0;}
                    }
                    n=n-1;
                }
                hits=hits^(1<<bit);
            }
            dx=dx+8;
        }
        b=b+w;dy=dy+1;
    }
    return 0;
}
fn avce_me_diamond(s,step,n) {
    while n {
        let v=load64(s+16);let x=(avc_mv_dx(v)+2)>>2;let y=(avc_mv_dy(v)+2)>>2;
        avce_me_integer(s,x-step,y);avce_me_integer(s,x+step,y);
        avce_me_integer(s,x,y-step);avce_me_integer(s,x,y+step);
        if v==load64(s+16) || !load64(s) {return 0;}
        n=n-1;
    }
    return 0;
}

// Four 16-bit lanes suffice for an unrounded horizontal six-tap sum
// biased by 8192. After rounding, bits 13..14 select 0, sample or 255.
fn avce_me_tap4(a,b,c,d,e,f) {
    let m=0x00ff00ff00ff00ff;
    return (a&m)+(f&m)+20*((c&m)+(d&m))-5*((b&m)+(e&m))+0x2000200020002000;
}
fn avce_me_clip4(v) {
    let one=0x0001000100010001;v=v+0x0010001000100010;
    return ((v>>5)&(((v>>13)&one)*255))|(((v>>14)&one)*255);
}
fn avce_me_axis(p,step,raw) {
    let a=load64(p-2*step);let b=load64(p-step);let c=load64(p);
    let d=load64(p+step);let e=load64(p+2*step);let f=load64(p+3*step);
    let u=avce_me_tap4(a,b,c,d,e,f);
    let v=avce_me_tap4(a>>8,b>>8,c>>8,d>>8,e>>8,f>>8);
    if raw {store64(raw,u);store64(raw+8,v);}
    return avce_me_clip4(u)|(avce_me_clip4(v)<<8);
}
// A diagonal sum needs 20 bits. Filter the low nibbles separately and
// add their carry before the final shift. No first-pass rounding or
// clipping. The bias is now 8192*32, still 256 in output sample units.
fn avce_me_diag4(p) {
    let a=load64(p)+load64(p+320);let b=load64(p+64)+load64(p+256);
    let c=load64(p+128)+load64(p+192);let one=0x0001000100010001;
    let m=0x000f000f000f000f;let upper=0x0fff0fff0fff0fff;
    let low=(a&m)-5*(b&m)+20*(c&m)+512*one;
    let v=((a>>4)&upper)-5*((b>>4)&upper)+20*((c>>4)&upper)+((low>>4)&(63*one));
    return ((v>>6)&(((v>>14)&one)*255))|(((v>>15)&one)*255);
}

// Reuse all overlaps between the eight half positions and the quarter
// positions around the best half. The four planes have a common 32-byte
// stride. Three extra integer samples on each side supply the filter halo.
fn avce_me_planes(s,dx,dy) {
    let w=load64(s+40);let h=load64(s+48);let bw=load64(s+72);let bh=load64(s+80);
    let x=load64(s+56)+dx-3;let y=load64(s+64)+dy-3;
    let tile=s+256;let raw=s+4352;let row=0;
    if x<0 || y<0 || x+bw+6>w || y+bh+6>h {
        avce_me_edge(tile,load64(s+32),w,h,x,y,32,bw+6,bh+6);
    }else {
        let p=load64(s+32)+y*w+x;
        while row<bh+6 {
            let q=tile+32*row;
            store64(q,load64(p));if bw==16 {store64(q+8,load64(p+8));}
            store64(q+bw-2,load64(p+bw-2));
            p=p+w;row=row+1;
        }
    }
    row=0;
    while row<bh+6 {
        let col=0;
        while col<bw {
            let p=tile+row*32+col+2;let q=raw+row*64+2*col;
            store64(p+1024,avce_me_axis(p,1,q));
            col=col+8;
        }
        // The shifted half positions need one more horizontal sample
        // per row. Keep its scalar sum unbiased for the diagonal pass.
        let p=tile+row*32+bw+2;let v=avc_mc_tap(p,1);
        store64(raw+row*64+2*bw,v);store8(p+1024,avc_mc_clip((v+16)>>5));
        row=row+1;
    }
    row=0;
    while row<=bh {
        let col=0;
        while col<bw {
            let p=tile+row*32+col+66;let q=raw+row*64+2*col;
            store64(p+2048,avce_me_axis(p,32,0));
            store64(p+3072,avce_me_diag4(q)|(avce_me_diag4(q+8)<<8));
            col=col+8;
        }
        let p=tile+row*32+bw+66;let q=raw+row*64+2*bw;
        store8(p+2048,avc_mc_half(p,32));store8(p+2049,avc_mc_half(p+1,32));
        let v=load64(q)+load64(q+320)-5*(load64(q+64)+load64(q+256))+20*(load64(q+128)+load64(q+192));
        store8(p+3072,avc_mc_clip((v+512)>>10));
        row=row+1;
    }
    return tile+99;
}
fn avce_me_avg_sad(a,b,c,w,bw,bh,limit) {
    let total=0;
    while bh {
        total=total+avce_me_sad8(load64(a),avc_mc_average(load64(b),load64(c)));
        if bw==16 {
            total=total+avce_me_sad8(load64(a+8),avc_mc_average(load64(b+8),load64(c+8)));
        }
        if total>=limit {return total;}
        a=a+w;b=b+32;c=c+32;bh=bh-1;
    }
    return total;
}
fn avce_me_phase(s,tile,x,y,fx,fy) {
    let dx=x+fx;let dy=y+fy;
    if dx< -256 || dx>256 || dy< -128 || dy>128 {return 0;}
    let rate=avce_me_rate(s,dx,dy);let limit=load64(s+8)-rate;
    if limit<=0 {return 0;}
    let p=tile+(fy>>2)*32+(fx>>2);let u=fx&3;let v=fy&3;
    // Both phases odd means average horizontal and vertical half samples.
    // A single odd phase averages adjacent positions on the half grid.
    let b=p+(u>>1)*1024+(v>>1)*2048;let c=0;
    if u&v&1 {
        b=p+1024+(v>>1)*32;c=p+2048+(u>>1);
    }else if u&1 {
        c=b+1024;if u==3 {c=b-1024+1;}
    }else if v&1 {
        c=b+2048;if v==3 {c=b-2048+32;}
    }
    let a=load64(s+24);let w=load64(s+40);let bw=load64(s+72);let bh=load64(s+80);
    let sad=0;
    if c {sad=avce_me_avg_sad(a,b,c,w,bw,bh,limit);}
    else {sad=avce_me_sad(a,b,w,32,bw,bh,limit);}
    return avce_me_keep(s,dx,dy,sad,rate);
}
fn avce_me_ring(s,tile,x,y,step) {
    let u0=0;let v0=0;
    if step==1 {
        let v=load64(s+16);u0=avc_mv_dx(v)-x;v0=avc_mv_dy(v)-y;
    }
    let j= -step;
    while j<=step {
        let i= -step;
        while i<=step {
            if i || j {avce_me_phase(s,tile,x,y,u0+i,v0+j);}
            i=i+step;
        }
        j=j+step;
    }
    return 0;
}

// A fractional predictor need not be adjacent to the winning integer.
// Score remote seeds directly, stopping at a losing 4x4 block.
fn avce_me_seed(s,tile,x,y,dx,dy) {
    if !((dx|dy)&3) || avc_mv_xy(dx,dy)==load64(s+16) {return 0;}
    if tile && dx>=x-3 && dx<=x+3 && dy>=y-3 && dy<=y+3 {
        return avce_me_phase(s,tile,x,y,dx-x,dy-y);
    }
    let rate=avce_me_rate(s,dx,dy);let limit=load64(s+8)-rate;
    let w=load64(s+40);let h=load64(s+48);let buf=s+5888;
    let qx=4*load64(s+56)+dx;let qy=4*load64(s+64)+dy;
    let sad=0;let j=0;
    while j<load64(s+80) {
        let i=0;
        while i<load64(s+72) {
            if sad>=limit {return 0;}
            avc_mc_luma_block(buf,load64(s+32),w,h,qx+4*i,qy+4*j);
            let a=load64(s+24)+j*w+i;
            sad=sad+avce_me_sad8(bytes_load32(a)|(bytes_load32(a+w)<<32),load64(buf))
                   +avce_me_sad8(bytes_load32(a+2*w)|(bytes_load32(a+3*w)<<32),load64(buf+8));
            i=i+4;
        }
        j=j+4;
    }
    return avce_me_keep(s,dx,dy,sad,rate);
}
fn avce_me_bound(v,r) {if v< -r {return -r;}if v>r {return r;}return v;}

// src/ref are full coded luma surfaces, w is their stride, and the source
// partition (each dimension 8 or 16) lies within the picture. The caller
// supplies 8192 private bytes. Return just avc_mv_xy and leave the exact
// full-block SAD at scratch+0 and SAD + lambda * MVD bits at scratch+8.
fn avce_search(src,ref,w,h,x,y,bw,bh,pred,skip,qp,scratch) {
    let s=scratch;let area=bw*bh;let lambda=avce_me_lambda(qp);
    store64(s+8,2147483647);store64(s+24,src+y*w+x);store64(s+32,ref);
    store64(s+40,w);store64(s+48,h);store64(s+56,x);store64(s+64,y);
    store64(s+72,bw);store64(s+80,bh);
    store64(s+88,avc_mv_dx(pred));store64(s+96,avc_mv_dy(pred));store64(s+104,lambda);
    let px=avce_me_bound(avc_mv_dx(pred),256);let py=avce_me_bound(avc_mv_dy(pred),128);
    let sx=avce_me_bound(avc_mv_dx(skip),256);let sy=avce_me_bound(avc_mv_dy(skip),128);
    let ix=(px+2)>>2;let iy=(py+2)>>2;let jx=(sx+2)>>2;let jy=(sy+2)>>2;
    avce_me_integer(s,ix,iy);
    if load64(s+8)<=2*lambda {return load64(s+16);}
    if ix!=jx || iy!=jy {avce_me_integer(s,jx,jy);}
    if (ix || iy) && (jx || jy) {avce_me_integer(s,0,0);}
    // Test a fractional predictor before opening a large search on
    // fine texture, where rounding it can introduce a large error.
    let early=((px|py)&3) && load64(s)>area*9;
    if early {
        avce_me_seed(s,0,0,0,px,py);
        if load64(s+8)<=2*lambda {return load64(s+16);}
    }
    // Split partitions get a smaller local search before escalating.
    // All shapes can reach the same range if the match is poor enough.
    let local=area*6;let wide=area*16;let sweep=area*32;
    if area==256 {local=area*3;wide=area*9;sweep=wide;}
    if load64(s)>local {
        if ix || iy {avce_me_grid(s,ix,iy,2,2,1);}
        if (jx || jy) && (ix!=jx || iy!=jy) {avce_me_grid(s,jx,jy,2,2,1);}
        if area==256 || load64(s)>wide {avce_me_grid(s,0,0,4,4,1);}
        else if !ix && !iy {avce_me_grid(s,0,0,2,2,1);}
        if load64(s)>sweep {avce_me_sweep(s);}
        if load64(s)>wide {
            avce_me_grid(s,0,0,64,32,8);
            avce_me_diamond(s,4,3);
        }
        if load64(s)>area*4 {avce_me_diamond(s,2,4);}
    }
    if load64(s)>area {avce_me_diamond(s,1,6);}
    let v=load64(s+16);let dx=(avc_mv_dx(v)+2)&-4;let dy=(avc_mv_dy(v)+2)&-4;
    // At most one SAD unit per pixel can trigger this shortcut. Even
    // then both fractional seeds still compete at full precision.
    let tile=0;
    if load64(s)>((area*vid_min(lambda,8))>>3) {
        tile=avce_me_planes(s,dx>>2,dy>>2);
        avce_me_ring(s,tile,dx,dy,2);
        avce_me_ring(s,tile,dx,dy,1);
    }
    if !early {avce_me_seed(s,tile,dx,dy,px,py);}
    if sx!=px || sy!=py {avce_me_seed(s,tile,dx,dy,sx,sy);}
    return load64(s+16);
}
