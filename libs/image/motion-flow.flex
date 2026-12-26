import "core.flex";

// The 128-byte header stores w, h, grid spacing, columns, rows, cell count,
// cut, identical, global motion (tx, ty, scale delta, rotation), support,
// allocation size and exact-scroll flag. Two consecutive grids map A -> B
// and B -> A. Cells are (dx, dy) in Q8 pixels, patch SAD and confidence.
// No borrowed frame pointers. All allocations are zero-initialized.
fn im_motion_abs(x) {if x<0 {return -x;}return x;}
fn im_motion_min(x,y) {if x<y {return x;}return y;}
fn im_motion_max(x,y) {if x>y {return x;}return y;}
fn im_motion_clip(x,lo,hi) {if x<lo {return lo;}if x>hi {return hi;}return x;}
fn im_motion_round(x,d) {if x<0 {return -((-x+d/2)/d);}return (x+d/2)/d;}
fn im_motion_valid(w,h) {return w<=16384 && h<=16384 && im_valid(w,h);}
fn im_motion_size(i,w,h) {return i>0 && image_width(i)==w && image_height(i)==h;}
fn im_motion_image(i) {
    return im_image_valid(i) && image_width(i)<=16384 && image_height(i)<=16384;
}
fn im_motion_field(f,w,h) {
    if !im_motion_size(f,w,h) {return 0;}
    let step=load64(f+16);
    return (step==4 || step==8) && load64(f+24)==(w+step-1)/step &&
           load64(f+32)==(h+step-1)/step && load64(f+40)==load64(f+24)*load64(f+32);
}
fn im_motion_pair(c,a,b) {
    if !im_motion_image(a) || !im_motion_image(b) || !im_motion_size(b,image_width(a),image_height(a)) {
        return im_fail(c,"Motion requires matching images up to 16384 pixels per side");
    }
    return 1;
}
fn im_motion_grid(c,w,h,sparse,same) {
    let step=4;
    if w*h>262144 {step=8;}
    if sparse {while w*h>4096*step*step {step=step*2;}}
    let cols=(w+step-1)/step;let rows=(h+step-1)/step;
    let bytes=128;
    if !same {bytes=bytes+cols*rows*64;}
    let f=alloc(bytes);
    if f<=0 {return im_fail(c,"Cannot allocate motion grids");}
    store64(f,w);store64(f+8,h);store64(f+16,step);store64(f+24,cols);
    store64(f+32,rows);store64(f+40,cols*rows);store64(f+56,same);store64(f+104,bytes);
    return f;
}
fn image_flow_free(f) {if f>0 {syscall(11,f,load64(f+104),0,0,0,0);}return 0;}
fn image_flow_width(f) {if f<=0 {return 0;}return load64(f);}
fn image_flow_height(f) {if f<=0 {return 0;}return load64(f+8);}
fn image_flow_cut(f) {if f<=0 {return 0;}return load64(f+48);}
fn im_motion_grid_at(f,x,y) {
    let step=load64(f+16);
    return f+128+32*((y/step)*load64(f+24)+x/step);
}
fn im_motion_read(f,x,y,channel,reverse) {
    if f<=0 || x<0 || y<0 || x>=load64(f) || y>=load64(f+8) || load64(f+48) {return 0;}
    if load64(f+56) {return 255*(channel==24);}
    let step=load64(f+16);let cols=load64(f+24);
    x=im_motion_max(0,x-step/2);y=im_motion_max(0,y-step/2);
    let col=x/step;let row=y/step;
    let p=f+128+(row*cols+col+reverse*load64(f+40))*32+channel;
    let right=32*(col+1<cols);let down=cols*32*(row+1<load64(f+32));
    let fx=x%step;let fy=y%step;
    let value=((step-fx)*load64(p)+fx*load64(p+right))*(step-fy)
             +((step-fx)*load64(p+down)+fx*load64(p+down+right))*fy;
    if channel==24 {return (value+step*step/2)/(step*step);}
    return value*256/(step*step);
}
fn image_flow_dx(f,x,y) {return im_motion_read(f,x,y,0,0);}
fn image_flow_dy(f,x,y) {return im_motion_read(f,x,y,8,0);}
fn image_flow_confidence(f,x,y) {return im_motion_read(f,x,y,24,0);}
fn image_flow_reverse_dx(f,x,y) {return im_motion_read(f,x,y,0,1);}
fn image_flow_reverse_dy(f,x,y) {return im_motion_read(f,x,y,8,1);}
fn image_flow_reverse_confidence(f,x,y) {return im_motion_read(f,x,y,24,1);}

