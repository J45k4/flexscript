// H.265 residual_coding and inverse transforms for Main and Main 10, 4:2:0.
// One decoder's scratch holds two 32x32 word arrays at 0 and 8192, group
// flags at 16384, positions and levels at 16448, scans at 16896 and the
// inverse transform constants at 18432. Only the last two tables persist.

// For each group grid size and scan direction, keep scan-to-raster and
// raster-to-scan maps. Coefficients within a group use the same 4x4 maps.
fn hevc_res_init(scans,weights) {
    let n=1;
    while n<=8 {
        let d=0;let i=0;
        while d<2*n-1 {
            let x=0;
            while x<n {
                let y=d-x;
                if y>=0 && y<n {
                    let diag=y*n+x;let vert=(i%n)*n+i/n;
                    store8(scans+i,diag);store8(scans+64+diag,i);
                    store8(scans+128+i,i);store8(scans+192+i,i);
                    store8(scans+256+i,vert);store8(scans+320+vert,i);
                    i=i+1;
                }
                x=x+1;
            }
            d=d+1;
        }
        n=n*2;scans=scans+384;
    }

    // The odd-frequency rows of the 8, 16 and 32 point transforms are
    // antisymmetric. Expand their left halves from the integer cosine
    // magnitudes at multiples of pi/64.
    let cosine="00 90 90 90 89 88 87 85 83 82 80 78 75 73 70 67 64 61 57 54 50 46 43 38 36 31 25 22 18 13 09 04";
    let half=4;
    while half<=16 {
        let row=weights+8*half*half;let k=0;
        while k<half {
            let j=0;
            while j<half {
                let angle=((2*k+1)*(2*j+1)*(16/half))&127;
                if angle>64 {angle=128-angle;}
                let sign=1;
                if angle>32 {angle=64-angle;sign=-1;}
                let digit=cosine+3*angle;
                let v=10*(load8(digit)-48)+load8(digit+1)-48;
                store64(row+j*8,sign*v);j=j+1;
            }
            k=k+1;row=row+8*half;
        }
        half=half*2;
    }
    store64(weights,1);return 1;
}

fn hevc_res_prefix(b,base,lg,chroma) {
    let offset=3*(lg-2)+((lg-1)>>2);let shift=(lg+1)>>2;
    if chroma {offset=15;shift=lg-2;}
    let i=0;
    while i<2*lg-1 && hevc_bin(b,base+offset+(i>>shift)) {i=i+1;}
    return i;
}
fn hevc_res_coord(b,prefix) {
    if prefix<4 {return prefix;}
    let n=(prefix>>1)-1;
    return ((2+(prefix&1))<<n)+hevc_bypass_n(b,n);
}

// Gather nonzero positions in reverse scan order. Group zero can be empty.
// In every other coded group the last remaining flag is inferred if needed.
fn hevc_res_positions(b,scan,list,lg,chroma,directional,neighbors,group,last,start) {
    let dc=89+27*chroma;let base=dc;
    // Context increments indexed by local raster position. The low bit
    // of neighbors denotes the right group, the high bit the one below.
    let map="2110110010000000222211110000000021002100210021002222222222222222"+16*neighbors;
    if lg==2 {map="0145234566887788";}
    else if chroma {
        base=base+9;if lg>3 {base=base+3;}
    }else {
        base=base+21;
        if lg==3 {base=dc+9+6*directional;}
        if group {base=base+3;}
    }
    let count=0;
    if group==last {store8(list,start);start=start-1;count=1;}
    while start>=0 {
        let ctx=base+load8(map+load8(scan+start))-48;
        if !group && !start {ctx=dc;}
        if (group && !start && !count) || hevc_bin(b,ctx) {
            store8(list+count,start);count=count+1;
        }
        start=start-1;
    }
    return count;
}

// Truncated Rice followed by an exponential extension after three ones.
// More than 17-rice ones cannot represent a signed 16-bit coefficient.
fn hevc_res_remaining(b,rice) {
    let prefix=0;
    while hevc_bypass(b) {
        prefix=prefix+1;if prefix+rice>17 {return -1;}
    }
    let bits=rice;let value=prefix<<rice;
    if prefix>=3 {bits=rice+prefix-3;value=(1<<bits)+(2<<rice);}
    if bits {value=value+hevc_bypass_n(b,bits);}
    return value;
}

