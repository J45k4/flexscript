// Constrained directional enhancement filter, AV1 section 7.15.
// d+944 holds damping, index bits, an enable flag and eight strength
// records. One byte per 64x64 luma region holds its index or 255 (unset).
fn av1d_cdef_params(d) {
    if !load8(d+269) || av1d_no_filters(d) {return 1;}
    store8(d+944,3+av1d_bits(d,2));
    let bits=av1d_bits(d,2);store8(d+945,bits);
    let i=0;
    while i<(2<<bits) {
        let pri=av1d_bits(d,4);let sec=av1d_bits(d,2);if sec==3 {sec=4;}
        if pri || sec {store8(d+946,1);}
        store8(d+948+2*i,pri);store8(d+949+2*i,sec);i=i+1;
    }
    bytes_fill(d+229376,255,load64(d+208)>>12);
    return !av1d_error(d);
}
fn av1d_cdef_index(d,x,y) {return d+229376+(y>>6)*(load64(d+192)>>6)+(x>>6);}
fn av1d_read_cdef(d,b,x,y) {
    if load8(b+2) || av1d_no_filters(d) || !load8(d+269) {return 1;}
    let p=av1d_cdef_index(d,x,y);
    if load8(p)==255 {
        let idx=av1d_literal(d,load8(d+945));let j=0;
        while j<load8(b+1) {
            let i=0;
            while i<load8(b) {store8(av1d_cdef_index(d,x+i,y+j),idx);i=i+64;}
            j=j+64;
        }
    }
    return !av1d_error(d);
}
fn av1d_partial(p,i,v) {let q=p+8*i;store64(q,load64(q)+v);return 1;}
fn av1d_direction_cost(p,dir) {
    let count=15;
    if dir&1 {count=11;}else if dir&2 {count=8;}
    let cost=0;let j=0;
    while j<count {
        let v=load64(p+j*8);let length=8;
        if count==15 {length=vid_min(j+1,15-j);}
        else if count==11 {length=vid_min(8,2*vid_min(j+1,11-j));}
        cost=cost+v*v*(840/length);j=j+1;
    }
    return cost;
}
// Return the winning direction in the low three bits and the difference
// from the orthogonal direction in the remaining bits.
fn av1d_cdef_direction(d,src,stride) {
    let flat=load8(src)*0x0101010101010101;let i=0;
    while i<8 && load64(src+i*stride)==flat {i=i+1;}
    if i==8 {return 0;}
    let p=d+56320;bytes_fill(p,0,1024);i=0;
    while i<8 {
        let j=0;
        while j<8 {
            let v=load8(src+j)-128;
            av1d_partial(p,i+j,v);av1d_partial(p+128,i+(j>>1),v);
            av1d_partial(p+256,i,v);av1d_partial(p+384,3+i-(j>>1),v);
            av1d_partial(p+512,7+i-j,v);av1d_partial(p+640,3-(i>>1)+j,v);
            av1d_partial(p+768,j,v);av1d_partial(p+896,(i>>1)+j,v);j=j+1;
        }
        src=src+stride;i=i+1;
    }
    let dir=0;let best=0;i=0;
    while i<8 {
        let cost=av1d_direction_cost(p+128*i,i);store64(p+1024+8*i,cost);
        if cost>best {best=cost;dir=i;}i=i+1;
    }
    return dir+(((best-load64(p+1024+8*(dir^4)))>>10)<<3);
}
// Transform scratch is free once all tiles have decoded. Give each
// strength a 512-byte row indexed by signed sample difference, with 16
// added to each result. Chroma uses one less bit of damping than luma.
fn av1d_cdef_table(d,uv,t) {return d+8192+8192*uv+512*t+255;}
fn av1d_cdef_init(d) {
    let uv=0;
    while uv<2 {
        let t=1;
        while t<16 {
            let p=av1d_cdef_table(d,uv,t);
            let shift=av1d_max(0,load8(d+944)-uv-word_high_bit(t));let i=0;
            while i<256 {
                let v=av1d_clip(t-(i>>shift),0,i);
                store8(p+i,16+v);store8(p-i,16-v);i=i+1;
            }
            t=t+1;
        }
        uv=uv+1;
    }
    return 1;
}
fn av1d_cdef_taps(d,dir,pri,sec,uv,stride) {
    let p=d+57600;let index=0;
    while index<3 {
        let threshold=sec;if !index {threshold=pri;}
        let k=0;
        while threshold && k<2 {
            let offset=0;if index==1 {offset=-2;}else if index==2 {offset=2;}
            let i=((dir+offset)&7)+8*k;
            let dx=load8("3333322244444321"+i)-50;
            let dy=load8("1222333301234444"+i)-50;
            let weight=2-k;
            if !index {weight=4-2*k;if pri&1 {weight=3;}}
            store64(p,dx+stride*dy);store64(p+8,av1d_cdef_table(d,uv,threshold));
            store64(p+16,weight);store64(p+24,dx);store64(p+32,dy);
            p=p+40;k=k+1;
        }
        index=index+1;
    }
    return p;
}
// Each pair reads equal distances either side of the current pixel. The
// primary weights sum to 12, as do the secondary weights. Either alone
// is a convex combination after division by 16 and cannot overshoot.
fn av1d_cdef_inner(src,dst,stride,size,first,end) {
    let clamp=end-first==240;let bias=192*(1+clamp);let j=0;
    while j<size {
        let stop=src+size;
        while src<stop {
            let v=load8(src);let lo=v;let hi=v;let sum= -bias;let p=first;
            while p<end {
                let offset=load64(p);let table=load64(p+8)-v;
                let a=load8(src-offset);let b=load8(src+offset);
                sum=sum+(load8(table+a)+load8(table+b))*load64(p+16);
                if clamp {
                    if a<lo {lo=a;}if b<lo {lo=b;}if a>hi {hi=a;}if b>hi {hi=b;}
                }
                p=p+40;
            }
            let value=v+((8+sum-(sum<0))>>4);
            if clamp {value=av1d_clip(value,lo,hi);}
            store8(dst,value);dst=dst+1;src=src+1;
        }
        dst=dst+stride-size;src=src+stride-size;j=j+1;
    }
    return 1;
}
fn av1d_cdef_plane(d,c,x,y,dir,pri,sec) {
    if !(pri|sec) {return 1;}
    let uv=c!=0;let stride=av1d_stride(d,c);let size=8>>uv;
    let width=av1d_cols(d)>>uv;let height=av1d_rows(d)>>uv;
    x=x>>uv;y=y>>uv;let end=av1d_cdef_taps(d,dir,pri,sec,uv,stride);
    let src=av1d_sample(d,load64(d+232),c,x,y);let dst=av1d_dst(d,c,x,y);
    if x>=2 && y>=2 && x+size+2<=width && y+size+2<=height {
        return av1d_cdef_inner(src,dst,stride,size,d+57600,end);
    }
    let j=0;
    while j<size {
        let i=0;
        while i<size {
            let v=load8(src+i);let lo=v;let hi=v;let sum=0;let taps=d+57600;
            while taps<end {
                let sign=-1;
                while sign<=1 {
                    let dx=sign*load64(taps+24);let dy=sign*load64(taps+32);
                    let sx=x+i+dx;let sy=y+j+dy;
                    if sx>=0 && sy>=0 && sx<width && sy<height {
                        let t=load8(src+i+dx+dy*stride);lo=vid_min(lo,t);hi=av1d_max(hi,t);
                        sum=sum+load64(taps+16)*(load8(load64(taps+8)+t-v)-16);
                    }
                    sign=sign+2;
                }
                taps=taps+40;
            }
            store8(dst+i,av1d_clip(v+((8+sum-(sum<0))>>4),lo,hi));i=i+1;
        }
        j=j+1;dst=dst+stride;src=src+stride;
    }
    return 1;
}
fn av1d_cdef_block(d,x,y,idx) {
    let m=av1d_mi(d,x,y);let bot=av1d_mi(d,x,y+4);
    if load8(m+2) && load8(m+18) && load8(bot+2) && load8(bot+18) {return 1;}
    let src=av1d_sample(d,load64(d+232),0,x,y);
    let p=d+948+4*idx;let pri=load8(p);let result=0;
    if pri || load8(p+2) {result=av1d_cdef_direction(d,src,av1d_stride(d,0));}
    let dir=result&7;let variance=result>>3;let ydir=dir;
    if !pri {ydir=0;}
    let scale=av1d_clip(word_high_bit(variance>>6),0,12);
    pri=(pri*(4+scale)+8)>>4;if !variance {pri=0;}
    av1d_cdef_plane(d,0,x,y,ydir,pri,load8(p+1));
    pri=load8(p+2);if !pri {dir=0;}
    av1d_cdef_plane(d,1,x,y,dir,pri,load8(p+3));
    return av1d_cdef_plane(d,2,x,y,dir,pri,load8(p+3));
}
fn av1d_cdef(d) {
    if !load8(d+946) {return 1;}
    av1d_cdef_init(d);
    // Use the presentation buffer for a read-only snapshot of the
    // deblocked planes. It is repacked only after the filter completes.
    bytes_copy(load64(d+232),load64(d+248),load64(d+208)*3/2);
    let y=0;
    while y<av1d_rows(d) {
        let x=0;
        while x<av1d_cols(d) {
            let idx=load8(av1d_cdef_index(d,x,y));
            if idx<8 {av1d_cdef_block(d,x,y,idx);}
            x=x+8;
        }
        y=y+8;
    }
    return 1;
}
