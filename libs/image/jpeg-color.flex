// Materialize a progressive plane only when all scans have arrived. Release
// each coefficient array before starting the next plane or allocating RGBA.
fn jpeg_finish_channel(d,t) {
    let size=load64(t+72)/2;let samples=alloc(size);
    if samples<=0 {return im_fail(load64(d+120),"Cannot allocate JPEG sample plane");}
    let src=load64(t+64);let cols=load64(t+48);let rows=load64(t+56);
    let block=d+320;let y=0;
    while y<rows {
        let x=0;
        while x<cols {
            let out=samples+y*cols*64+x*8;
            if !load64(t+104) {
                jpeg_dc_block(jpeg_coeff(src)*load64(t+192),out,cols*8);
            }else {
                let k=0;
                while k<64 {
                    let value=jpeg_coeff(src+k*2)*load64(t+192+k*8);
                    store64(block+load8(d+256+k)*8,value);
                    k=k+1;
                }
                jpeg_idct(block,out,cols*8);
            }
            src=src+128;x=x+1;
        }
        y=y+1;
    }
    syscall(11,load64(t+64),load64(t+72),0,0,0,0);
    store64(t+64,samples);store64(t+72,size);
    return 1;
}

// For 2:1 sampling, output centers lie 1/4 sample on either side of the
// input center. With both axes subsampled combine the filters before
// rounding. Alternate the tie direction and extend the outermost samples.
fn jpeg_double_row(row,near,n,out) {
    let x=0;
    if near {
        let mid=3*load8(row)+load8(near);let prev=mid;
        while x<n {
            let next=mid;
            if x+1<n {next=3*load8(row+x+1)+load8(near+x+1);}
            store8(out+2*x,(3*mid+prev+8)>>4);
            store8(out+2*x+1,(3*mid+next+7)>>4);
            prev=mid;mid=next;x=x+1;
        }
    }else {
        let mid=load8(row);let prev=mid;
        while x<n {
            let next=mid;
            if x+1<n {next=load8(row+x+1);}
            store8(out+2*x,(3*mid+prev+1)>>2);
            store8(out+2*x+1,(3*mid+next+2)>>2);
            prev=mid;mid=next;x=x+1;
        }
    }
    return out;
}
fn jpeg_sample_row(d,t,y,out) {
    let h=load64(t+8);let v=load64(t+16);
    let mh=load64(d+72);let mv=load64(d+80);
    let sy=y*v/mv;let stride=load64(t+48)*8;
    let row=load64(t+64)+sy*stride;
    if h==mh && v==mv {return row;}
    let width=load64(t+32);let near=0;
    if v*2==mv {
        near=row;
        if y&1 {
            if sy+1<load64(t+40) {near=row+stride;}
        }else if sy {near=row-stride;}
    }
    if h*2==mh && (v==mv || near) && width>2 {
        return jpeg_double_row(row,near,width,out);
    }
    let x=0;
    if h==mh {
        if !near {return row;}
        let bias=1+(y&1);
        while x<width {
            store8(out+x,(3*load8(row+x)+load8(near+x)+bias)>>2);
            x=x+1;
        }
    }else {
        // Very narrow channels and larger sampling ratios use replication.
        let w=load64(d+56);
        while x<w {store8(out+x,load8(row+x*h/mh));x=x+1;}
    }
    return out;
}
fn jpeg_color_row(d,out,convert) {
    let w=load64(d+56);let count=load64(d+88);
    let a=load64(d+200);let b=load64(d+208);let c=load64(d+216);let black=load64(d+224);
    let x=0;
    if count==1 {
        while x<w {
            bytes_store32(out+x*4,0xff000000|load8(a+x)*0x010101);
            x=x+1;
        }
        return 0;
    }
    while x<w {
        let red=load8(a+x);let green=load8(b+x);let blue=load8(c+x);
        if convert {
            let y=red;let cb=green-128;let cr=blue-128;
            red=y+((91881*cr+32768)>>16);
            green=y+((32768-22554*cb-46802*cr)>>16);
            blue=y+((116130*cb+32768)>>16);
            if (red|green|blue)& -256 {
                red=jpeg_clip(red);green=jpeg_clip(green);blue=jpeg_clip(blue);
            }
        }
        if count==4 {
            // Adobe uses inverted CMYK. YCCK transforms the complements
            // of the first three stored channels and leaves K alone.
            if convert {red=255-red;green=255-green;blue=255-blue;}
            let k=load8(black+x);
            red=(red*k+127)/255;green=(green*k+127)/255;blue=(blue*k+127)/255;
        }
        bytes_store32(out+x*4,0xff000000|red|(green<<8)|(blue<<16));
        x=x+1;
    }
    return 0;
}
fn jpeg_render(d) {
    let count=load64(d+88);let adobe=load64(d+104);let convert=0;
    if count==3 {
        let rgb=load64(jpeg_component(d,0))==82 && load64(jpeg_component(d,1))==71 &&
                load64(jpeg_component(d,2))==66;
        convert=load64(d+112) || (adobe!=1 && (adobe || !rgb));
    }else if count==4 {convert=adobe==3;}
    let i=0;
    if load64(d+96) {
        while i<count {
            if !jpeg_finish_channel(d,jpeg_component(d,i)) {return 0;}
            i=i+1;
        }
    }
    let c=load64(d+120);let w=load64(d+56);let h=load64(d+64);
    let image=image_create(c,w,h,0);
    if !image {return 0;}
    let scratch=alloc((w+1)*count);
    if scratch<=0 {image_free(image);return im_fail(c,"Cannot allocate JPEG row");}
    let y=0;
    while y<h {
        i=0;
        while i<count {
            let row=jpeg_sample_row(d,jpeg_component(d,i),y,scratch+(w+1)*i);
            store64(d+200+8*i,row);i=i+1;
        }
        jpeg_color_row(d,image_pixels(image)+y*image_stride(image),convert);
        y=y+1;
    }
    syscall(11,scratch,(w+1)*count,0,0,0,0);
    return image;
}
