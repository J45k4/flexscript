import "core.flex";
import "png-inflate.flex";
import "png-encode.flex";

// State contains bits per pixel, palette size, tRNS, first IDAT, total IDAT
// bytes and IHDR, then 256 packed RGBA entries at +64 and a CRC table at +1088.
fn im_png_bits(color,depth) {
    if color==0 || color==3 {
        if depth==1 || depth==2 || depth==4 || depth==8 {return depth;}
        if color==0 && depth==16 {return 16;}
    }else if depth==8 || depth==16 {
        if color==2 {return depth*3;}
        if color==4 {return depth*2;}
        if color==6 {return depth*4;}
    }
    return 0;
}

fn im_png_palette(s,color,depth,p,n) {
    if load64(s+8) || load64(s+16) || load64(s+24) || color==0 || color==4 {return 0;}
    if !n || n%3 || n>768 || (color==3 && n/3>(1<<depth)) {return 0;}
    let i=0;
    while i<n/3 {
        let rgb=load8(p)|(load8(p+1)<<8)|(load8(p+2)<<16);
        bytes_store32(s+64+i*4,rgb|0xff000000);p=p+3;i=i+1;
    }
    store64(s+8,i);return 1;
}

fn im_png_transparency(s,color,depth,p,n) {
    if load64(s+16) || load64(s+24) {return 0;}
    if color==3 {
        if !n || n>load64(s+8) {return 0;}
        let i=0;while i<n {store8(s+67+i*4,load8(p+i));i=i+1;}
    }else if color==0 {
        if n!=2 || im_be16(p)>=(1<<depth) {return 0;}
        if depth<16 {store8(s+67+im_be16(p)*4,0);}
    }else if color==2 {
        let max=1<<depth;
        if n!=6 || im_be16(p)>=max || im_be16(p+2)>=max || im_be16(p+4)>=max {return 0;}
    }else {return 0;}
    store64(s+16,p);return 1;
}

fn im_png_chunks(c,p,n,s) {
    if p<=0 || n<33 || n>67108864 || load64(p)!=0x0a1a0a0d474e5089 {
        return im_fail(c,"Invalid PNG signature or size");
    }
    let table=im_png_crc_table(s+1088);
    if im_be32(p+8)!=13 || im_be32(p+12)!=0x49484452 || im_png_crc(table,p+12,17)!=im_be32(p+29) {
        return im_fail(c,"Invalid PNG header");
    }
    let hdr=p+16;let w=im_be32(hdr);let h=im_be32(hdr+4);
    if !im_valid(w,h) {return im_fail(c,"Invalid PNG dimensions or more than 40 megapixels");}
    let depth=load8(hdr+8);let color=load8(hdr+9);let bits=im_png_bits(color,depth);
    if !bits || load8(hdr+10) || load8(hdr+11) || load8(hdr+12)>1 {
        return im_fail(c,"Invalid PNG color type, depth or method");
    }
    store64(s,bits);store64(s+40,hdr);
    // Grayscale up to eight bits can use the same packed-sample lookup as PLTE.
    if !color && depth<=8 {
        let count=1<<depth;let i=0;
        while i<count {
            bytes_store32(s+64+i*4,0xff000000|((i*255/(count-1))*0x010101));i=i+1;
        }
        store64(s+8,count);
    }
    let pos=33;let finished=0;
    while pos<=n-12 {
        let len=im_be32(p+pos);let tag=p+pos+4;let data=tag+4;
        if len>n-pos-12 {return im_fail(c,"Truncated PNG chunk");}
        if im_png_crc(table,tag,len+4)!=im_be32(data+len) {return im_fail(c,"PNG chunk CRC mismatch");}
        let kind=im_be32(tag);
        if kind==0x49444154 {
            // IDAT chunks form one consecutive zlib stream, possibly split
            // in the middle of any header, code, sample or checksum.
            if finished || (color==3 && !load64(s+8)) {return im_fail(c,"Invalid PNG IDAT order");}
            if !load64(s+24) {store64(s+24,p+pos);}
            store64(s+32,load64(s+32)+len);
        }else if kind==0x504c5445 {
            if !im_png_palette(s,color,depth,data,len) {return im_fail(c,"Invalid PNG palette");}
        }else if kind==0x74524e53 {
            if !im_png_transparency(s,color,depth,data,len) {return im_fail(c,"Invalid PNG transparency");}
        }else if kind==0x49454e44 {
            if len || pos+12!=n || !load64(s+32) {return im_fail(c,"Invalid PNG end or missing IDAT");}
            return 1;
        }else {
            if !(load8(tag)&32) {return im_fail(c,"Unknown or repeated critical PNG chunk");}
            let i=0;
            while i<4 {
                let letter=load8(tag+i)|32;
                if letter<97 || letter>122 {return im_fail(c,"Invalid PNG chunk name");}
                i=i+1;
            }
            if load64(s+24) {finished=1;}
        }
        pos=pos+12+len;
    }
    return im_fail(c,"Missing PNG end chunk");
}