// Each level holds two byte planes padded by eight replicated pixels. This
// makes all patch, gradient and downsample reads valid even for a 1x1 image.
fn im_motion_level(c,w,h) {
    let stride=w+16;let bytes=stride*(h+16);
    let level=alloc(192+2*bytes);
    if level<=0 {return im_fail(c,"Cannot allocate motion pyramid");}
    let first=level+192+8*stride+8;
    store64(level,w);store64(level+8,h);store64(level+16,stride);
    store64(level+24,192+2*bytes);store64(level+32,first);store64(level+40,first+bytes);
    return level;
}
fn im_motion_release(level) {syscall(11,level,load64(level+24),0,0,0,0);return 0;}
fn im_motion_extend(p,w,h,stride) {
    let y=0;
    while y<h {
        let row=p+y*stride;
        store64(row-8,load8(row)*0x0101010101010101);
        store64(row+w,load8(row+w-1)*0x0101010101010101);
        y=y+1;
    }
    let top=p-8;let bottom=top+(h-1)*stride;let i=1;
    while i<=8 {
        bytes_copy(top-i*stride,top,stride);bytes_copy(bottom+i*stride,bottom,stride);
        i=i+1;
    }
    return 0;
}
// Normally use luma. In graphics, two saturated colours can have exactly
// the same luma. Sample visible temporal contrast and use a single colour
// channel when it reveals a change that luma almost completely cancels.
fn im_motion_channel(a,b) {
    let count=image_width(a)*image_height(a);let n=im_motion_min(count,2048);
    let red=0;let green=0;let blue=0;let luma=0;let i=0;
    while i<n {
        let pos=4*((2*i+1)*count/(2*n));
        let p=image_pixels(a)+pos;let q=image_pixels(b)+pos;
        let alpha=im_motion_min(load8(p+3),load8(q+3));
        let r=load8(p)-load8(q);let g=load8(p+1)-load8(q+1);let bdiff=load8(p+2)-load8(q+2);
        red=red+alpha*im_motion_abs(r);green=green+alpha*im_motion_abs(g);
        blue=blue+alpha*im_motion_abs(bdiff);
        luma=luma+alpha*im_motion_abs(77*r+150*g+29*bdiff);
        i=i+1;
    }
    let best=im_motion_max(red,im_motion_max(green,blue));
    if best*64<=luma {return -1;}
    if best==red {return 0;}
    if best==green {return 1;}
    return 2;
}
// An RGBA file can declare alpha while every pixel is opaque. Use the
// full luma range in that case, just as for the original decoder surface.
fn im_motion_translucent(image) {
    if !image_has_alpha(image) {return 0;}
    let p=image_pixels(image);let end=p+image_stride(image)*image_height(image);
    let mask=0xff000000ff000000;
    while p<=end-8 {
        if (load64(p)&mask)!=mask {return 1;}
        p=p+8;
    }
    return p<end && load8(p+3)!=255;
}
fn im_motion_luma(level,side,image,alpha,channel) {
    let w=load64(level);let h=load64(level+8);let stride=load64(level+16);
    let dest=load64(level+32+side*8);let src=image_pixels(image);let y=0;
    while y<h {
        let row=dest+y*stride;let end=row+w;
        while row<end {
            let v=0;
            if channel<0 {v=(77*load8(src)+150*load8(src+1)+29*load8(src+2)+128)>>8;}
            else {v=load8(src+channel);}
            // Put opaque black above transparent black. The RGB of a fully
            // transparent pixel has no influence on matching or scene cuts.
            if alpha {v=((3*v+255)*load8(src+3)+510)/1020;}
            store8(row,v);row=row+1;src=src+4;
        }
        y=y+1;
    }
    return im_motion_extend(dest,w,h,stride);
}
fn im_motion_half(src,dest,side) {
    let w=load64(dest);let h=load64(dest+8);let stride=load64(src+16);
    let p=load64(src+32+side*8);let q=load64(dest+32+side*8);let y=0;
    while y<h {
        let a=p+y*2*stride;let b=q+y*load64(dest+16);let end=b+w;
        while b<end {
            store8(b,(load8(a)+load8(a+1)+load8(a+stride)+load8(a+stride+1)+2)>>2);
            a=a+2;b=b+1;
        }
        y=y+1;
    }
    return im_motion_extend(q,w,h,load64(dest+16));
}

