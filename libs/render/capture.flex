// Pure-Flexscript OpenGL framebuffer readback and uncompressed RGB PNG writer
// with optional HiDPI integer box-averaging downsampling.

global render__crc_table=0;

fn render__put_be32(dst,v) {
    store8(dst,(v>>24)&255);store8(dst+1,(v>>16)&255);
    store8(dst+2,(v>>8)&255);store8(dst+3,v&255);
}

fn render__copy(dst,src,len) {
    let i=0;while i<len {store8(dst+i,load8(src+i));i=i+1;}
}

fn render__crc32(data,len) {
    if !render__crc_table {
        render__crc_table=alloc(1024);
        if render__crc_table>0 {
            let n=0;while n<256 {
                let c=n;let k=0;
                while k<8 {
                    if c&1 {c=(c>>1)^0xedb88320;}else {c=c>>1;}
                    k=k+1;
                }
                gui__put32(render__crc_table+n*4,c);
                n=n+1;
            }
        }
    }
    let crc=0xffffffff;
    if render__crc_table>0 {
        let i=0;while i<len {
            let entry=render__crc_table+(((crc^load8(data+i))&255)*4);
            crc=((crc>>8)^gui__u32(entry))&0xffffffff;
            i=i+1;
        }
    }
    return (crc^0xffffffff)&0xffffffff;
}

fn render__write_file(path,data,len) {
    let fd=syscall(2,path,0x80241,420,0,0,0);
    if fd<0 {return 0;}
    let pos=0;
    while pos<len {
        let n=syscall(1,fd,data+pos,len-pos,0,0,0);
        if n==-4 {}
        else if n<=0 {syscall(3,fd,0,0,0,0,0);return 0;}
        else {pos=pos+n;}
    }
    syscall(3,fd,0,0,0,0,0);
    return 1;
}

fn render_write_png_rgba(path,rgba,w,h,max_w,max_h,out_dims) {
    if !path || !rgba || w<=0 || h<=0 {return 0;}
    let step=1;
    if max_w>0 && max_h>0 {
        while (w/step>max_w || h/step>max_h) && step<w && step<h {step=step+1;}
    }
    let ow=w/step;let oh=h/step;
    if ow<=0 || oh<=0 {return 0;}
    if out_dims {store64(out_dims,ow);store64(out_dims+8,oh);}
    let row_bytes=1+ow*3;
    let raw_len=row_bytes*oh;
    let raw=alloc(raw_len);
    if raw<=0 {return 0;}
    // Flip OpenGL bottom-up RGBA into top-down PNG filter-0 RGB scanlines & compute Adler-32.
    let s1=1;let s2=0;let samples=step*step;
    let y=0;
    while y<oh {
        let dst=raw+y*row_bytes;
        store8(dst,0);
        s2=(s2+s1)%65521;
        let x=0;let di=1;
        if step==1 {
            let src_row=rgba+(h-1-y)*w*4;
            while x<ow {
                let p=src_row+x*4;
                let r=load8(p);let g=load8(p+1);let b=load8(p+2);
                store8(dst+di,r);store8(dst+di+1,g);store8(dst+di+2,b);
                s1=(s1+r)%65521;s2=(s2+s1)%65521;
                s1=(s1+g)%65521;s2=(s2+s1)%65521;
                s1=(s1+b)%65521;s2=(s2+s1)%65521;
                di=di+3;x=x+1;
            }
        }else {
            let sy0=y*step;
            while x<ow {
                let sx0=x*step;
                let sr=0;let sg=0;let sb=0;let dy=0;
                while dy<step {
                    let src_row=rgba+(h-1-(sy0+dy))*w*4;
                    let dx=0;
                    while dx<step {
                        let p=src_row+(sx0+dx)*4;
                        sr=sr+load8(p);sg=sg+load8(p+1);sb=sb+load8(p+2);
                        dx=dx+1;
                    }
                    dy=dy+1;
                }
                let r=sr/samples;let g=sg/samples;let b=sb/samples;
                store8(dst+di,r);store8(dst+di+1,g);store8(dst+di+2,b);
                s1=(s1+r)%65521;s2=(s2+s1)%65521;
                s1=(s1+g)%65521;s2=(s2+s1)%65521;
                s1=(s1+b)%65521;s2=(s2+s1)%65521;
                di=di+3;x=x+1;
            }
        }
        y=y+1;
    }
    let blocks=(raw_len+65534)/65535;if blocks<1 {blocks=1;}
    let zlib_len=2+blocks*5+raw_len+4;
    let png_len=8+25+12+zlib_len+12;
    let png=alloc(png_len);
    if png<=0 {syscall(11,raw,raw_len,0,0,0,0);return 0;}
    let c=0;
    // PNG signature
    store8(png,137);store8(png+1,80);store8(png+2,78);store8(png+3,71);
    store8(png+4,13);store8(png+5,10);store8(png+6,26);store8(png+7,10);
    c=8;
    // IHDR
    render__put_be32(png+c,13);c=c+4;
    let ihdr=png+c;
    store8(png+c,73);store8(png+c+1,72);store8(png+c+2,68);store8(png+c+3,82);c=c+4;
    render__put_be32(png+c,ow);c=c+4;
    render__put_be32(png+c,oh);c=c+4;
    store8(png+c,8);store8(png+c+1,2);store8(png+c+2,0);store8(png+c+3,0);store8(png+c+4,0);c=c+5;
    render__put_be32(png+c,render__crc32(ihdr,17));c=c+4;
    // IDAT (stored DEFLATE zlib stream)
    render__put_be32(png+c,zlib_len);c=c+4;
    let idat=png+c;
    store8(png+c,73);store8(png+c+1,68);store8(png+c+2,65);store8(png+c+3,84);c=c+4;
    store8(png+c,0x78);store8(png+c+1,0x01);c=c+2;
    let pos=0;
    while pos<raw_len {
        let rem=raw_len-pos;
        let chunk=rem;if chunk>65535 {chunk=65535;}
        let fin=0;if pos+chunk>=raw_len {fin=1;}
        let nlen=(chunk^0xffff)&0xffff;
        store8(png+c,fin);
        store8(png+c+1,chunk&255);store8(png+c+2,(chunk>>8)&255);
        store8(png+c+3,nlen&255);store8(png+c+4,(nlen>>8)&255);
        c=c+5;
        render__copy(png+c,raw+pos,chunk);
        c=c+chunk;pos=pos+chunk;
    }
    let adler=((s2<<16)|s1)&0xffffffff;
    render__put_be32(png+c,adler);c=c+4;
    render__put_be32(png+c,render__crc32(idat,4+zlib_len));c=c+4;
    // IEND
    render__put_be32(png+c,0);c=c+4;
    store8(png+c,73);store8(png+c+1,69);store8(png+c+2,78);store8(png+c+3,68);c=c+4;
    render__put_be32(png+c,0xae426082);c=c+4;
    syscall(11,raw,raw_len,0,0,0,0);
    let ok=render__write_file(path,png,png_len);
    syscall(11,png,png_len,0,0,0,0);
    return ok;
}

