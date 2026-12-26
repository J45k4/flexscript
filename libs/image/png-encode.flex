import "png-deflate.flex";

fn im_png_magnitude(value) {
    let delta=((value+128)&255)-128;
    if delta<0 {return -delta;}return delta;
}

// Compare absolute signed residuals for all five PNG predictors. Sample
// evenly spaced 64-byte spans on wide rows to bound the selection work.
fn im_png_choose_filter(row,prev,n) {
    let none=0;let sub=0;let up=0;let average=0;let paeth=0;
    let i=0;let skip=((n-1)/2048)*64;
    while i<n {
        let value=load8(row+i);let left=0;let above=0;let corner=0;
        if i>=4 {left=load8(row+i-4);}
        if prev {
            above=load8(prev+i);if i>=4 {corner=load8(prev+i-4);}
        }
        none=none+im_png_magnitude(value);
        sub=sub+im_png_magnitude(value-left);
        up=up+im_png_magnitude(value-above);
        average=average+im_png_magnitude(value-((left+above)>>1));
        paeth=paeth+im_png_magnitude(value-im_png_paeth(left,above,corner));
        i=i+1;if !(i&63) {i=i+skip;}
    }
    let kind=0;let score=none;
    if sub<score {score=sub;kind=1;}
    if prev && up<score {score=up;kind=2;}
    if average<score {score=average;kind=3;}
    if prev && paeth<score {kind=4;}
    return kind;
}

fn im_png_filter(row,prev,out,n) {
    if prev && bytes_common_prefix(row,prev,n)==n {
        store8(out,2);bytes_fill(out+1,0,n);return 0;
    }
    let kind=im_png_choose_filter(row,prev,n);store8(out,kind);out=out+1;
    let i=0;
    if !kind {bytes_copy(out,row,n);}
    else if kind==1 {
        bytes_copy(out,row,4);i=4;
        while i<n {store8(out+i,load8(row+i)-load8(row+i-4));i=i+1;}
    }else if kind==2 {
        while i<n {store8(out+i,load8(row+i)-load8(prev+i));i=i+1;}
    }else {
        while i<n {
            let a=0;let b=0;let c=0;
            if i>=4 {a=load8(row+i-4);}
            if prev {b=load8(prev+i);if i>=4 {c=load8(prev+i-4);}}
            let predictor=(a+b)>>1;
            if kind==4 {predictor=im_png_paeth(a,b,c);}
            store8(out+i,load8(row+i)-predictor);i=i+1;
        }
    }
    return 0;
}

fn im_png_chunk(table,chunk,tag,n) {
    im_png_store_be32(chunk,n);im_png_store_be32(chunk+4,tag);
    im_png_store_be32(chunk+n+8,im_png_crc(table,chunk+4,n+4));
    return chunk+n+12;
}

fn im_png_output(c,w,h,z,n,table) {
    let blob=im_blob(c,n+57,1);if !blob {return 0;}
    store64(blob+32,w);store64(blob+40,h);
    let p=image_blob_data(blob);store64(p,0x0a1a0a0d474e5089);
    im_png_store_be32(p+16,w);im_png_store_be32(p+20,h);
    store8(p+24,8);store8(p+25,6);bytes_fill(p+26,0,3);
    im_png_crc_table(table);
    let idat=im_png_chunk(table,p+8,0x49484452,13);
    bytes_copy(idat+8,z,n);
    let end=im_png_chunk(table,idat,0x49444154,n);
    im_png_chunk(table,end,0x49454e44,0);
    return blob;
}

fn image_encode_png(c,image) {
    if c<=0 {return 0;}im_ok(c);
    if image<=0 {return im_fail(c,"Missing PNG source image");}
    let w=image_width(image);let h=image_height(image);let row=image_pixels(image);
    let stride=image_stride(image);let size=load64(image+32);
    if !im_valid(w,h) || row<=0 || stride<4*w || size<4*w || h-1>(size-4*w)/stride {
        return im_fail(c,"Invalid PNG source dimensions or stride");
    }
    let n=h*(w*4+1);
    // At most one five-byte stored-block overhead per 65535 input bytes.
    // Apply the 64 MiB limit to the encoded image, even for larger sources.
    let cap=n+5*((n+65534)/65535)+6;if cap>67108864-57 {cap=67108864-57;}
    let raw=alloc(n);if raw<=0 {return im_fail(c,"Cannot allocate PNG scanlines");}
    let work=alloc(671744+cap);
    if work<=0 {syscall(11,raw,n,0,0,0,0);return im_fail(c,"Cannot allocate PNG encoder");}
    let prev=0;let y=0;
    while y<h {
        im_png_filter(row,prev,raw+y*(4*w+1),w*4);prev=row;row=row+stride;y=y+1;
    }
    let z=work+671744;let length=im_png_deflate(raw,n,z,cap,work);
    syscall(11,raw,n,0,0,0,0);
    let blob=0;
    if length {blob=im_png_output(c,w,h,z,length,work);}
    else {im_fail(c,"PNG encoding failed or exceeds 64 MiB");}
    syscall(11,work,671744+cap,0,0,0,0);return blob;
}
