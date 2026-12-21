// OCIO-baked .cube look or display transform. Two 64-byte records hold a
// red-fastest 3D grid and an optional 1D input shaper. Each has a size,
// signed Q16 RGB lower and upper bounds, and an array of signed Q16 triples.
import "io.flex";

fn comp_lut_free(lut) {
    if lut>0 {
        let n=load64(lut);
        comp__release(load64(lut+56),n*n*n*24);
        comp__release(load64(lut+120),load64(lut+64)*24);
        comp__release(lut,128);
    }
    return 0;
}

fn comp__spaces(p,end) {
    while p<end && (load8(p)==32 || load8(p)==9 || load8(p)==13) {p=p+1;}
    return p;
}

fn comp__token(p,end) {
    while p<end && load8(p)!=32 && load8(p)!=9 && load8(p)!=13 {p=p+1;}
    return p;
}

fn comp__keyword(p,end,word) {
    let n=comp__len(word,32);
    return end-p==n && bytes_common_prefix(p,word,n)==n;
}

// Retain 13 significant decimal digits. The sentinel is outside the
// supported domain of +/-65536 scene-linear units, including LUT outputs.
fn comp__number(p,end) {
    let invalid=0x7fffffffffffffff;
    if p>=end {return invalid;}
    let sign=1;
    if load8(p)==45 {sign=-1;p=p+1;}
    else if load8(p)==43 {p=p+1;}
    let digits=0;let point=0;let exp=0;let n=0;
    while p<end && load8(p)!=101 && load8(p)!=69 {
        let ch=load8(p);
        if ch==46 && !point {point=1;}
        else if ch>=48 && ch<=57 {
            digits=digits+1;
            if n<1000000000000 {n=n*10+ch-48;}else {exp=exp+1;}
            exp=exp-point;
        }else {return invalid;}
        p=p+1;
    }
    if !digits {return invalid;}
    if p<end {
        p=p+1;let esign=1;
        if p<end && load8(p)==45 {esign=-1;p=p+1;}
        else if p<end && load8(p)==43 {p=p+1;}
        if p>=end {return invalid;}
        let exponent=0;
        while p<end {
            let digit=load8(p)-48;
            if digit<0 || digit>9 || exponent>99 {return invalid;}
            exponent=exponent*10+digit;p=p+1;
        }
        exp=exp+esign*exponent;
    }
    if !n || exp< -18 {return 0;}
    if exp>4 {return invalid;}
    while exp>0 {
        if n>6553 {return invalid;}
        n=n*10;exp=exp-1;
    }
    let d=1;
    while exp<0 {d=d*10;exp=exp+1;}
    n=((n<<16)+(d>>1))/d;
    if n>4294967296 {return invalid;}
    return n*sign;
}

fn comp__numbers(p,end,dst,count) {
    let i=0;
    while i<count {
        p=comp__spaces(p,end);
        let q=comp__token(p,end);
        let value=comp__number(p,q);
        if value==0x7fffffffffffffff {return 0;}
        store64(dst+8*i,value);i=i+1;p=q;
    }
    return comp__spaces(p,end)==end;
}

fn comp__grid(record,p,end,dimensions) {
    if load64(record) {return 0;}
    let n=0;
    while p<end && load8(p)>=48 && load8(p)<=57 {
        n=n*10+load8(p)-48;
        if n>65536 {return 0;}
        p=p+1;
    }
    if n<2 || comp__spaces(p,end)!=end || (dimensions==3 && n>129) {return 0;}
    let cells=n;
    if dimensions==3 {cells=n*n*n;}
    let data=alloc(cells*24);
    if data<=0 {return 0;}
    store64(record,n);store64(record+56,data);
    return 1;
}

fn comp__range(record,args,stop) {
    if !comp__numbers(args,stop,record+8,2) {return 0;}
    let lo=load64(record+8);let hi=load64(record+16);
    store64(record+16,lo);store64(record+24,lo);
    store64(record+32,hi);store64(record+40,hi);store64(record+48,hi);
    return lo<hi;
}

fn comp__cube_lines(lut,start,end) {
    let filled=0;let cells=0;let bounds=0;let shaper_range=0;
    let shaper=lut+64;let p=start;
    if end-p>=3 && load8(p)==239 && load8(p+1)==187 && load8(p+2)==191 {p=p+3;}
    while p<end {
        let line=p;
        while p<end && load8(p)!=10 && load8(p)!=35 {p=p+1;}
        let stop=p;
        while p<end && load8(p)!=10 {p=p+1;}
        if p<end {p=p+1;}
        line=comp__spaces(line,stop);
        if line<stop {
            let token=comp__token(line,stop);let args=comp__spaces(token,stop);
            if comp__keyword(line,token,"TITLE") {
                if filled {return 0;}
            }else if comp__keyword(line,token,"LUT_3D_SIZE") {
                if filled || !comp__grid(lut,args,stop,3) {return 0;}
                let n=load64(lut);cells=n*n*n;
            }else if comp__keyword(line,token,"LUT_1D_SIZE") {
                if filled || !comp__grid(shaper,args,stop,1) {return 0;}
            }else if comp__keyword(line,token,"DOMAIN_MIN") {
                if filled || (bounds&1) || !comp__numbers(args,stop,lut+8,3) {return 0;}
                bounds=bounds|1;
            }else if comp__keyword(line,token,"DOMAIN_MAX") {
                if filled || (bounds&2) || !comp__numbers(args,stop,lut+32,3) {return 0;}
                bounds=bounds|2;
            }else if comp__keyword(line,token,"LUT_3D_INPUT_RANGE") {
                if filled || bounds || !comp__range(lut,args,stop) {return 0;}
                bounds=7;
            }else if comp__keyword(line,token,"LUT_1D_INPUT_RANGE") {
                if filled || shaper_range || !comp__range(shaper,args,stop) {return 0;}
                shaper_range=1;
            }else {
                let one=load64(shaper);
                if filled>=cells+one {return 0;}
                let dst=load64(lut+56)+(filled-one)*24;
                if filled<one {dst=load64(shaper+56)+filled*24;}
                if !comp__numbers(line,stop,dst,3) {return 0;}
                filled=filled+1;
            }
        }
    }
    if !filled || filled!=cells+load64(shaper) || (!load64(shaper) && shaper_range) {return 0;}
    if !cells && bounds {
        if shaper_range || bounds==7 {return 0;}
        bytes_copy(shaper+8,lut+8,48);
    }
    return load64(lut+8)<load64(lut+32) && load64(lut+16)<load64(lut+40) &&
           load64(lut+24)<load64(lut+48);
}

