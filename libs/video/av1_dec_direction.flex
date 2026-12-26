// Fixed angular derivatives and recursive filter-intra kernels from
// section 9. Kernel bytes use 'A' as zero to keep signed taps compact.
fn av1d_intra_kernel(mode) {
    if mode==1 {return ";KAAAMA<CKAAJA>BBKAHA>BBCKFA=GAAACM>CGAACJ>CCGACH>BCCGDF";}
    if mode==2 {return "7QAAAKA;AQAAGA=AAQAEA?AAAQCA7QAAAAK;AQAAAG=AAQAAE?AAAQAC";}
    if mode==3 {return "9IAAAQA9AIAAQA9AAIAQA9AAAIQA=EAAAAQ=AEAAAQ=AAEAAQ=AAAEAQ";}
    if mode==4 {return "?IAAAKA@DIAAGA@CDIAEAABCDICA@EAAADK@DEAAEG@CDEAEE@CCDEDD";}
    if mode==5 {return "5OAAAOA7AOAAMA8AAOALA9AAAOKA7MAAAAO8BMAAAM9AAMABL:AABMBJ";}
    return 0;
}
fn av1d_derivative(angle) {
    let v="0000 0000 0000 1023 0000 0000 0547 0000 0000 0372 0000 0000 0000 0000 0273 0000 0000 0215 0000 0000 0178 0000 0000 0151 0000 0000 0132 0000 0000 0116 0000 0000 0102 0000 0000 0000 0090 0000 0000 0080 0000 0000 0071 0000 0000 0064 0000 0000 0057 0000 0000 0051 0000 0000 0045 0000 0000 0000 0040 0000 0000 0035 0000 0000 0031 0000 0000 0027 0000 0000 0023 0000 0000 0019 0000 0000 0015 0000 0000 0000 0000 0011 0000 0000 0007 0000 0000 0003 0000 0000";
    return av1t_qvalue(v+80*(angle>>4),angle);
}
fn av1d_filter_pred(d,dst,stride,w,h,top,side,mode) {
    let taps=av1d_intra_kernel(mode);if !taps {return 0;}
    let p=d+55296;let y=0;
    while y<h {
        let x=0;
        while x<w {
            let k=0;
            while k<5 {
                let v=0;
                if !y {v=load8(top+x+k-1);}
                else if !x && !k {v=load8(side+y-1);}
                else {v=load8(dst+(y-1)*stride+x+k-1);}
                store8(p+k,v);k=k+1;
            }
            if !x {store8(p+5,load8(side+y));store8(p+6,load8(side+y+1));}
            else {
                store8(p+5,load8(dst+y*stride+x-1));store8(p+6,load8(dst+(y+1)*stride+x-1));
            }
            let i=0;
            while i<8 {
                let sum=0;k=0;
                while k<7 {sum=sum+load8(p+k)*(load8(taps+i*7+k)-65);k=k+1;}
                store8(dst+(y+(i>>2))*stride+x+(i&3),av1d_sat((sum+8)>>4));i=i+1;
            }
            x=x+4;
        }
        y=y+2;
    }
    return 1;
}
// The high nibble of MI byte 11 identifies reconstructed planes. A
// chroma group uses the bottom-right MI of its 8x8 luma region.
fn av1d_mark_recon(d,c,x,y,w,h) {
    let uv=c!=0;let j=0;let flag=16<<c;
    while j<h {
        let m=av1d_mi(d,(x<<uv)+4*uv,((y+j)<<uv)+4*uv);let i=0;
        while i<w {store8(m+11,load8(m+11)|flag);m=m+(16<<uv);i=i+4;}
        j=j+4;
    }
    return 1;
}
fn av1d_reconstructed(d,c,x,y) {
    let uv=c!=0;
    if x<0 || y<0 || x>=(av1d_x1(d)>>uv) || y>=(av1d_y1(d)>>uv) {return 0;}
    return (load8(av1d_mi(d,(x<<uv)+4*uv,(y<<uv)+4*uv)+11)>>(4+c))&1;
}
fn av1d_smooth_neighbour(m,uv) {
    let mode=load8(m+3);if uv {mode=load8(m+11)&15;}
    return !load8(m+4) && mode>=9 && mode<=11;
}
fn av1d_edge_type(d,b,uv) {
    let x=load64(b+40);let y=load64(b+48);
    if uv {
        return av1d_smooth_neighbour(av1d_above(d,x|4,y&(-8)),1) ||
               av1d_smooth_neighbour(av1d_left(d,x&(-8),y|4),1);
    }
    return av1d_smooth_neighbour(av1d_above(d,x,y),0) || av1d_smooth_neighbour(av1d_left(d,x,y),0);
}
fn av1d_edge_strength(size,kind,diff) {
    if kind {
        if size<=8 {return (diff>=40)+(diff>=64);}
        if size<=16 {return (diff>=20)+(diff>=48);}
        if size<=24 {return 3*(diff>=4);}
        return 3;
    }
    if size<=8 {return diff>=56;}
    if size<=16 {return diff>=40;}
    if size<=24 {return (diff>=8)+(diff>=16)+(diff>=32);}
    if size<=32 {return 1+(diff>=4)+(diff>=32);}
    return 3;
}
fn av1d_filter_edge(d,edge,n,strength) {
    if !strength {return 1;}
    let p=d+55296;bytes_copy(p,edge-1,n);let i=1;
    while i<n {
        let before=load8(p+i-1);let here=load8(p+i);let after=load8(p+vid_min(i+1,n-1));
        let v=4*(before+after)+8*here;
        if strength==2 {v=5*(before+after)+6*here;}
        else if strength==3 {
            v=2*(load8(p+av1d_max(i-2,0))+load8(p+vid_min(i+2,n-1)))+4*(before+here+after);
        }
        store8(edge+i-1,(v+8)>>4);i=i+1;
    }
    return 1;
}
fn av1d_upsample(d,edge,n) {
    let p=d+55296;store8(p,load8(edge-1));bytes_copy(p+1,edge-1,n+1);
    store8(p+n+2,load8(edge+n-1));store8(edge-2,load8(p));
    let i=0;
    while i<n {
        let v=9*(load8(p+i+1)+load8(p+i+2))-load8(p+i)-load8(p+i+3);
        store8(edge+i*2-1,av1d_sat((v+8)>>4));store8(edge+i*2,load8(p+i+2));i=i+1;
    }
    return 1;
}
fn av1d_direction_edge(d,edge,size,kind,diff,have,used,total) {
    if have {av1d_filter_edge(d,edge,used+1,av1d_edge_strength(size,kind,diff));}
    if diff && diff<40 && size<=(16>>kind) {return av1d_upsample(d,edge,total);}
    return 0;
}
fn av1d_angle(mode) {
    if mode==1 {return 90;}if mode==2 {return 180;}if mode==3 {return 45;}
    if mode==4 {return 135;}if mode==5 {return 113;}if mode==6 {return 157;}
    if mode==7 {return 203;}return 67;
}
fn av1d_interp_edge(edge,pos,up,maxbase) {
    let base=pos>>(6-up);let frac=((pos<<up)>>1)&31;
    if base>=maxbase {return load8(edge+maxbase);}
    if base< -(1<<up) {return load8(edge-(1<<up));}
    return (load8(edge+base)*(32-frac)+load8(edge+base+1)*frac+16)>>5;
}
fn av1d_direction(d,b,c,x,y,w,h,mode,a,l,dst,stride,top,side,nx,ny) {
    let uv=c!=0;let angle=av1d_angle(mode)+3*(load8(b+19+uv)-3);
    let above=0;let left=0;let size=w+h;
    if top {above=av1d_reconstructed(d,c,x+w,y-4);}
    if side {left=av1d_reconstructed(d,c,x-4,y+h);}
    let ax=vid_min(nx,w*(1+above))-1;let ly=vid_min(ny,h*(1+left))-1;
    let i=w;
    while i<size {
        let v=load8(a+w-1);if top {v=load8(dst-stride+vid_min(i,ax));}store8(a+i,v);i=i+1;
    }
    i=h;
    while i<size {
        let v=load8(l+h-1);if side {v=load8(dst-1+stride*vid_min(i,ly));}store8(l+i,v);i=i+1;
    }
    let upa=0;let upl=0;
    if load8(d+259) {
        if angle>90 && angle<180 && size>=24 {
            let corner=(5*(load8(a)+load8(l))+6*load8(a-1)+8)>>4;
            store8(a-1,corner);store8(l-1,corner);
        }
        let kind=av1d_edge_type(d,b,uv);
        let addx=h*(angle<90);let addy=w*(angle>180);
        upa=av1d_direction_edge(d,a,size,kind,av1d_abs(angle-90),top,vid_min(w,nx)+addx,w+addx);
        upl=av1d_direction_edge(d,l,size,kind,av1d_abs(angle-180),side,vid_min(h,ny)+addy,h+addy);
    }
    let dx=0;let dy=0;
    if angle<90 {dx=av1d_derivative(angle);}
    else if angle<180 {dx=av1d_derivative(180-angle);dy=av1d_derivative(angle-90);}
    else {dy=av1d_derivative(270-angle);}
    i=0;
    while i<h {
        let j=0;
        while j<w {
            let v=0;
            if angle<90 {v=av1d_interp_edge(a,(i+1)*dx+64*j,upa,(size-1)<<upa);}
            else if angle>180 {v=av1d_interp_edge(l,(j+1)*dy+64*i,upl,(size-1)<<upl);}
            else {
                let p=64*j-(i+1)*dx;
                if p>= -64 {v=av1d_interp_edge(a,p,upa,(w-1)<<upa);}
                else {v=av1d_interp_edge(l,64*i-(j+1)*dy,upl,(h-1)<<upl);}
            }
            store8(dst+j,v);j=j+1;
        }
        i=i+1;dst=dst+stride;
    }
    return 1;
}
