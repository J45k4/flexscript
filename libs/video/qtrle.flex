// QuickTime Animation, 32-bit ARGB. The caller supplies RGBA8 rows.
import "common.flex";

fn vid_argb(p,src) {
    store8(p,load8(src+3));store8(p+1,load8(src));
    store8(p+2,load8(src+1));store8(p+3,load8(src+2));return p+4;
}
fn vid_qtrle_encode(w,h,src,prev,out) {
    let stride=4*w;let top=0;let end=h;let p=out+6;vid_put16(out+4,0);
    if prev {
        top=bytes_common_prefix(src,prev,stride*h)/stride;
        if top==h {vid_put32(out,7);store8(p,0);return 7;}
        while end>top+1 && bytes_common_prefix(src+(end-1)*stride,prev+(end-1)*stride,stride)==stride {end=end-1;}
        vid_put16(out+4,8);p=vid_put32(p,top<<16);p=vid_put32(p,(end-top)<<16);
    }
    let y=top;
    while y<end {
        let i=y*stride;let limit=i+stride;
        let skip=0;
        if prev {skip=vid_min(254,bytes_common_prefix(src+i,prev+i,stride)/4);}
        store8(p,skip+1);p=p+1;i=i+4*skip;
        while i<limit {
            if prev && bytes_load32(src+i)==bytes_load32(prev+i) {
                let left=bytes_common_prefix(src+i,prev+i,limit-i)/4;i=i+4*left;
                if i<limit {
                    while left {
                        skip=vid_min(254,left);store8(p,0);store8(p+1,skip+1);
                        p=p+2;left=left-skip;
                    }
                }
            }else {
                let first=i;let color=bytes_load32(src+i);i=i+4;
                while i<limit && i-first<508 && bytes_load32(src+i)==color {i=i+4;}
                if i-first>=8 {
                    store8(p,-((i-first)/4));p=vid_argb(p+1,src+first);
                }else {
                    let token=p;p=vid_argb(p+1,src+first);
                    while i<limit && i-first<508 &&
                          (!prev || bytes_load32(src+i)!=bytes_load32(prev+i)) &&
                          (i+4==limit || bytes_load32(src+i)!=bytes_load32(src+i+4)) {
                        p=vid_argb(p,src+i);i=i+4;
                    }
                    store8(token,(i-first)/4);
                }
            }
        }
        store8(p,255);p=p+1;y=y+1;
    }
    store8(p,0);let n=p+1-out;vid_put32(out,n);return n;
}
fn vid_rgba(p) {
    return load8(p+1)|(load8(p+2)<<8)|(load8(p+3)<<16)|(load8(p)<<24);
}
fn vid_qtrle_decode(w,h,src,n,prev,out) {
    if n<7 || vid_u32(src)!=n {return 0;}
    let p=src+6;let stop=src+n;let y=0;let end=h;
    let flags=vid_u16(src+4);
    if flags==8 {
        if n<15 {return 0;}
        y=vid_u16(p);end=y+vid_u16(p+4);p=p+8;
        if end>h || (!prev && (y || end!=h)) {return 0;}
    }else if flags {return 0;}
    if prev {bytes_copy(out,prev,4*w*h);}
    while p<stop {
        let skip=load8(p);p=p+1;
        if !skip {return p==stop && (prev!=0 || y==end);}
        if y>=end || skip>w+1 || (!prev && skip!=1) {return 0;}
        let x=skip-1;let row=out+4*w*y;
        let done=0;
        while !done {
            if p==stop {return 0;}
            let op=load8(p);p=p+1;
            if op==255 {
                if !prev && x!=w {return 0;}
                done=1;
            }else if !op {
                if !prev || p==stop || !load8(p) {return 0;}
                x=x+load8(p)-1;p=p+1;if x>w {return 0;}
            }else if op>=128 {
                let count=256-op;
                if count>w-x || stop-p<4 {return 0;}
                let color=vid_rgba(p);p=p+4;
                while count {bytes_store32(row+4*x,color);x=x+1;count=count-1;}
            }else {
                if op>w-x || stop-p<4*op {return 0;}
                while op {bytes_store32(row+4*x,vid_rgba(p));p=p+4;x=x+1;op=op-1;}
            }
        }
        y=y+1;
    }
    return 0;
}
