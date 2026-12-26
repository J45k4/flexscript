// RFC 6386 section 12. Padding supplies the unavailable samples for vertical,
// horizontal and true-motion prediction. Large DC blocks average only the
// available edges. The 4x4 DC mode always includes both edges.
fn ivp8_predict(dst,s,n,mode,mx,my) {
    let top=dst-s;let y=0;
    if mode==0 {
        let v=128;let sum=0;let count=0;
        if my {
            let i=0;while i<n {sum=sum+load8(top+i);i=i+1;}
            count=n;
        }
        if mx {
            let i=0;while i<n {sum=sum+load8(dst-1+i*s);i=i+1;}
            count=count+n;
        }
        if count {v=(sum+(count>>1))/count;}
        while y<n {bytes_fill(dst,v,n);dst=dst+s;y=y+1;}
    }else if mode==1 {
        while y<n {bytes_copy(dst,top,n);dst=dst+s;y=y+1;}
    }else if mode==2 {
        while y<n {bytes_fill(dst,load8(dst-1),n);dst=dst+s;y=y+1;}
    }else {
        let corner=load8(top-1);
        while y<n {
            let delta=load8(dst-1)-corner;let x=0;
            while x<n {store8(dst+x,ivp8_clip(load8(top+x)+delta));x=x+1;}
            dst=dst+s;y=y+1;
        }
    }
    return 0;
}
fn ivp8_avg2(a,b) {return (a+b+1)>>1;}
fn ivp8_avg3(a,b,c) {return (a+b*2+c+2)>>2;}
fn ivp8_row(p,a,b,c,d) {return bytes_store32(p,a|(b<<8)|(c<<16)|(d<<24));}

// The boundary in clockwise order is L K J I X A B C D E F G H, with X
// the upper left corner. The four subblocks in the right column reuse the
// same E..H from above the macroblock even on their lower three rows.
fn ivp8_predict4(p,s,mode,extra) {
    if mode==0 {return ivp8_predict(p,s,4,0,1,1);}
    if mode==1 {return ivp8_predict(p,s,4,3,1,1);}
    let r1=p+s;let r2=r1+s;let r3=r2+s;
    let top=p-s;let x=load8(top-1);
    let a=load8(top);let b=load8(top+1);let c=load8(top+2);let d=load8(top+3);
    let i=load8(p-1);let j=load8(r1-1);let k=load8(r2-1);let l=load8(r3-1);
    if mode==2 { // VE
        let v=ivp8_row(p,ivp8_avg3(x,a,b),ivp8_avg3(a,b,c),ivp8_avg3(b,c,d),ivp8_avg3(c,d,load8(extra)));
        bytes_store32(r1,v);bytes_store32(r2,v);bytes_store32(r3,v);
    }else if mode==3 { // HE
        bytes_fill(p,ivp8_avg3(x,i,j),4);bytes_fill(r1,ivp8_avg3(i,j,k),4);
        bytes_fill(r2,ivp8_avg3(j,k,l),4);bytes_fill(r3,ivp8_avg3(k,l,l),4);
    }else if mode==4 { // LD
        let e=load8(extra);let f=load8(extra+1);let g=load8(extra+2);let h=load8(extra+3);
        let bc=ivp8_avg3(a,b,c);let cd=ivp8_avg3(b,c,d);let de=ivp8_avg3(c,d,e);
        let ef=ivp8_avg3(d,e,f);let fg=ivp8_avg3(e,f,g);let gh=ivp8_avg3(f,g,h);
        ivp8_row(p,bc,cd,de,ef);ivp8_row(r1,cd,de,ef,fg);
        ivp8_row(r2,de,ef,fg,gh);ivp8_row(r3,ef,fg,gh,ivp8_avg3(g,h,h));
    }else if mode==5 { // RD
        let lj=ivp8_avg3(l,k,j);let ki=ivp8_avg3(k,j,i);let jx=ivp8_avg3(j,i,x);
        let ia=ivp8_avg3(i,x,a);let xb=ivp8_avg3(x,a,b);let ac=ivp8_avg3(a,b,c);
        ivp8_row(p,ia,xb,ac,ivp8_avg3(b,c,d));ivp8_row(r1,jx,ia,xb,ac);
        ivp8_row(r2,ki,jx,ia,xb);ivp8_row(r3,lj,ki,jx,ia);
    }else if mode==6 { // VR
        let xa=ivp8_avg2(x,a);let ab=ivp8_avg2(a,b);let bc=ivp8_avg2(b,c);
        let ia=ivp8_avg3(i,x,a);let xb=ivp8_avg3(x,a,b);let ac=ivp8_avg3(a,b,c);
        ivp8_row(p,xa,ab,bc,ivp8_avg2(c,d));ivp8_row(r1,ia,xb,ac,ivp8_avg3(b,c,d));
        ivp8_row(r2,ivp8_avg3(j,i,x),xa,ab,bc);ivp8_row(r3,ivp8_avg3(k,j,i),ia,xb,ac);
    }else if mode==7 { // VL, with the two special lower-right samples
        let e=load8(extra);let f=load8(extra+1);let g=load8(extra+2);let h=load8(extra+3);
        let bc=ivp8_avg2(b,c);let cd=ivp8_avg2(c,d);let de=ivp8_avg2(d,e);
        let bd=ivp8_avg3(b,c,d);let ce=ivp8_avg3(c,d,e);let df=ivp8_avg3(d,e,f);
        ivp8_row(p,ivp8_avg2(a,b),bc,cd,de);ivp8_row(r1,ivp8_avg3(a,b,c),bd,ce,df);
        ivp8_row(r2,bc,cd,de,ivp8_avg3(e,f,g));ivp8_row(r3,bd,ce,df,ivp8_avg3(f,g,h));
    }else if mode==8 { // HD
        let ix=ivp8_avg2(i,x);let ji=ivp8_avg2(j,i);let kj=ivp8_avg2(k,j);
        let ia=ivp8_avg3(i,x,a);let jx=ivp8_avg3(j,i,x);let ki=ivp8_avg3(k,j,i);
        ivp8_row(p,ix,ia,ivp8_avg3(x,a,b),ivp8_avg3(a,b,c));ivp8_row(r1,ji,jx,ix,ia);
        ivp8_row(r2,kj,ki,ji,jx);ivp8_row(r3,ivp8_avg2(l,k),ivp8_avg3(l,k,j),kj,ki);
    }else { // HU
        let jk=ivp8_avg2(j,k);let jl=ivp8_avg3(j,k,l);
        let kl=ivp8_avg2(k,l);let ll=ivp8_avg3(k,l,l);
        ivp8_row(p,ivp8_avg2(i,j),ivp8_avg3(i,j,k),jk,jl);ivp8_row(r1,jk,jl,kl,ll);
        ivp8_row(r2,kl,ll,l,l);bytes_fill(r3,l,4);
    }
    return 0;
}