fn render_capture_png(d,path,max_w,max_h,out_dims) {
    if !path || !render_live(d) {return 0;}
    let window=load64(d);
    let pw=gui_pixel_width(window);let ph=gui_pixel_height(window);
    if pw<=0 || ph<=0 {return 0;}
    let bytes=pw*ph*4;
    let buf=alloc(bytes);
    if buf<=0 {return 0;}
    render__msaa_resolve(d);
    render_gl(d,"glReadBuffer",0x0405,0,0,0,0,0);
    render_gl(d,"glPixelStorei",0x0d05,1,0,0,0,0);
    let args=gui__zero(alloc(64),64);
    store64(args,0);store64(args+8,0);store64(args+16,pw);store64(args+24,ph);
    store64(args+32,0x1908);store64(args+40,0x1401);store64(args+48,buf);
    ffi_call_words(gui_gl_cached_proc(window,"glReadPixels"),args);
    syscall(11,args,64,0,0,0,0);
    let ok=render_write_png_rgba(path,buf,pw,ph,max_w,max_h,out_dims);
    syscall(11,buf,bytes,0,0,0,0);
    return ok;
}

fn render__append_u64(buf,pos,value) {
    let digits=buf+40;let n=0;
    if value==0 {store8(buf+pos,48);return pos+1;}
    while value>0 && n<20 {store8(digits+n,48+(value%10));value=value/10;n=n+1;}
    while n>0 {n=n-1;store8(buf+pos,load8(digits+n));pos=pos+1;}
    return pos;
}

fn render_capture_ppm(d,path) {
    if !path || !render_live(d) {return gui__fail("Invalid PPM capture target");}
    let window=load64(d);
    let pw=gui_pixel_width(window);let ph=gui_pixel_height(window);
    if pw<1 || ph<1 || pw>8192 || ph>8192 {return gui__fail("Invalid framebuffer dimensions");}
    let bytes=pw*ph*3;let hdr=alloc(64);let p=0;
    store8(hdr+p,80);p=p+1;store8(hdr+p,54);p=p+1;store8(hdr+p,10);p=p+1;
    p=render__append_u64(hdr,p,pw);store8(hdr+p,32);p=p+1;
    p=render__append_u64(hdr,p,ph);store8(hdr+p,10);p=p+1;
    store8(hdr+p,50);p=p+1;store8(hdr+p,53);p=p+1;store8(hdr+p,53);p=p+1;store8(hdr+p,10);p=p+1;
    let total=p+bytes;let out=alloc(total);
    if out<=0 {syscall(11,hdr,64,0,0,0,0);return gui__fail("Cannot allocate PPM capture buffer");}
    bytes_copy(out,hdr,p);syscall(11,hdr,64,0,0,0,0);
    let pixels=out+p;
    if !render_read_rgb8(d,0,0,pw,ph,pixels,bytes) {syscall(11,out,total,0,0,0,0);return 0;}
    let stride=pw*3;let row=alloc(stride);
    if row<=0 {syscall(11,out,total,0,0,0,0);return gui__fail("Cannot allocate PPM row buffer");}
    let y=0;while y<ph/2 {
        let top=pixels+y*stride;let bot=pixels+(ph-y-1)*stride;
        bytes_copy(row,top,stride);bytes_copy(top,bot,stride);bytes_copy(bot,row,stride);y=y+1;
    }
    syscall(11,row,stride,0,0,0,0);
    let ok=render__write_file(path,out,total);
    syscall(11,out,total,0,0,0,0);
    if !ok {return gui__fail("Cannot write PPM capture file");}
    return 1;
}