fn im_png_read_idat(c,s,raw,size) {
    let chunk=load64(s+24);let n=load64(s+32);
    if im_be32(chunk)==n {return im_png_inflate(c,chunk+8,n,raw,size);}
    let z=alloc(n);if z<=0 {return im_fail(c,"Cannot allocate PNG compressed data");}
    let at=0;
    while at<n {
        let len=im_be32(chunk);
        bytes_copy(z+at,chunk+8,len);at=at+len;chunk=chunk+len+12;
    }
    let ok=im_png_inflate(c,z,n,raw,size);syscall(11,z,n,0,0,0,0);return ok;
}

// R,B,G,A in four independent 16-bit lanes. With lo=min(left,up) and
// hi=max(left,up), Paeth selects hi when 3*corner <= 2*lo + hi and lo
// when 3*corner >= 2*hi + lo. Otherwise it selects the corner. Both ties
// prefer the endpoint. The 1024 bias keeps all four comparisons unsigned
// and the 8-bit gap between samples absorbs carries.
fn im_png_lanes(v) {return (v&0x00ff00ff)|((v&0xff00ff00)<<24);}
fn im_png_paeth4(left,up,corner) {
    let bit=0x0400040004000400;
    let swap=(left^up)&((((up+bit-left)&bit)>>10)*255);
    let hi=left^swap;let lo=up^swap;
    let middle=bit+left+up-3*corner;
    let above=(((middle+lo)&bit)>>10)*255;
    let below=(((2*bit-middle-hi)&bit)>>10)*255;
    return corner^((corner^hi)&above)^((corner^lo)&below);
}
fn im_png_unfilter(kind,row,prev,n,unit) {
    if kind>4 {return 0;}
    if !kind || (!prev && kind==2) {return 1;}
    if !prev && kind==4 {kind=1;}
    let i=0;
    if kind==1 {
        i=unit;while i<n {store8(row+i,load8(row+i)+load8(row+i-unit));i=i+1;}
    }else if kind==2 {
        while i<n {store8(row+i,load8(row+i)+load8(prev+i));i=i+1;}
    }else if kind==3 {
        if prev {
            while i<unit {store8(row+i,load8(row+i)+(load8(prev+i)>>1));i=i+1;}
            while i<n {
                store8(row+i,load8(row+i)+((load8(row+i-unit)+load8(prev+i))>>1));i=i+1;
            }
        }else {
            i=unit;while i<n {store8(row+i,load8(row+i)+(load8(row+i-unit)>>1));i=i+1;}
        }
    }else {
        while i<unit {store8(row+i,load8(row+i)+load8(prev+i));i=i+1;}
        if (unit==3 || unit==4) && i<=n-4 {
            let left=im_png_lanes(bytes_load32(row));
            let corner=im_png_lanes(bytes_load32(prev));
            while i<=n-4 {
                let up=im_png_lanes(bytes_load32(prev+i));
                let raw=im_png_lanes(bytes_load32(row+i));
                left=(raw+im_png_paeth4(left,up,corner))&0x00ff00ff00ff00ff;
                let v=(left&0x00ff00ff)|((left>>24)&0xff00ff00);
                if unit==4 {bytes_store32(row+i,v);}
                else {store8(row+i,v);store8(row+i+1,v>>8);store8(row+i+2,v>>16);}
                corner=up;i=i+unit;
            }
        }
        while i<n {
            let predictor=im_png_paeth(load8(row+i-unit),load8(prev+i),load8(prev+i-unit));
            store8(row+i,load8(row+i)+predictor);i=i+1;
        }
    }
    return 1;
}

// Compare 16-bit keys before scaling either color or alpha to eight bits.
fn im_png_wide(row,dst,count,step,color,key) {
    let kr=-1;let kg=-1;let kb=-1;
    if key {
        kr=im_be16(key);kg=kr;kb=kr;
        if color==2 {kg=im_be16(key+2);kb=im_be16(key+4);}
    }
    while count {
        let r=im_be16(row);let g=r;let b=r;let a=255;row=row+2;
        if color&2 {g=im_be16(row);b=im_be16(row+2);row=row+4;}
        if color&4 {a=(im_be16(row)+128)/257;row=row+2;}
        else if r==kr && g==kg && b==kb {a=0;}
        r=(r+128)/257;g=(g+128)/257;b=(b+128)/257;
        bytes_store32(dst,r|(g<<8)|(b<<16)|(a<<24));dst=dst+step;count=count-1;
    }
    return 1;
}

