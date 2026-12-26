// Key-frame B_PRED mode tree (sections 11.2–11.5). With no writer,
// measure its path in Q8 bits. Each branch spans at least 127/128 of
// the ideal interval fraction, so 3/256 bit covers integer rounding.
fn ivp8e_branch(w,p,bit) {
    if w {return ivp8e_put(w,p,bit);}
    if bit {p=256-p;}
    return ivp8e_cost(p)+3;
}
fn ivp8e_bmode(w,p,m) {
    let v=ivp8e_branch(w,load8(p),m!=0);
    if !m {return v;}
    v=v+ivp8e_branch(w,load8(p+1),m!=1);
    if m==1 {return v;}
    v=v+ivp8e_branch(w,load8(p+2),m!=2);
    if m==2 {return v;}
    let high=m==4 || m>=7;
    v=v+ivp8e_branch(w,load8(p+3),high);
    if high {
        v=v+ivp8e_branch(w,load8(p+6),m!=4);
        if m==4 {return v;}
        v=v+ivp8e_branch(w,load8(p+7),m!=7);
        if m>7 {v=v+ivp8e_branch(w,load8(p+8),m==9);}
    }else {
        v=v+ivp8e_branch(w,load8(p+4),m!=3);
        if m!=3 {v=v+ivp8e_branch(w,load8(p+5),m==6);}
    }
    return v;
}
fn ivp8e_binit(s) {
    let probs=s+23104;ivp8_bmode_probs(probs);
    let ctx=0;
    while ctx<100 {
        let m=0;
        while m<10 {
            store64(s+24064+(ctx*10+m)*8,ivp8e_bmode(0,probs+ctx*9,m));
            m=m+1;
        }
        ctx=ctx+1;
    }
    store64(s+224,1);return 0;
}
fn ivp8e_modes16(above,left,mode) {
    // DC, V, H, TM map to DC, VE, HE, TM in the 4x4 enumeration.
    let m=load8("0231"+mode)-48;
    bytes_fill(above,m,4);bytes_fill(left,m,4);return 0;
}
fn ivp8e_modes4(s,above,left,modes) {
    let i=0;
    while i<16 {
        let a=above+(i&3);let l=left+(i>>2);let m=load8(modes+i);
        ivp8e_bmode(s,s+23104+90*load8(a)+9*load8(l),m);
        store8(a,m);store8(l,m);i=i+1;
    }
    return 0;
}

