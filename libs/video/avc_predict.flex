// H.264 section 8.3, progressive 8-bit 4:2:0 intra prediction.
import "avc_inter.flex";

fn avp_dc(p,s,n,left,top) {
    if !left && !top {return 128;}
    let sum=0;let i=0;
    while i<n {
        if top {sum=sum+load8(p-s+i);}
        if left {sum=sum+load8(p-1+i*s);}
        i=i+1;
    }
    if left && top {n=n*2;}
    return (sum+n/2)/n;
}

// Eight parallel (a + 2*b + c + 2) >> 2 filters. Round down for the
// outer pair and up for the middle sample. This avoids carries across bytes.
fn avp_filter(a,b,c) {
    let outer=(a&c)+(((a^c)>>1)&0x7f7f7f7f7f7f7f7f);
    return avc_mc_average(outer,b);
}
fn avp_rows(p,s,a,b,c,d,transpose) {
    if transpose {
        let i=0;
        while i<4 {
            store8(p,a);store8(p+1,b);store8(p+2,c);store8(p+3,d);
            a=a>>8;b=b>>8;c=c>>8;d=d>>8;p=p+s;i=i+1;
        }
    }else {
        bytes_store32(p,a);bytes_store32(p+s,b);bytes_store32(p+2*s,c);bytes_store32(p+3*s,d);
    }
    return 1;
}
fn avp_four(p,step) {
    return load8(p)|(load8(p+step)<<8)|(load8(p+2*step)<<16)|(load8(p+3*step)<<24);
}
fn avc_pred4(p,s,mode,left,top,tl,tr) {
    if mode<0 || mode>8 {return 0;}
    if (mode==0 || mode==3 || mode==7) && !top {return 0;}
    if (mode==1 || mode==8) && !left {return 0;}
    if mode==0 || mode==2 {
        let row=0;
        if mode==0 {row=bytes_load32(p-s);}
        else {row=avp_dc(p,s,4,left,top)*0x01010101;}
        return avp_rows(p,s,row,row,row,row,0);
    }
    if mode==1 {
        return avp_rows(p,s,load8(p-1)*0x01010101,load8(p+s-1)*0x01010101,
                        load8(p+2*s-1)*0x01010101,load8(p+3*s-1)*0x01010101,0);
    }
    if mode==3 || mode>=7 {
        let edge=0;
        if mode==8 {edge=avp_four(p-1,s);}
        else if tr {edge=load64(p-s);}
        else {edge=bytes_load32(p-s);}
        // Replicate the fourth sample for a missing top-right edge,
        // and the eighth one at the end of the down-left diagonal.
        if !tr || mode==8 {edge=edge|((edge>>24)*0x0101010100000000);}
        let next=((edge>>8)&0x00ffffffffffffff)|(edge&0xff00000000000000);
        let full=avp_filter(edge,next,next>>8);
        if mode==3 {return avp_rows(p,s,full,full>>8,full>>16,full>>24,0);}
        let half=avc_mc_average(edge,next);
        return avp_rows(p,s,half,full,half>>8,full>>8,mode==8);
    }
    if !top || !left || !tl {return 0;}
    let along=1;let across=s;
    if mode==6 {along=s;across=1;}
    // Traverse three left samples, the corner and four top samples.
    // Horizontal-down is vertical-right with the edges exchanged.
    let corner=p-s-1;
    let edge=avp_four(corner+3*across,-across)|(avp_four(corner+along,along)<<32);
    if mode==4 {
        let diag=avp_filter((edge<<8)|load8(corner+4*s),edge,edge>>8);
        return avp_rows(p,s,diag>>24,diag>>16,diag>>8,diag,0);
    }
    let full=avp_filter(edge,edge>>8,edge>>16);
    let half=avc_mc_average(edge>>24,edge>>32);
    return avp_rows(p,s,half,full>>16,(half<<8)|((full>>8)&255),
                    ((full>>16)<<8)|(full&255),mode==6);
}
fn avp_plane_slope(p,step,n) {
    let i=1;let sum=0;
    while i<=n/2 {
        sum=sum+i*(load8(p+i*step)-load8(p-i*step));i=i+1;
    }
    if n==8 {return (17*sum+16)>>5;}
    return (5*sum+32)>>6;
}
// Normalized mode order is vertical, horizontal, DC, plane.
fn avp_large(p,s,n,mode,left,top,tl) {
    if mode<0 || mode>3 || (mode==0 && !top) || (mode==1 && !left) {return 0;}
    let a=0;let b=0;let c=0;let mid=n/2-1;
    if mode==3 {
        if !(top && left && tl) {return 0;}
        a=16*(load8(p-s+n-1)+load8(p-1+(n-1)*s));
        b=avp_plane_slope(p-s+mid,1,n);c=avp_plane_slope(p-1+mid*s,s,n);
    }else {
        let a0=0;let a1=0;
        if !mode {
            a0=load64(p-s);if n==16 {a1=load64(p-s+8);}
        }else if mode==2 {a0=avp_dc(p,s,n,left,top)*0x0101010101010101;a1=a0;}
        let i=0;
        while i<n {
            if mode==1 {a0=load8(p-1)*0x0101010101010101;a1=a0;}
            store64(p,a0);if n==16 {store64(p+8,a1);}
            p=p+s;i=i+1;
        }
        return 1;
    }
    let y=0;
    while y<n {
        let x=0;
        while x<n {
            let v=(a+b*(x-mid)+c*(y-mid)+16)>>5;
            if v<0 {v=0;}else if v>255 {v=255;}
            store8(p+y*s+x,v);x=x+1;
        }
        y=y+1;
    }
    return 1;
}
fn avc_pred16(p,s,mode,left,top,tl) {return avp_large(p,s,16,mode,left,top,tl);}
fn avc_pred8(p,s,mode,left,top,tl) {
    if mode==2 {mode=0;}
    else if mode==0 {
        // Chroma DC has a separate mean for each quadrant. The two
        // off-diagonal quadrants prefer the immediately adjacent edge.
        let by=0;
        while by<8 {
            let bx=0;
            while bx<8 {
                let sum=0;let n=0;let i=0;
                let use_l=left && (bx==by || !bx || !top);
                let use_t=top && (bx==by || !by || !left);
                while i<4 {
                    if use_l {sum=sum+load8(p-1+(by+i)*s);n=n+1;}
                    if use_t {sum=sum+load8(p-s+bx+i);n=n+1;}
                    i=i+1;
                }
                let v=128;if n {v=(sum+n/2)/n;}
                let packed=v*0x01010101;
                avp_rows(p+by*s+bx,s,packed,packed,packed,packed,0);
                bx=bx+4;
            }
            by=by+4;
        }
        return 1;
    }
    return avp_large(p,s,8,mode,left,top,tl);
}
