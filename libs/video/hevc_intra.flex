// Neighbouring prediction modes are available as soon as the prediction
// units have been parsed. Sample availability is tracked separately since
// later transform units inside the same PU may depend on earlier ones.
fn hevc_mpm_neighbor(b,x,y) {
    let m=hevc_meta(b,x,y);
    if !m || !(load8(m+2)&16) {return 1;}
    return load8(m+4);
}
fn hevc_intra_luma_mode(b,x,y,prev) {
    let a=hevc_mpm_neighbor(b,x-1,y);let d=1;
    if y&((1<<hevc_ctb_log(b))-1) {d=hevc_mpm_neighbor(b,x,y-1);}
    let e=26;
    if a==d {
        if a<2 {a=0;d=1;}
        else {d=2+((a+29)&31);e=2+((a-1)&31);}
    }else if a && d {e=0;}
    else if a!=1 && d!=1 {e=1;}
    if prev {
        if !hevc_bypass(b) {return a;}
        if !hevc_bypass(b) {return d;}
        return e;
    }
    if a>d {let t=a;a=d;d=t;}
    if a>e {let t=a;a=e;e=t;}
    if d>e {let t=d;d=e;e=t;}
    let v=hevc_bypass_n(b,5);
    if v>=a {v=v+1;}if v>=d {v=v+1;}if v>=e {v=v+1;}
    return v;
}
fn hevc_intra_modes(b,x,y,lg,split) {
    let count=1+3*split;let size=1<<(lg-split);
    let flags=0;let i=0;
    while i<count {flags=flags|(hevc_bin(b,17)<<i);i=i+1;}
    i=0;
    while i<count {
        let u=x+(i&1)*size;let v=y+(i>>1)*size;
        let mode=hevc_intra_luma_mode(b,u,v,(flags>>i)&1);
        let row=0;
        while row<size {
            let m=hevc_meta(b,u,v+row);let col=0;
            while col<size {
                store8(m+2,load8(m+2)|16|(col==0)|((row==0)<<1));
                store8(m+4,mode);m=m+8;col=col+4;
            }
            row=row+4;
        }
        i=i+1;
    }
    let ymode=load8(hevc_meta(b,x,y)+4);
    if !hevc_bin(b,18) {return ymode;}
    let code=hevc_bypass_n(b,2);let mode=0;
    if code==1 {mode=26;}else if code==2 {mode=10;}else if code==3 {mode=1;}
    if mode==ymode {return 34;}
    return mode;
}