// Eight absolute differences per row. Separate even/odd bytes into 16-bit
// lanes. Bit 8 of 256+a-b selects the positive term in |d|=2*max(d,0)-d.
fn im_motion_sad(a,b,stride) {
    let sum=0;let end=a+8*stride;
    let mask=0x00ff00ff00ff00ff;let high=0x0100010001000100;let ones=0x0001000100010001;
    while a<end {
        let u=load64(a);let v=load64(b);
        if u!=v {
            let e=((u&mask)|high)-(v&mask);let o=(((u>>8)&mask)|high)-((v>>8)&mask);
            let pe=e&(((e>>8)&ones)*255);let po=o&(((o>>8)&ones)*255);
            sum=sum+2*(pe+po+high)-e-o;
        }
        a=a+stride;b=b+stride;
    }
    return ((sum*ones)>>48)&65535;
}

// Scratch at level+64 stores two patch pointers, stride, legal dx/dy
// intervals, prediction, winning displacement, regularized cost and raw SAD.
fn im_motion_probe(s,dx,dy) {
    if dx<load64(s+24) || dx>load64(s+32) || dy<load64(s+40) || dy>load64(s+48) {return 0;}
    let dist=im_motion_abs(dx-load64(s+56))+im_motion_abs(dy-load64(s+64));
    let penalty=im_motion_min(dist,12)*4;
    if penalty>=load64(s+88) {return 0;}
    let stride=load64(s+16);
    let sad=im_motion_sad(load64(s),load64(s+8)+dy*stride+dx,stride);
    if sad+penalty<load64(s+88) {
        store64(s+72,dx);store64(s+80,dy);store64(s+88,sad+penalty);store64(s+96,sad);
    }
    return 0;
}
fn im_motion_search(s,x,y,radius) {
    let x0=im_motion_max(x-radius,load64(s+24));let x1=im_motion_min(x+radius,load64(s+32));
    let dy=im_motion_max(y-radius,load64(s+40));let y1=im_motion_min(y+radius,load64(s+48));
    while dy<=y1 {
        let dx=x0;
        while dx<=x1 {
            im_motion_probe(s,dx,dy);
            dx=dx+1;
        }
        dy=dy+1;
    }
    return 0;
}
fn im_motion_seed(s,p,scale) {
    let dx=(load64(p)*scale+128)>>8;let dy=(load64(p+8)*scale+128)>>8;
    if dx!=load64(s+72) || dy!=load64(s+80) {im_motion_probe(s,dx,dy);}
    return 0;
}
fn im_motion_match(s,coarse,side,p,x,y,col,row,cols) {
    let pred=0;let dx=0;let dy=0;
    if coarse {
        pred=im_motion_grid_at(coarse,x>>1,y>>1)+side*32*load64(coarse+40);
        dx=im_motion_clip(load64(pred)>>7,load64(s+24),load64(s+32));
        dy=im_motion_clip(load64(pred+8)>>7,load64(s+40),load64(s+48));
    }
    store64(s+56,dx);store64(s+64,dy);store64(s+88,65536);
    im_motion_probe(s,dx,dy);
    if !load64(s+88) {return 0;}
    if !coarse {return im_motion_search(s,0,0,12);}

    // A one-pixel error at the fine level can be a completely unrelated
    // patch. Refine the coarse hypothesis before comparing other predictors.
    im_motion_search(s,dx,dy,1);
    if !load64(s+96) {return 0;}
    if dx || dy {im_motion_probe(s,0,0);}
    if col {im_motion_seed(s,p-32,1);}
    if row {im_motion_seed(s,p-cols*32,1);}
    if !load64(s+96) {return 0;}
    let step=load64(coarse+16);
    let px=(x>>1)/step;let py=(y>>1)/step;
    let sx=1;let sy=1;
    if x%(2*step)<step {sx= -1;}
    if y%(2*step)<step {sy= -1;}
    if px+sx>=0 && px+sx<load64(coarse+24) {im_motion_seed(s,pred+sx*32,2);}
    if py+sy>=0 && py+sy<load64(coarse+32) {im_motion_seed(s,pred+sy*32*load64(coarse+24),2);}
    if load64(s+96)>64 && (load64(s+72)!=dx || load64(s+80)!=dy) {
        im_motion_search(s,load64(s+72),load64(s+80),1);
    }
    if load64(s+96)>640 {
        // Extra reach near discontinuities and for small fast objects that
        // get averaged into the background at the top of the pyramid.
        let radius=2;
        if load64(coarse+40)<=256 {radius=6;}
        im_motion_search(s,load64(s+72),load64(s+80),radius);
    }
    return 0;
}

