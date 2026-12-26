// Compare an entire CU with four smaller CUs. Each alternative inherits
// the exact CABAC interval and contexts at the branch. A guard byte at the
// front of its private bitstream records a possible carry into the parent.
// Committing a branch updates the arithmetic state and appends its bytes
// once, even when two levels of trials are nested.
fn hevce_branch(c,t,bytes) {
    bytes_copy(t,c,832);
    let p=t+1024;store8(p-1,0);
    store64(t+24,p);store64(t+32,t+bytes);store64(t+40,p-1);
    return t;
}
fn hevce_commit_branch(c,t) {
    let dst=load64(c+24);let src=t+1024;let n=load64(t+24)-src;
    if load64(t+56) || n>load64(c+32)-dst {return hevce_overflow(c);}
    if load8(src-1) && !hevce_carry(c,dst) {return 0;}
    bytes_copy(dst,src,n);store64(c+24,dst+n);
    bytes_copy(c,t,24);store64(c+48,load64(t+48));
    bytes_copy(c+64,t+64,161);
    return 1;
}
fn hevce_bits_used(c,t) {return 8*(load64(t+24)-t-1024)+load64(t+16)-load64(c+16);}

// Preserve the reconstruction of the unsplit trial. Only metadata and
// motion need clearing before testing a split. The children overwrite
// all samples and can reference only already committed neighbours.
fn hevce_save_cu(b,buf,x,y,n,restore) {
    let c=0;
    while c<3 {
        let sub=c!=0;let width=2*(n>>sub);
        let p=hevc_dst(b,c,x>>sub,y>>sub);let stride=2*hevc_stride(b,c);let row=n>>sub;
        while row {
            if restore {bytes_copy(p,buf,width);}else {bytes_copy(buf,p,width);}
            buf=buf+width;p=p+stride;row=row-1;
        }
        c=c+1;
    }
    let i=0;
    while i<n {
        let meta=hevc_meta(b,x,y+i);let mv=hevc_mv(b,x,y+i);
        if restore {
            bytes_copy(meta,buf,2*n);bytes_copy(mv,buf+2*n,4*n);
        }else {
            bytes_copy(buf,meta,2*n);bytes_copy(buf+2*n,mv,4*n);
            bytes_fill(meta,0,2*n);
            let j=0;
            while j<4*n {store64(mv+j,2147483647);j=j+8;}
        }
        buf=buf+6*n;i=i+4;
    }
    return 1;
}
fn hevce_squared_error(src,dst,stride,n) {
    let sum=0;let row=0;
    while row<n {
        let i=0;
        while i<2*n {
            let diff=hevce_diff4(src+i,dst+i);
            let a=(diff&2047)-1024;
            let d=((diff>>16)&2047)-1024;
            let f=((diff>>32)&2047)-1024;
            let g=(diff>>48)-1024;
            sum=sum+a*a+d*d+f*f+g*g;i=i+8;
        }
        src=src+stride;dst=dst+stride;row=row+1;
    }
    return sum;
}
fn hevce_distortion(b,x,y,n) {
    let w=hevc_width(b);
    let luma=hevce_squared_error(hevce_src(b,0,x,y),hevc_dst(b,0,x,y),2*w,n);
    x=x>>1;y=y>>1;n=n>>1;
    let u=hevce_squared_error(hevce_src(b,1,x,y),hevc_dst(b,1,x,y),w,n);
    let v=hevce_squared_error(hevce_src(b,2,x,y),hevc_dst(b,2,x,y),w,n);
    return luma+u+v;
}
