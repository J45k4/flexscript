// Radiance RGBE environment maps. Owned top-left, row-major signed i64 Q16
// linear RGB triplets. No implicit exposure, gamma or display transform.
import "output.flex";

fn asset_hdr_create(width,height) {
    if width<1 || height<1 || width>32767 || height>32767 || width*height>16777216 {return 0;}
    let n=24+width*height*24;let h=alloc(n);if h<=0 {return 0;}return ax_xyz(h,n,width,height);
}
fn asset_hdr_width(h) {if !h {return 0;}return load64(h+8);}
fn asset_hdr_height(h) {if !h {return 0;}return load64(h+16);}
fn asset_hdr_pixels(h) {if !h {return 0;}return h+24;}
fn asset_hdr_pixel(h,x,y) {
    if !h || x<0 || y<0 || x>=load64(h+8) || y>=load64(h+16) {return 0;}
    return h+24+24*(x+y*load64(h+8));
}
fn asset_hdr_free(h) {if h {ax_drop(h,load64(h));}return 0;}
fn ah_line(r) {
    let p=load64(r);let end=load64(r+8);let q=p;
    while q<end && q-p<=4096 && load8(q)!=10 && load8(q) {q=q+1;}
    if q==end || q-p>4096 || load8(q)!=10 {return 0;}
    store64(r,q+1);store8(q,0);if q>p && load8(q-1)==13 {store8(q-1,0);}return p;
}
// Return signed axis codes. X increases to the right, Y increases up.
fn ah_axis(cursor,size) {
    let p=load64(cursor);while load8(p)==32 || load8(p)==9 {p=p+1;}
    if load8(p)!=45 && load8(p)!=43 {return 0;}
    let c=load8(p+1);if c!=88 && c!=89 {return 0;}
    let code=c-87;if load8(p)==45 {code=-code;}p=p+2;
    if load8(p)!=32 && load8(p)!=9 {return 0;}
    while load8(p)==32 || load8(p)==9 {p=p+1;}
    let n=0;while ax_digit(load8(p)) {n=n*10+load8(p)-48;if n>32767 {return 0;}p=p+1;}
    if !n {return 0;}store64(cursor,p);store64(size,n);return code;
}
fn ah_header(r) {
    let line=ah_line(r);
    if !ax_same(line,"#?RADIANCE") && !ax_same(line,"#?RGBE") {return 0;}
    let format=0;let count=0;line=ah_line(r);
    while line && load8(line) {
        if ax_starts(line,"FORMAT=") {if !ax_same(line,"FORMAT=32-bit_rle_rgbe") {return 0;}format=1;}
        count=count+1;if count>256 {return 0;}line=ah_line(r);
    }
    if !format || !line {return 0;}
    line=ah_line(r);if !line {return 0;}
    store64(r+16,line);
    let a=ah_axis(r+16,r+24);let b=ah_axis(r+16,r+32);
    if !a || !b || ax_abs(a)==ax_abs(b) {return 0;}
    let p=load64(r+16);while load8(p)==32 || load8(p)==9 {p=p+1;}
    if load8(p) {return 0;}
    store64(r+40,a);store64(r+48,b);
    let h=load64(r+24);let w=load64(r+32);
    if ax_abs(a)==1 {return asset_hdr_create(h,w);}return asset_hdr_create(w,h);
}
fn ah_rle(r,row,width) {
    let p=load64(r);let end=load64(r+8);let channel=0;
    while channel<4 {
        let i=0;
        while i<width {
            if p==end {return 0;}let code=load8(p);p=p+1;if !code {return 0;}
            if code>128 {
                let n=code-128;if n>width-i || p==end {return 0;}
                let c=load8(p);p=p+1;
                while n {store8(row+4*i+channel,c);n=n-1;i=i+1;}
            }else {
                if code>width-i || code>end-p {return 0;}
                while code {store8(row+4*i+channel,load8(p));p=p+1;code=code-1;i=i+1;}
            }
        }
        channel=channel+1;
    }
    store64(r,p);return 1;
}
fn ah_row(r,row,width) {
    let p=load64(r);let end=load64(r+8);if end-p<4 {return 0;}
    if width>=8 && load8(p)==2 && load8(p+1)==2 && load8(p+2)<128 {
        if load8(p+2)*256+load8(p+3)!=width {return 0;}
        store64(r,p+4);return ah_rle(r,row,width);
    }
    let i=0;let shift=0;
    while i<width {
        if end-p<4 {return 0;}
        if load8(p)==1 && load8(p+1)==1 && load8(p+2)==1 {
            if !i || shift>24 {return 0;}
            let n=load8(p+3)<<shift;if n>width-i {return 0;}
            while n {ax_copy(row+4*i,row+4*i-4,4);n=n-1;i=i+1;}
            shift=shift+8;
        }else {ax_copy(row+4*i,p,4);i=i+1;shift=0;}
        p=p+4;
    }
    store64(r,p);return 1;
}
fn ah_decode(dst,p) {
    let e=load8(p+3);if !e {ax_xyz(dst,0,0,0);return 1;}
    let k=0;
    while k<3 {
        let c=load8(p+k);let x=0;
        if e>=120 {
            if e>166 {return 0;}x=c<<(e-120);
        }else if e>=112 {x=ax_round(c,1<<(120-e));}
        if x>70368744177663 {return 0;}store64(dst+8*k,x);k=k+1;
    }
    return 1;
}
fn ah_import(pool,file) {
    let r=ax_take(pool,56);if !r {return 0;}
    store64(r,load64(file));store64(r+8,load64(file)+load64(file+8));
    let image=ah_header(r);if !image {return 0;}
    let count=load64(r+24);let width=load64(r+32);
    let row=ax_take(pool,width*4);if !row {return asset_hdr_free(image);}
    let i=0;while i<count {
        if !ah_row(r,row,width) {return asset_hdr_free(image);}
        let j=0;while j<width {
            let outer=i;let inner=j;
            if load64(r+40)== -1 || load64(r+40)==2 {outer=count-i-1;}
            if load64(r+48)== -1 || load64(r+48)==2 {inner=width-j-1;}
            let x=inner;let y=outer;if ax_abs(load64(r+40))==1 {x=outer;y=inner;}
            if !ah_decode(asset_hdr_pixel(image,x,y),row+4*j) {return asset_hdr_free(image);}j=j+1;
        }
        i=i+1;
    }
    if load64(r)!=load64(r+8) {return asset_hdr_free(image);}return image;
}
fn asset_hdr_read(path) {
    let pool=ax_pool();if !pool {return 0;}
    let file=ax_read(pool,path);let image=0;if file {image=ah_import(pool,file);}ax_release(pool);return image;
}
fn ah_encode(dst,p) {
    let peak=0;let i=0;
    while i<3 {let v=load64(p+8*i);if v<0 || v>70368744177663 {return 0;}peak=ax_max(peak,v);i=i+1;}
    if !peak {store8(dst,0);store8(dst+1,0);store8(dst+2,0);store8(dst+3,0);return 1;}
    let shift=0;
    while peak>=256 {peak=peak>>1;shift=shift+1;}
    while peak<128 {peak=peak<<1;shift=shift-1;}
    i=0;while i<3 {
        let v=load64(p+8*i);
        if shift>=0 {v=v>>shift;}else {v=v<<(-shift);}
        store8(dst+i,v);i=i+1;
    }
    store8(dst+3,120+shift);return 1;
}
fn ah_run(row,i,n) {
    let k=1;while i+k<n && k<127 && load8(row+i)==load8(row+i+k) {k=k+1;}return k;
}
fn ah_write_channel(w,row,n) {
    let i=0;while i<n {
        let run=ah_run(row,i,n);
        if run>=4 {ae_char(w,128+run);ae_char(w,load8(row+i));i=i+run;}else {
            let start=i;i=i+1;while i<n && i-start<128 && ah_run(row,i,n)<4 {i=i+1;}
            ae_char(w,i-start);ae_bytes(w,row+start,i-start);
        }
    }
    return !load64(w+40);
}
fn ah_write(image,w,pool) {
    let width=asset_hdr_width(image);let height=asset_hdr_height(image);
    let row=ax_take(pool,width*5);if !row {return 0;}
    ae_text(w,"#?RADIANCE\nFORMAT=32-bit_rle_rgbe\n\n-Y ");ae_int(w,height);ae_text(w," +X ");ae_int(w,width);ae_char(w,10);
    let j=0;while j<height {
        let i=0;while i<width {
            if !ah_encode(row+4*i,asset_hdr_pixel(image,i,j)) {return 0;}i=i+1;
        }
        if width<8 {ae_bytes(w,row,4*width);}else {
            ae_char(w,2);ae_char(w,2);ae_char(w,width>>8);ae_char(w,width&255);
            let k=0;while k<4 {
                i=0;while i<width {store8(row+4*width+i,load8(row+4*i+k));i=i+1;}
                if !ah_write_channel(w,row+4*width,width) {return 0;}k=k+1;
            }
        }
        j=j+1;
    }
    return !load64(w+40);
}
fn asset_hdr_write(image,path) {
    if !image {return 0;}let pool=ax_pool();if !pool {return 0;}
    let w=ae_open(pool,path);let ok=w && ae_close(w,ah_write(image,w,pool));ax_release(pool);return ok;
}
fn ah_blend(a,b,t) {return a+ax_round((b-a)*t,65536);}
// Equirectangular bilinear lookup with wrapping longitude and clamped poles.
fn asset_hdr_sample(h,u,v,out) {
    if !h || !out {return 0;}
    let w=asset_hdr_width(h);let height=asset_hdr_height(h);
    let x=(((u&65535)*w-32768)+w*65536)%(w*65536);
    let y=ax_clamp(ax_clamp(v,0,65536)*height-32768,0,(height-1)*65536);
    let i=x>>16;let j=y>>16;let u1=(i+1)%w;let v1=ax_min(j+1,height-1);
    let a=asset_hdr_pixel(h,i,j);let b=asset_hdr_pixel(h,u1,j);
    let c=asset_hdr_pixel(h,i,v1);let d=asset_hdr_pixel(h,u1,v1);
    let k=0;while k<24 {
        let top=ah_blend(load64(a+k),load64(b+k),x&65535);
        let bottom=ah_blend(load64(c+k),load64(d+k),x&65535);
        store64(out+k,ah_blend(top,bottom,y&65535));k=k+8;
    }
    return 1;
}
fn asset_hdr_direction(h,x,y,z,out) {
    if !ax_coord(x) || !ax_coord(y) || !ax_coord(z) || (!x && !y && !z) {return 0;}
    while ax_size3(x,y,z)>1000000000 {x=x/2;y=y/2;z=z/2;}
    let az=fixed3_atan2_mdeg(z,x);let el=fixed3_atan2_mdeg(y,fixed3_root(x*x+z*z));
    return asset_hdr_sample(h,32768+ax_round(az*65536,360000),32768-ax_round(el*65536,180000),out);
}