fn comp_lut_parse(buf,size) {
    if buf<=0 || size<=0 || size>67108864 {return 0;}
    let lut=alloc(128);
    if lut<=0 {return 0;}
    store64(lut+32,65536);store64(lut+40,65536);store64(lut+48,65536);
    bytes_copy(lut+64,lut,64);
    if !comp__cube_lines(lut,buf,buf+size) {return comp_lut_free(lut);}
    return lut;
}

fn comp_lut_load(path) {
    if path<=0 {return 0;}
    let fd=syscall(2,path,0x80000,0,0,0,0);
    if fd<0 {return 0;}
    let lut=0;
    let size=syscall(8,fd,0,2,0,0,0);
    if size>0 && size<=67108864 && !syscall(8,fd,0,0,0,0,0) {
        let buf=alloc(size);
        if buf>0 {
            let done=0;
            while done>=0 && done<size {
                let n=syscall(0,fd,buf+done,size-done,0,0,0);
                if n>0 {done=done+n;}else if n!=-4 {done=-1;}
            }
            if done==size {lut=comp_lut_parse(buf,size);}
            comp__release(buf,size);
        }
    }
    syscall(3,fd,0,0,0,0,0);
    return lut;
}

fn comp__coordinate(value,bounds,n) {
    let lo=load64(bounds);let hi=load64(bounds+24);
    let x=comp__clamp(value,lo,hi);
    let pos=(x-lo)*(n-1);let range=hi-lo;
    if n<=129 {return (pos<<16)/range;}
    return ((pos/range)<<16)+(((pos%range)<<16)/range);
}

fn comp__shape(record,value,channel) {
    let n=load64(record);
    let pos=comp__coordinate(value,record+8+channel*8,n);
    let base=comp__clamp(pos>>16,0,n-2);let t=pos-(base<<16);
    let p=load64(record+56)+base*24+channel*8;
    return (load64(p)*(65536-t)+load64(p+24)*t+32768)>>16;
}

fn comp__tetra(a,b,c,d,x,y,z) {
    return (load64(a)*(65536-x)+load64(b)*(x-y)+load64(c)*(y-z)+load64(d)*z+524288)>>20;
}

fn comp__look(lut,color) {
    let n=load64(lut);
    let x=comp_r(color)<<4;let y=comp_g(color)<<4;let z=comp_b(color)<<4;
    if load64(lut+64) {
        x=comp__shape(lut+64,x,0);y=comp__shape(lut+64,y,1);z=comp__shape(lut+64,z,2);
        if !n {return comp_pack((x+8)>>4,(y+8)>>4,(z+8)>>4);}
    }
    x=comp__coordinate(x,lut+8,n);
    y=comp__coordinate(y,lut+16,n);
    z=comp__coordinate(z,lut+24,n);
    let r=comp__clamp(x>>16,0,n-2);let g=comp__clamp(y>>16,0,n-2);let b=comp__clamp(z>>16,0,n-2);
    let v0=load64(lut+56)+(r+n*(g+n*b))*24;
    x=x-(r<<16);y=y-(g<<16);z=z-(b<<16);
    // Sort fractional coordinates and their strides together. Walk the
    // three corresponding edges to select one of six tetrahedra.
    let sx=24;let sy=24*n;let sz=24*n*n;
    if x<y {let t=x;x=y;y=t;t=sx;sx=sy;sy=t;}
    if y<z {let t=y;y=z;z=t;t=sy;sy=sz;sz=t;}
    if x<y {let t=x;x=y;y=t;t=sx;sx=sy;sy=t;}
    let v1=v0+sx;let v2=v1+sy;let v3=v2+sz;
    return comp_pack(comp__tetra(v0,v1,v2,v3,x,y,z),
                     comp__tetra(v0+8,v1+8,v2+8,v3+8,x,y,z),
                     comp__tetra(v0+16,v1+16,v2+16,v3+16,x,y,z));
}

fn comp_lut_apply(w,h,src,dst,lut) {
    if !comp__size(w,h) || src<=0 || dst<=0 || lut<=0 {return 0;}
    let i=0;
    while i<w*h*8 {
        store64(dst+i,comp__look(lut,load64(src+i)));i=i+8;
    }
    return 1;
}