// Section 12.3. All ten predictors share the same interpolated samples.
// Each row in the trial buffer is a packed group of four pixels.
fn ivp8e_row(a,b,c,d) {return a|(b<<8)|(c<<16)|(d<<24);}
fn ivp8e_four(p,r0,r1,r2,r3) {
    store64(p,r0|(r1<<32));store64(p+8,r2|(r3<<32));return 0;
}
fn ivp8e_predict4(p,top,left,x) {
    let a=load8(top);let b=load8(top+1);let c=load8(top+2);let d=load8(top+3);
    let e=load8(top+4);let f=load8(top+5);let g=load8(top+6);let h=load8(top+7);
    let i=load8(left);let j=load8(left+1);let k=load8(left+2);let l=load8(left+3);
    // Smoothed samples along L K J I X A B C D E F G H. The outermost
    // left and right neighbours repeat at their respective endpoints.
    let ll=(3*l+k+2)>>2;let kk=(l+2*k+j+2)>>2;let jj=(k+2*j+i+2)>>2;
    let ii=(j+2*i+x+2)>>2;let xx=(i+2*x+a+2)>>2;
    let aa=(x+2*a+b+2)>>2;let bb=(a+2*b+c+2)>>2;let cc=(b+2*c+d+2)>>2;
    let dd=(c+2*d+e+2)>>2;let ee=(d+2*e+f+2)>>2;let ff=(e+2*f+g+2)>>2;
    let gg=(f+2*g+h+2)>>2;let hh=(g+3*h+2)>>2;
    bytes_fill(p,(a+b+c+d+i+j+k+l+4)>>3,16);
    ivp8e_predict(p+16,4,top,left,x,3,3);
    let row=ivp8e_row(aa,bb,cc,dd);
    ivp8e_four(p+32,row,row,row,row);
    ivp8e_four(p+48,ii*0x01010101,jj*0x01010101,kk*0x01010101,ll*0x01010101);
    ivp8e_four(p+64,ivp8e_row(bb,cc,dd,ee),ivp8e_row(cc,dd,ee,ff),
                  ivp8e_row(dd,ee,ff,gg),ivp8e_row(ee,ff,gg,hh));
    ivp8e_four(p+80,ivp8e_row(xx,aa,bb,cc),ivp8e_row(ii,xx,aa,bb),
                  ivp8e_row(jj,ii,xx,aa),ivp8e_row(kk,jj,ii,xx));
    let xa=(x+a+1)>>1;let ab=(a+b+1)>>1;let bc=(b+c+1)>>1;
    let cd=(c+d+1)>>1;let de=(d+e+1)>>1;
    let xi=(x+i+1)>>1;let ij=(i+j+1)>>1;let jk=(j+k+1)>>1;let kl=(k+l+1)>>1;
    ivp8e_four(p+96,ivp8e_row(xa,ab,bc,cd),ivp8e_row(xx,aa,bb,cc),
                  ivp8e_row(ii,xa,ab,bc),ivp8e_row(jj,xx,aa,bb));
    ivp8e_four(p+112,ivp8e_row(ab,bc,cd,de),ivp8e_row(bb,cc,dd,ee),
                   ivp8e_row(bc,cd,de,ff),ivp8e_row(cc,dd,ee,gg));
    ivp8e_four(p+128,ivp8e_row(xi,xx,aa,bb),ivp8e_row(ij,ii,xi,xx),
                   ivp8e_row(jk,jj,ij,ii),ivp8e_row(kl,kk,jk,jj));
    ivp8e_four(p+144,ivp8e_row(ij,jj,jk,kk),ivp8e_row(jk,kk,kl,ll),
                   ivp8e_row(kl,ll,l,l),l*0x01010101);
    return 0;
}
fn ivp8e_pick4(src,pred,costs,ac) {
    let best=0;let min=1000000000;let m=0;
    while m<10 {
        let score=512*ivp8e_sad(src,pred+m*16,16)+ac*load64(costs+m*8);
        if score<min {best=m;min=score;}
        m=m+1;
    }
    return best;
}

// Compare estimated rate plus squared error in coefficient space. One
// Walsh coefficient contributes a quarter as much error as a DCT value.
// At Q2 precision the weighted sum is 256 times pixel SSE. Use a cost
// of ac*ac/32 units of pixel SSE per bit and express the score in Q8.
fn ivp8e_score(stats,ac) {
    return load64(stats+8)*256+load64(stats)*32/(ac*ac);
}
fn ivp8e_trial4(s,corner,limit) {
    if !load64(s+224) {ivp8e_binit(s);}
    let above=s+32128;let left=s+32176;
    let modes=s+32224;let start=s+32240;let out=start;
    let src=s+1664;let pred=s+1680;let block=s+1536;
    let dc=load64(s+72);let ac=load64(s+80);let stats=s+200;
    store64(stats,0);store64(stats+8,0);
    let cost=0;let y=0;
    while y<4 {
        let x=0;let diag=corner;
        corner=load8(left+y*4+3);
        while x<4 {
            let a=above+x*4;let l=left+y*4;let input=s+256+y*64+x*4;
            bytes_store32(src,bytes_load32(input));bytes_store32(src+4,bytes_load32(input+16));
            bytes_store32(src+8,bytes_load32(input+32));bytes_store32(src+12,bytes_load32(input+48));
            ivp8e_predict4(pred,a,l,diag);diag=load8(a+3);
            let costs=s+24064+(10*load8(above+41+x)+load8(left+41+y))*80;
            let m=ivp8e_pick4(src,pred,costs,ac);
            store8(modes+y*4+x,m);store8(above+41+x,m);store8(left+41+y,m);
            cost=cost+load64(costs+m*8);
            ivp8e_dct(src,pred+16*m,4,block);
            let before=out;
            out=ivp8e_quantize(block,3,dc,ac,above+32+x,left+32+y,out,stats);
            ivp8e_edges(block,pred+16*m,4,a,l,out>before+1 && load8(out-1)>=16);
            x=x+1;
        }
        if cost+ivp8e_score(stats,ac)>=limit {return 0;}
        y=y+1;
    }
    if cost>load64(s+120) {return 0;}
    store64(s+120,load64(s+120)-cost);
    return out-start;
}
