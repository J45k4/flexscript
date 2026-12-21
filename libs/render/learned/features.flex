// Shared by the CPU trainer and the native RDNA feature kernel.
// Each row holds 4 packed linear RGB candidates and 20 Q12 features + 1.
fn ld_feature_bytes() {return 21*8;}
fn ld_row_bytes() {return 32+ld_feature_bytes();}
fn ld_abs(x) {if x<0 {return -x;}return x;}
fn ld_signed(x) {return ((x&65535)^32768)-32768;}
fn ld_luma(c) {return ((c&65535)+2*((c>>16)&65535)+(c>>32)+2)>>2;}
fn ld_tone(y) {return (y<<12)/(y+2048);}
fn ld_distance(a,b) {
    return ld_abs((a&65535)-(b&65535))+ld_abs(((a>>16)&65535)-((b>>16)&65535))+ld_abs((a>>32)-(b>>32));
}
fn ld_contrast(a,b) {
    let v=ld_distance(a,b);
    return (v<<12)/(v+1536+ld_luma(a)+ld_luma(b));
}
fn ld_normal_distance(a,b) {
    return ld_abs(ld_signed(a)-ld_signed(b))+ld_abs(ld_signed(a>>16)-ld_signed(b>>16))+ld_abs(ld_signed(a>>32)-ld_signed(b>>32));
}
fn ld_mean(r,g,b,n) {
    return ((r+(n>>1))/n)|(((g+(n>>1))/n)<<16)|(((b+(n>>1))/n)<<32);
}
fn ld_guide_distance(q,stride,depth,normal,albedo,id) {
    if load64(q+3*stride)!=id {return -1;}
    let d=load64(q);
    if !d || ld_abs(depth-d)>64+(depth>>3) {return -1;}
    let delta=ld_normal_distance(normal,load64(q+stride));
    if delta>8192 || ld_distance(albedo,load64(q+2*stride))>=1100 {return -1;}
    return delta;
}

// AOV rejection prevents a fitted kernel from averaging across objects.
// The first spatial moment distinguishes a coherent gradient from high
// variance without a preferred direction. Off-centre supports are recentered.
fn ld_features(row,input,guides,width,height,i) {
    let stride=width*height*8;
    let p=guides+i*8;let c=load64(input+i*8);
    store64(row,c);
    if !load64(p) {
        store64(row+8,c);store64(row+16,c);store64(row+24,c);
        return 0;
    }
    let depth=load64(p);let normal=load64(p+stride);
    let albedo=load64(p+2*stride);let id=load64(p+3*stride);
    let cx=i%width;let cy=i/width;
    let r1=0;let g1=0;let b1=0;let n1=0;
    let r2=0;let g2=0;let b2=0;let n2=0;
    let rw=0;let gw=0;let bw=0;let nw=0;
    let weight1=0;let weightw=0;
    let low=65535;let high=0;let outside=0;
    let sum=0;let square=0;let normals=0;let peak=0;let neighbor=0;
    let sx=0;let sy=0;let mx=0;let my=0;
    let y=cy-6;if y<0 {y=0;}
    while y<=cy+6 && y<height {
        let x=cx-6;if x<0 {x=0;}
        while x<=cx+6 && x<width {
            let at=(x+y*width)*8;let q=guides+at;
            let dx=ld_abs(x-cx);let dy=ld_abs(y-cy);
            let near=dx<=1 && dy<=1;
            let delta=ld_guide_distance(q,stride,depth,normal,albedo,id);
            if delta>=0 {
                let rgb=load64(input+at);
                let r=rgb&65535;let g=(rgb>>16)&65535;let b=rgb>>32;
                let l=ld_luma(rgb);
                if near {
                    let t=(2-dx)*(2-dy)*229376/(1792+ld_distance(c,rgb));
                    r1=r1+r*t;g1=g1+g*t;b1=b1+b*t;n1=n1+1;weight1=weight1+t;
                    if dx+dy {neighbor=neighbor+l;}
                }
                if dx<=2 && dy<=2 {
                    r2=r2+r;g2=g2+g;b2=b2+b;n2=n2+1;
                    if l<low {low=l;}if l>high {high=l;}
                }
                let tent=(7-dx)*(7-dy);
                rw=rw+r*tent;gw=gw+g*tent;bw=bw+b*tent;nw=nw+1;weightw=weightw+tent;
                if l>peak {peak=l;}
                square=square+l*l;sum=sum+l;
                mx=mx+(x-cx)*l;my=my+(y-cy)*l;sx=sx+x-cx;sy=sy+y-cy;
                normals=normals+delta;
            }else if near {
                let d=ld_contrast(c,load64(input+at));if d>outside {outside=d;}
            }
            x=x+1;
        }
        y=y+1;
    }
    // A hit always admits its own sample, including at a one-pixel image edge.
    let a=ld_mean(r1,g1,b1,weight1);let b=ld_mean(r2,g2,b2,n2);let d=ld_mean(rw,gw,bw,weightw);
    store64(row+8,a);store64(row+16,b);store64(row+24,d);
    store64(row+32,ld_tone(ld_luma(c)));store64(row+40,ld_tone(ld_luma(a)));
    store64(row+48,ld_tone(ld_luma(b)));store64(row+56,ld_tone(ld_luma(d)));
    store64(row+64,ld_tone(low));store64(row+72,ld_tone(high));
    store64(row+80,ld_contrast(c,a));store64(row+88,ld_contrast(a,b));
    store64(row+96,ld_contrast(b,d));store64(row+104,ld_contrast(c,d));
    let variance=square*nw-sum*sum;let scale=sum+512*nw;
    store64(row+112,(variance<<12)/(variance+scale*scale));
    let slope=ld_abs(mx*nw-sx*sum)+ld_abs(my*nw-sy*sum);
    store64(row+120,(slope<<12)/(slope+scale*nw));
    store64(row+128,n1*4096/9);store64(row+136,nw*4096/169);
    store64(row+144,normals*4096/(8192*nw));store64(row+152,outside);
    // A compact bright reflection has support among adjacent pixels.
    // A single hot path usually does not.
    store64(row+160,(neighbor<<12)/(neighbor+1536*n1));
    store64(row+168,(peak*nw<<12)/(peak*nw+scale*4));
    store64(row+176,ld_tone(ld_luma(albedo)));
    store64(row+184,ld_tone(ld_luma(c)>>3));
    store64(row+192,4096);return 1;
}
