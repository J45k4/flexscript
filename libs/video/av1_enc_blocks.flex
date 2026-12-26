// Fixed 8x8 coding blocks with one 8x8 luma and two 4x4 chroma
// transforms, or four reversible luma transforms at qindex zero.
import "av1_enc_coeff.flex";
import "av1_enc_search.flex";

fn av1e_offset(e,plane,x,y) {
    let stride=load64(e+24);
    if !plane {return y*stride+x;}
    let area=stride*load64(e+32);
    return area+((plane-1)*(area>>2))+y*(stride>>1)+x;
}
fn av1e_dc(dst,stride,n,above,left) {
    if !above && !left {return 128;}
    let sum=0;let i=0;
    while i<n {
        if above {sum=sum+load8(dst-stride+i);}
        if left {sum=sum+load8(dst+i*stride-1);}
        i=i+1;
    }
    let count=(above+left)*n;
    return (sum+(count>>1))/count;
}
// Compare spatial and temporal prediction before committing either.
fn av1e_inter(e,x,y) {
    if load64(e+64) {return 0;}
    let stride=load64(e+24);let pos=y*stride+x;
    let dc=av1e_dc(load64(e+136)+pos,stride,8,y>load64(e+200),x>load64(e+192));
    return av1e_search(e,x,y,dc);
}
fn av1e_encode_tx(e,t,plane,x,y,n,inter) {
    let sub=plane!=0;let stride=load64(e+24)>>sub;
    let pos=av1e_offset(e,plane,x,y);
    let dst=load64(e+136)+pos;
    let i=0;
    if inter {
        av1e_predict(e,plane,dst,pos,stride,n);
    }else {
        let dc=av1e_dc(dst,stride,n,y>(load64(e+200)>>sub),x>(load64(e+192)>>sub));
        while i<n {bytes_fill(dst+i*stride,dc,n);i=i+1;}
    }
    return av1e_transform(e,t,load64(e+128)+pos,dst,stride,n);
}
// One flag byte per 8x8 cell. The low bits are skip, inter and NEWMV,
// followed by the block width. Unvisited cells are cleared at frame start.
fn av1e_mode(e,x,y,skip,inter) {
    let c=e+448;let d=e+AV1E_CDF;
    let st=load64(e+24)>>3;let p=load64(e+152)+(y>>3)*st+(x>>3);
    let a=0;let b=0;let fresh=0;
    let above=y>load64(e+200);let left=x>load64(e+192);
    if above {a=load8(p-st);}
    if left {b=load8(p-1);}
    av1e_symbol(c,d+AV1T_SKIP+24*((a&1)+(b&1)),2,skip);
    if load64(e+64) {
        av1e_symbol(c,d+AV1T_INTRA_FRAME_Y_MODE,13,0);
    }else {
        let ctx=0;
        if above && left {
            if !((a|b)&2) {ctx=3;}
            else if !((a&b)&2) {ctx=1;}
        }else if (above || left) && !((a|b)&2) {ctx=2;}
        av1e_symbol(c,d+AV1T_IS_INTER+24*ctx,2,inter);
        if inter {
            let ref=d+AV1T_SINGLE_REF+144*(1+(((a|b)&2)!=0));
            av1e_symbol(c,ref,2,0);
            av1e_symbol(c,ref+48,2,0);
            av1e_symbol(c,ref+72,2,0);
            fresh=av1e_write_mv(e,p-load64(e+152));
        }else {av1e_symbol(c,d+AV1T_Y_MODE+112,13,0);}
    }
    if !inter {av1e_symbol(c,d+AV1T_UV_MODE_CFL_ALLOWED,14,0);}
    store8(p,8|skip|(inter<<1)|(fresh<<2));return 1;
}
fn av1e_block(e,x,y) {
    let inter=av1e_inter(e,x,y);let t=e+1024;
    let step=8;if !load64(e+80) {step=4;}
    let yy=y;let active=0;
    while yy<y+8 {
        let xx=x;
        while xx<x+8 {
            active=active|av1e_encode_tx(e,t,0,xx,yy,step,inter);
            t=t+1024;xx=xx+step;
        }
        yy=yy+step;
    }
    active=active|av1e_encode_tx(e,t,1,x>>1,y>>1,4,inter);
    active=active|av1e_encode_tx(e,t+1024,2,x>>1,y>>1,4,inter);
    av1e_mode(e,x,y,!active,inter);
    if active {
        t=e+1024;yy=y;
        while yy<y+8 {
            let xx=x;
            while xx<x+8 {
                av1e_coeff(e,t,0,xx,yy,inter);
                t=t+1024;xx=xx+step;
            }
            yy=yy+step;
        }
        av1e_coeff(e,t,1,x>>1,y>>1,inter);
        av1e_coeff(e,t+1024,2,x>>1,y>>1,inter);
    }
    return !load64(e+496);
}