fn im_png_pixels(s,row,dst,count,step,color,depth) {
    let key=load64(s+16);
    if depth==16 {return im_png_wide(row,dst,count,step,color,key);}
    if color==6 {
        if step==4 {bytes_copy(dst,row,count*4);return 1;}
        while count {
            bytes_store32(dst,bytes_load32(row));row=row+4;dst=dst+step;count=count-1;
        }
    }else if color==2 {
        let transparent=-1;
        if key {transparent=im_be16(key)|(im_be16(key+2)<<8)|(im_be16(key+4)<<16);}
        // Two RGB triples fit in one word. Leave at least one pixel for
        // the scalar tail so the eight-byte load stays inside the row.
        if !key && step==4 {
            while count>=3 {
                let pair=load64(row);
                store64(dst,(pair&0xffffff)|((pair&0xffffff000000)<<8)|0xff000000ff000000);
                row=row+6;dst=dst+8;count=count-2;
            }
        }
        while count {
            let rgb=load8(row)|(load8(row+1)<<8)|(load8(row+2)<<16);
            if rgb!=transparent {rgb=rgb|0xff000000;}
            bytes_store32(dst,rgb);row=row+3;dst=dst+step;count=count-1;
        }
    }else if color==4 {
        while count {
            bytes_store32(dst,load8(row)*0x010101|(load8(row+1)<<24));
            row=row+2;dst=dst+step;count=count-1;
        }
    }else {
        let mask=(1<<depth)-1;let colors=load64(s+8);let bit=0;
        while count {
            let index=(load8(row+(bit>>3))>>(8-depth-(bit&7)))&mask;
            if index>=colors {return 0;}
            bytes_store32(dst,bytes_load32(s+64+index*4));bit=bit+depth;dst=dst+step;count=count-1;
        }
    }
    return 1;
}

// Packed x origin, y origin, x step, y step (low byte first). Pass zero is
// the non-interlaced image. An empty Adam7 pass has no filter bytes.
fn im_png_pass(pass) {
    if pass==0 {return 0x01010000;}if pass==1 {return 0x08080000;}
    if pass==2 {return 0x08080004;}if pass==3 {return 0x08040400;}
    if pass==4 {return 0x04040002;}if pass==5 {return 0x04020200;}
    if pass==6 {return 0x02020001;}return 0x02010100;
}

// The same traversal computes the exact inflate bound and reads the rows.
// Each pixel contributes at most eight sample bytes and one filter byte.
fn im_png_scan(s,raw,image) {
    let hdr=load64(s+40);let w=im_be32(hdr);let h=im_be32(hdr+4);
    let depth=load8(hdr+8);let color=load8(hdr+9);let bits=load64(s);
    let pass=0;let limit=1;if load8(hdr+12) {pass=1;limit=8;}
    let at=0;
    while pass<limit {
        let pattern=im_png_pass(pass);let x=pattern&255;let y=(pattern>>8)&255;
        let dx=(pattern>>16)&255;let dy=pattern>>24;
        if x<w && y<h {
            let count=(w-x+dx-1)/dx;let n=(count*bits+7)>>3;
            if !raw {at=at+((h-y+dy-1)/dy)*(n+1);}
            else {
                let prev=0;
                while y<h {
                    let row=raw+at+1;let dst=image_pixels(image)+(y*w+x)*4;
                    if !im_png_unfilter(load8(row-1),row,prev,n,(bits+7)>>3) {return 0;}
                    if !im_png_pixels(s,row,dst,count,dx*4,color,depth) {return 0;}
                    prev=row;at=at+n+1;y=y+dy;
                }
            }
        }
        pass=pass+1;
    }
    return at;
}

fn im_decode_png(c,p,n) {
    if c<=0 {return 0;}im_ok(c);
    let s=alloc(2112);if s<=0 {return im_fail(c,"Cannot allocate PNG decoder");}
    let image=0;
    if im_png_chunks(c,p,n,s) {
        let size=im_png_scan(s,0,0);let raw=alloc(size);
        if raw<=0 {im_fail(c,"Cannot allocate PNG scanlines");}
        else {
            if im_png_read_idat(c,s,raw,size) {
                let hdr=load64(s+40);
                image=image_create(c,im_be32(hdr),im_be32(hdr+4),load8(hdr+9)>=4 || load64(s+16));
                if image && im_png_scan(s,raw,image)!=size {
                    image_free(image);image=im_fail(c,"Invalid PNG row filter or palette index");
                }
            }
            syscall(11,raw,size,0,0,0,0);
        }
    }
    syscall(11,s,2112,0,0,0,0);return image;
}