// A symmetric Lucas-Kanade update around the integer winner. Ridge terms
// keep the aperture problem well-conditioned on a single straight edge.
fn im_motion_fraction(p,a,b,stride) {
    let xx=256;let xy=0;let yy=256;let xt=0;let yt=0;
    let row=0;
    while row<8 {
        let x=0;
        while x<8 {
            let gx=load8(a+1)-load8(a-1)+load8(b+1)-load8(b-1);
            let gy=load8(a+stride)-load8(a-stride)+load8(b+stride)-load8(b-stride);
            let dt=load8(a)-load8(b);
            xx=xx+gx*gx;xy=xy+gx*gy;yy=yy+gy*gy;
            xt=xt+gx*dt;yt=yt+gy*dt;
            a=a+1;b=b+1;x=x+1;
        }
        a=a+stride-8;b=b+stride-8;row=row+1;
    }
    let det=xx*yy-xy*xy;
    let dx=im_motion_clip(im_motion_round(1024*(xt*yy-yt*xy),det),-160,160);
    let dy=im_motion_clip(im_motion_round(1024*(yt*xx-xt*xy),det),-160,160);
    store64(p,load64(p)+dx);store64(p+8,load64(p+8)+dy);
    return 0;
}
fn im_motion_direction(level,f,coarse,side,finest) {
    let w=load64(f);let h=load64(f+8);let step=load64(f+16);let cols=load64(f+24);
    let p=f+128+side*32*load64(f+40);
    let a=load64(level+32+side*8);let b=load64(level+40-side*8);let stride=load64(level+16);
    let s=level+64;store64(s+16,stride);
    let row=0;
    while row<load64(f+32) {
        let y=im_motion_min(h-1,row*step+step/2);
        store64(s+40,-y);store64(s+48,h-1-y);
        let col=0;
        while col<cols {
            let x=im_motion_min(w-1,col*step+step/2);let pos=(y-4)*stride+x-4;
            store64(s,a+pos);store64(s+8,b+pos);store64(s+24,-x);store64(s+32,w-1-x);
            im_motion_match(s,coarse,side,p,x,y,col,row,cols);
            let dx=load64(s+72);let dy=load64(s+80);let sad=load64(s+96);
            store64(p,dx*256);store64(p+8,dy*256);store64(p+16,sad);
            if finest {
                let src=a+pos;
                if sad>=32 && sad<3072 {im_motion_fraction(p,src,b+pos+dy*stride+dx,stride);}
            }
            p=p+32;col=col+1;
        }
        row=row+1;
    }
    return 0;
}
fn im_motion_pyramid(c,level,sparse,depth) {
    let w=load64(level);let h=load64(level+8);let coarse=0;
    if (w>40 || h>40) && depth<6 {
        let half=im_motion_level(c,(w+1)/2,(h+1)/2);
        if !half {return 0;}
        im_motion_half(level,half,0);im_motion_half(level,half,1);
        coarse=im_motion_pyramid(c,half,sparse,depth+1);
        im_motion_release(half);
        if !coarse {return 0;}
    }
    let f=im_motion_grid(c,w,h,sparse,0);
    if f {
        im_motion_direction(level,f,coarse,0,!depth);
        im_motion_direction(level,f,coarse,1,!depth);
    }
    image_flow_free(coarse);return f;
}