// Decode one nonempty coefficient group. The final greater1 context is
// carried to the next nonempty group. A negative result indicates failure.
fn hevc_res_levels(b,block,stride,scan,list,count,set,hide,scale,shift,packed) {
    let levels=list+16;let first=-1;let ctx=1;let i=0;
    while i<count && i<8 {
        let gt=hevc_bin(b,131+4*set+ctx);
        store8(levels+i,1+gt);
        if gt {
            if first<0 {first=i;}
            ctx=0;
        }else if ctx && ctx<3 {ctx=ctx+1;}
        i=i+1;
    }
    if first>=0 {store8(levels+first,2+hevc_bin(b,155+set));}
    let hidden=hide && load8(list)-load8(list+count-1)>3;
    let signs=hevc_bypass_n(b,count-hidden)<<hidden;
    let sum=0;let rice=0;
    i=0;
    while i<count {
        let v=1;
        if i<8 {v=load8(levels+i);}
        if i>=8 || v==3 || (v==2 && i!=first) {
            let extra=hevc_res_remaining(b,rice);
            if extra<0 {return -1;}
            v=v+extra;
            if rice<4 && v>(3<<rice) {rice=rice+1;}
        }
        sum=sum+v;
        let negative=(signs>>(count-1-i))&1;
        if hidden && i==count-1 {negative=sum&1;}
        if negative {v=-v;}
        if v< -32768 || v>32767 || hevc_error(b) {return -1;}
        // A flat scaling matrix contributes a factor of 16, folded into
        // shift. Zero scale denotes transquant bypass.
        if scale {v=hevc_clip((v*scale+(1<<(shift-1)))>>shift,-32768,32767);}
        let r=load8(scan+load8(list+i));let j=(r>>2)*stride+(r&3);
        if packed {hevc_put16(block+2*j,v);}else {store64(block+8*j,v);}
        i=i+1;
    }
    return ctx;
}

fn hevc_res_coeffs(b,p,lg,chroma,dir,hide,scale,shift,packed) {
    // Both prefixes precede either suffix. Vertical scan transposes the
    // last position as well as both levels of the scan.
    let px=hevc_res_prefix(b,49,lg,chroma);
    let py=hevc_res_prefix(b,67,lg,chroma);
    let x=hevc_res_coord(b,px);let y=hevc_res_coord(b,py);
    if hevc_error(b) {return 0;}
    if dir==2 {let swap=x;x=y;y=swap;}
    let n=1<<lg;let side=n>>2;
    let groups=p+16896+384*(lg-2)+128*dir;
    let scan=p+16896+384*2+128*dir;
    let last=load8(groups+64+(y>>2)*side+(x>>2));
    let start=load8(scan+64+4*(y&3)+(x&3));
    let flags=p+16384;let list=p+16448;
    bytes_fill(flags,0,side*side);
    let stride=n;
    if packed {stride=hevc_stride(b,chroma);}else {bytes_fill(p,0,8*n*n);}
    let ctx=1;let group=last;
    while group>=0 {
        let r=load8(groups+group);let gx=r&(side-1);let gy=r>>(lg-2);
        let neighbors=0;
        if gx+1<side {neighbors=load8(flags+r+1);}
        if gy+1<side {neighbors=neighbors+2*load8(flags+r+side);}
        if !group || group==last || hevc_bin(b,85+2*chroma+(neighbors!=0)) {
            store8(flags+r,1);
            let count=hevc_res_positions(b,scan,list,lg,chroma,dir!=0,neighbors,group,last,start);
            if count {
                let set=4*chroma+2*(!chroma && group!=0)+(ctx==0);
                let block=p+32*(gy*n+gx);
                if packed {block=packed+8*(gy*stride+gx);}
                ctx=hevc_res_levels(b,block,stride,scan,list,count,set,hide,scale,shift,packed);
                if ctx<0 {return 0;}
            }
        }
        if hevc_error(b) {return 0;}
        group=group-1;start=15;
    }
    return 1;
}