// Reference line indexed about the top-left corner at p[0]. Negative
// indices run down the left column and positive indices along the top row.
// Substitute from bottom-left towards top-right as required by 8.4.4.2.2.
fn hevc_border(b,c,x,y,n,p) {
    let sc=c!=0;let constrained=load64(b+328);
    let defer=hevc_deferred(b) && !constrained;
    let i=-2*n;let first=1;let value=1<<(hevc_depth(b)-1);
    let stride=2*hevc_stride(b,c);let base=hevc_dst(b,c,x,y);
    while i<=2*n {
        let u=-1;let v=-1;
        if i<0 {v=-1-i;}else {u=i-1;}
        let m=hevc_meta(b,(x+u)<<sc,(y+v)<<sc);
        if m && load8(m+5) && (!constrained || (load8(m+2)&16)) {
            if defer && load8(m+5)==1 && !(load8(m+2)&16) {
                let span=i;if i>0 {span=2*n+1-i;}
                hevc_ip_border_block(b,m,(x+u)<<sc,(y+v)<<sc,span<<sc);
            }
            value=hevc_get16(base+stride*v+2*u);
            if first {
                let j=-2*n;
                while j<i {store64(p+8*j,value);j=j+1;}
                first=0;
            }
        }
        store64(p+8*i,value);i=i+1;
    }
    return p;
}
fn hevc_abs(v) {if v<0 {return -v;}return v;}
fn hevc_smooth(b,p,n,mode) {
    if n==4 || mode==1 {return p;}
    let threshold=0;
    if n==8 {threshold=7;}else if n==16 {threshold=1;}
    if vid_min(hevc_abs(mode-10),hevc_abs(mode-26))<=threshold {return p;}
    let mid=load64(p);let limit=1<<(hevc_depth(b)-5);
    if n==32 && load64(b+144) &&
       hevc_abs(mid+load64(p+512)-2*load64(p+256))<limit &&
       hevc_abs(mid+load64(p-512)-2*load64(p-256))<limit {
        let top=load64(p+512);let left=load64(p-512);let i=1;
        while i<64 {
            store64(p+8*i,((64-i)*mid+i*top+32)>>6);
            store64(p-8*i,((64-i)*mid+i*left+32)>>6);
            i=i+1;
        }
    }else {
        let prev=load64(p-16*n);let i=1-2*n;
        while i<2*n {
            let v=load64(p+8*i);
            store64(p+8*i,(prev+2*v+load64(p+8*i+8)+2)>>2);
            prev=v;i=i+1;
        }
    }
    return p;
}
fn hevc_planar(dst,s,p,n,lg) {
    let right=load64(p+8*(n+1));let bottom=load64(p-8*(n+1));
    let y=0;
    while y<n {
        let left=load64(p-8*(y+1));let row=(n-1)*left+right+(y+1)*bottom+n;
        let x=0;
        while x<n {
            let value=(row+(n-1-y)*load64(p+8*(x+1)))>>(lg+1);
            hevc_put16(dst+2*x,value);row=row+right-left;x=x+1;
        }
        dst=dst+s;y=y+1;
    }
    return 1;
}
fn hevc_dc(dst,s,p,n,lg,filter) {
    let sum=n;let i=1;
    while i<=n {sum=sum+load64(p+8*i)+load64(p-8*i);i=i+1;}
    let dc=sum>>(lg+1);
    let packed=dc*0x0001000100010001;
    let row=dst;i=0;
    while i<n {
        let x=0;
        while x<n {store64(row+2*x,packed);x=x+4;}
        row=row+s;i=i+1;
    }
    if filter {
        hevc_put16(dst,(load64(p-8)+2*dc+load64(p+8)+2)>>2);
        i=1;
        while i<n {
            hevc_put16(dst+2*i,(load64(p+8*(i+1))+3*dc+2)>>2);
            hevc_put16(dst+s*i,(load64(p-8*(i+1))+3*dc+2)>>2);
            i=i+1;
        }
    }
    return 1;
}
// Use the same interpolation for both directions by transposing the
// output strides and exchanging the main and side reference samples.
fn hevc_angular(b,dst,s,p,n,mode,filter) {
    let step=2;let d=8;let k=mode-26;
    if mode<18 {step=s;s=2;d=-8;k=10-mode;}
    let angle=load8("0259=AEJP"+hevc_abs(k))-48;
    let ref=b+36864;let i=0;
    while i<=2*n {store64(ref+8*i,load64(p+d*i));i=i+1;}
    if k<0 {
        let inv=(8192+(angle>>1))/angle;
        angle=-angle;i=-1;
        while i>((n*angle)>>5) {
            store64(ref+8*i,load64(p-d*((128-i*inv)>>8)));i=i-1;
        }
    }
    let y=0;
    while y<n {
        let pos=(y+1)*angle;let f=pos&31;let row=ref+8*((pos>>5)+1);
        let x=0;
        while x<n {
            let v=load64(row);
            if f {v=((32-f)*v+f*load64(row+8)+16)>>5;}
            hevc_put16(dst+x*step,v);row=row+8;x=x+1;
        }
        if filter && !angle {
            let v=load64(p+d)+((load64(p-d*(y+1))-load64(p))>>1);
            hevc_put16(dst,hevc_clip(v,0,(1<<hevc_depth(b))-1));
        }
        y=y+1;dst=dst+s;
    }
    return 1;
}
fn hevc_predict(b,c,x,y,lg,mode) {
    let n=1<<lg;let p=b+35328;
    hevc_border(b,c,x,y,n,p);
    if !c {hevc_smooth(b,p,n,mode);}
    let dst=hevc_dst(b,c,x,y);let stride=2*hevc_stride(b,c);
    if !mode {return hevc_planar(dst,stride,p,n,lg);}
    if mode==1 {return hevc_dc(dst,stride,p,n,lg,!c && n<32);}
    return hevc_angular(b,dst,stride,p,n,mode,!c && n<32);
}