// One column of the inverse sine transform for 4x4 intra luma.
fn hevc_res_dst4(src,out) {
    let a=load64(src);let b=load64(src+32);
    let c=load64(src+64);let d=load64(src+96);
    store64(out,29*a+74*b+84*c+55*d);
    store64(out+8,55*a+74*b-29*c-84*d);
    store64(out+16,74*(a-c+d));
    store64(out+24,84*a-74*b+55*c-29*d);
    return 1;
}

// Begin with the four-point transform of the even-frequency terms.
// Doubling the length preserves the even part. Accumulate the odd part
// in reverse order in the upper half so the two can be combined in place.
fn hevc_res_dct(src,out,n,weights,last) {
    let step=2*n*n;
    let a=load64(src);let b=load64(src+step);
    let c=load64(src+2*step);let d=load64(src+3*step);
    let u=64*(a+c);let v=64*(a-c);
    let s=83*b+36*d;let t=36*b-83*d;
    store64(out,u+s);store64(out+8,v+t);
    store64(out+16,v-t);store64(out+24,u-s);
    let half=4;
    while half<n {
        step=step>>1;
        let width=8*half;let end=out+2*width-8;
        let row=weights+width*half;
        let j=0;
        while j<width {store64(end-j,0);j=j+8;}
        let k=step;
        while k<=last {
            let value=load64(src+k);
            if value {
                j=0;
                while j<width {
                    store64(end-j,load64(end-j)+value*load64(row+j));
                    j=j+8;
                }
            }
            row=row+width;k=k+2*step;
        }
        j=0;
        while j<width {
            let even=load64(out+j);let odd=load64(end-j);
            store64(out+j,even+odd);store64(end-j,even-odd);
            j=j+8;
        }
        half=half*2;
    }
    return 1;
}

// Write columns as rows so the second pass also operates on columns.
fn hevc_res_pass(src,out,n,sine,shift,weights) {
    let round=1<<(shift-1);let x=0;
    while x<n {
        // Sparse columns often have only their DC term. Its inverse
        // cosine transform is constant and cannot overflow either pass.
        let col=src+8*x;let last=(n-1)*8*n;let j=0;
        if !sine {while last && !load64(col+last) {last=last-8*n;}}
        if !last {
            let dc=(64*load64(col)+round)>>shift;
            while j<8*n {store64(out+j,dc);j=j+8;}
        }else {
            if sine {hevc_res_dst4(col,out);}
            else {hevc_res_dct(col,out,n,weights,last);}
            while j<8*n {
                let v=(load64(out+j)+round)>>shift;
                store64(out+j,hevc_clip(v,-32768,32767));j=j+8;
            }
        }
        out=out+8*n;x=x+1;
    }
    return 1;
}

// A deferred transform has the same signed 16-bit layout as an ordinary
// residual. Keep the samples in place, recording only the plane and root.
fn hevc_res_pack(dst,stride,p,n) {
    let row=0;
    while row<n {
        let col=0;
        while col<n {
            let pair=(load64(p)&65535)|(load64(p+8)<<16);
            bytes_store32(dst+2*col,pair);p=p+16;col=col+2;
        }
        dst=dst+2*stride;row=row+1;
    }
    return 1;
}
fn hevc_res_queue(b,c,x,y,lg) {
    let sub=c!=0;let jobs=hevc_transforms(b)+24*(lg-2);let i=load64(jobs);
    if lg>5-sub || ((x|y)&((1<<lg)-1)) || i>=load64(jobs+8) {return hevc_fail(b);}
    let m=hevc_meta(b,x<<sub,y<<sub)+4;
    let shift=2*c+sub;
    store8(m,load8(m)|((lg-1)<<shift));
    bytes_store32(load64(jobs+16)+4*i,x|(y<<14)|(c<<28));
    store64(jobs,i+1);return 1;
}
// An adjacent intra block can need a narrow strip before the device has
// the whole picture. Finish every intersecting transform exactly once and
// cancel it by clearing its plane's marker. Other planes share this root.
fn hevc_res_border(b,c,x,y,w,h) {
    let sub=c!=0;let shift=2*c+sub;let mask=7>>sub;
    let stride=hevc_stride(b,c);let p=hevc_res_scratch(b);
    let lg=2;
    while lg<=5-sub {
        let n=1<<lg;let v=y&-n;
        while v<y+h {
            let u=x&-n;
            while u<x+w {
                let m=hevc_meta(b,u<<sub,v<<sub);
                let flag=load8(m+4);
                if ((flag>>shift)&mask)==lg-1 && !(load8(m+2)&16) {
                    store8(m+4,flag-((lg-1)<<shift));
                    let dst=hevc_dst(b,c,u,v);let j=0;
                    while j<n {
                        let row=dst+2*stride*j;let i=0;
                        while i<n {
                            store64(p+8*(j*n+i),(hevc_get16(row+2*i)<<48)>>48);
                            i=i+1;
                        }
                        j=j+1;
                    }
                    hevc_res_pass(p,p+8192,n,0,7,p+18432);
                    hevc_res_pass(p+8192,p,n,0,20-hevc_depth(b),p+18432);
                    hevc_res_pack(dst,stride,p,n);
                }
                u=u+n;
            }
            v=v+n;
        }
        lg=lg+1;
    }
    return 1;
}
fn hevc_residual(b,c,x,y,lg,intra,mode,qp,bypass) {
    let depth=hevc_depth(b);let chroma=c!=0;
    if hevc_error(b) || lg<2 || lg>5 || c<0 || c>2 || (depth!=8 && depth!=10) {
        return hevc_fail(b);
    }
    let n=1<<lg;let stride=hevc_stride(b,c);
    if x<0 || x>stride-n || y<0 || y>(hevc_height(b)>>chroma)-n ||
        qp<0 || qp>51+6*(depth-8) {return hevc_fail(b);}
    let p=hevc_res_scratch(b);let weights=p+18432;
    if !load64(weights) {hevc_res_init(p+16896,weights);}
    let skip=0;
    if !bypass && lg==2 && hevc_skip_enabled(b) {skip=hevc_bin(b,47+chroma);}
    let dir=0;
    if intra && (lg==2 || (lg==3 && !chroma)) {
        if mode>=6 && mode<=14 {dir=2;}
        if mode>=22 && mode<=30 {dir=1;}
    }
    // Inverse quantization factors 40, 45, 51, 57, 64, 72 biased by 48.
    let scale=0;
    if !bypass {scale=(load8("X]cipx"+qp%6)-48)<<(qp/6);}
    let hide=hevc_hide_sign(b) && !bypass;
    // The deferred picture was cleared once at the start of the slice.
    // Scatter nonzero levels directly into its 16-bit transform surface.
    // Bypass coefficients are already residuals and need no device job.
    let packed=0;
    if !intra && !skip && hevc_deferred(b) && hevc_transforms(b) {packed=hevc_dst(b,c,x,y);}
    if !hevc_res_coeffs(b,p,lg,chroma,dir,hide,scale,depth+lg-9,packed) {return hevc_fail(b);}
    if packed {return bypass || hevc_res_queue(b,c,x,y,lg);}
    if !bypass {
        if skip {
            let shift=15-depth-lg;let i=0;
            while i<8*n*n {
                store64(p+i,(load64(p+i)+(1<<(shift-1)))>>shift);i=i+8;
            }
        }else {
            let sine=intra && !chroma && lg==2;
            hevc_res_pass(p,p+8192,n,sine,7,weights);
            hevc_res_pass(p+8192,p,n,sine,20-depth,weights);
        }
    }
    let dst=hevc_dst(b,c,x,y);let max=(1<<depth)-1;let row=0;
    // Both inverse-transform output and bypass coefficients fit signed
    // 16 bits. Uncoded inter TUs keep the slot's initial zero residual.
    if !intra && hevc_deferred(b) {
        return hevc_res_pack(dst,stride,p,n);
    }
    while row<n {
        let col=0;
        while col<n {
            let pixel=dst+2*col;
            hevc_put16(pixel,hevc_clip(hevc_get16(pixel)+load64(p),0,max));
            p=p+8;col=col+1;
        }
        dst=dst+2*stride;row=row+1;
    }
    return 1;
}
