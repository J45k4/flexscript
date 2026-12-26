// VA-API 1.x on Linux x86-64. All argument storage is private to the
// recording worker. See vcn.flex for the session layout.
import "vcn_device.flex";
import "hsa_surface.flex";
import "avc_color.flex";

global VCN_NV12=0x3231564e;
global VCN_P010=0x30313050;
fn vcn_fourcc(e) {if load64(e+7232)==VIDEO_HEVC10 {return VCN_P010;}return VCN_NV12;}
fn vcn_kernel(device,codec) {
    if codec==VIDEO_HEVC10 {return load64(device+40);}
    return load64(device+32);
}
fn vcn_wide(e,name,n,a,b,c,d,f,g,h,i,j,k) {
    let device=load64(e);let sym=ffi_symbol(load64(device),name);
    if !sym {return -1;}
    let p=e+256;store64(p,load64(device+8));store64(p+8,a);store64(p+16,b);
    store64(p+24,c);store64(p+32,d);store64(p+40,f);store64(p+48,g);
    store64(p+56,h);store64(p+64,i);store64(p+72,j);store64(p+80,k);
    return ffi_words_call(load64(e+8),sym,p,n)&4294967295;
}
// VASurfaceAttrib contains a type, SETTABLE, then a tagged 64-bit union.
fn vcn_attribute(p,key,kind,value) {
    bytes_store32(p,key);bytes_store32(p+4,2);store64(p+8,kind);store64(p+16,value);return p+24;
}
// Query the created configuration. A profile can have a lower bound
// larger than the first whole coding unit, even on a recent device.
fn vcn_supported_surface(e,w,h) {
    let attrs=e+8192;let count=e+224;store64(count,128);
    if vcn_va(load64(e),"vaQuerySurfaceAttributes",bytes_load32(e+16),attrs,count,0,0) ||
       bytes_load32(count)>128 {return 0;}
    let i=0;let format=0;
    while i<bytes_load32(count) {
        let p=attrs+24*i;let key=bytes_load32(p);let value=bytes_load32(p+16);
        if key==1 && value==vcn_fourcc(e) {format=1;}
        if (key==2 && w<value) || (key==3 && w>value) ||
           (key==4 && h<value) || (key==5 && h>value) {return 0;}
        i=i+1;
    }
    return format;
}
fn vcn_surfaces(e) {
    let attrs=e+1024;let w=load64(e+64);let h=load64(e+72);
    if !vcn_supported_surface(e,w,h) {return 0;}
    vcn_attribute(attrs,1,1,vcn_fourcc(e));vcn_attribute(attrs+24,8,1,2);
    if vcn_wide(e,"vaCreateSurfaces",8,vcn_rt(load64(e+7232)),w,h,e+32,3,attrs,2,0,0,0) {return 0;}
    bytes_store32(e+28,3);return 1;
}
// Import one HSA allocation as a single linear DRM PRIME 2 object with
// two NV12 or P010 planes. Finish each read before the next write.
fn vcn_share(e) {
    let width=load64(e+64);let height=load64(e+72);
    let format=vcn_fourcc(e);
    let stride=((width<<(format==VCN_P010))+255)& -256;let plane=stride*((height+63)& -64);
    let size=plane*3/2;let gpu=hsa_alloc_gpu(size);if !gpu {return 0;}
    store64(e+96,gpu);
    let queue=vq_open();if !queue {return 0;}store64(e+104,queue);
    let words=e+7168;
    store64(words,load64(e+48));store64(words+8,load64(e+56));
    store64(words+16,stride);store64(words+24,plane);
    store64(words+32,load64(load64(e)+48));
    if !vcn_import(e,gpu,stride,plane,e+44) {return 0;}
    bytes_store32(e+28,4);return 1;
}
fn vcn_import(e,gpu,stride,plane,id) {
    let width=load64(e+64);let height=load64(e+72);
    let size=plane*3/2;let format=vcn_fourcc(e);
    let attrs=e+1024;let desc=e+1120;
    let close=hsa_sym("hsa_amd_portable_close_dmabuf");
    if !close || hsa_call("hsa_amd_portable_export_dmabuf",gpu,size,e+224,e+232,0,0) {return 0;}
    let fd=bytes_load32(e+224);let offset=load64(e+232);
    // VADRMPRIMESurfaceDescriptor. Both indices and the linear modifier
    // are zero. The VA driver imports a reference and never owns our fd.
    bytes_fill(desc,0,312);
    bytes_store32(desc,format);bytes_store32(desc+4,width);bytes_store32(desc+8,height);
    bytes_store32(desc+12,1);bytes_store32(desc+16,fd);bytes_store32(desc+20,offset+size);
    bytes_store32(desc+80,1);bytes_store32(desc+84,format);bytes_store32(desc+88,2);
    bytes_store32(desc+108,offset);bytes_store32(desc+112,offset+plane);
    bytes_store32(desc+124,stride);bytes_store32(desc+128,stride);
    vcn_attribute(attrs,1,1,format);vcn_attribute(attrs+24,6,1,0x40000000);
    vcn_attribute(attrs+48,7,3,desc);
    let ok=offset>=0 && offset<=4294967295-size &&
           !vcn_wide(e,"vaCreateSurfaces",8,vcn_rt(load64(e+7232)),width,height,id,1,attrs,3,0,0,0);
    ffi_call(close,fd,0,0,0,0,0);
    return ok;
}
fn vcn_convert(e,texture) {
    let words=e+7168;let gx=load64(words+16)/128;let gy=load64(e+72)/2;
    let codec=load64(e+7232);if codec==VIDEO_HEVC10 {gx=gx/2;}
    return !vq_dispatch(load64(e+104),vcn_kernel(load64(e),codec),gx,gy,64,0,texture,
                        load64(e+96),gx*gy*64,words,1);
}
// Host frames use a VAImage with driver-selected pitches and offsets.
// This is allocated lazily so surface-only sessions have no upload image.
fn vcn_image(e) {
    let img=e+352;if load64(e+240) {return 1;}
    let w=load64(e+64);let h=load64(e+72);let fmt=e+1024;
    let format=vcn_fourcc(e);let bytes=w<<(format==VCN_P010);
    bytes_fill(fmt,0,48);bytes_store32(fmt,format);bytes_store32(fmt+4,1);bytes_store32(fmt+8,12*(bytes/w));
    if vcn_va(load64(e),"vaCreateImage",fmt,w,h,img,0) {return 0;}
    store64(e+240,1);
    let ypitch=bytes_load32(img+68);let cpitch=bytes_load32(img+72);let n=bytes_load32(img+60);
    return bytes_load32(img+4)==format && bytes_load32(img+64)==2 && ypitch>=bytes && cpitch>=bytes &&
           bytes_load32(img+80)+ypitch*h<=n && bytes_load32(img+84)+cpitch*(h/2)<=n;
}
// Convert planar least-significant-bit aligned 10-bit samples to P010
// with interleaved CbCr in the most significant bits of each word.
fn vcn_write10(e,src,y,uv,ys,cs) {
    let w=load64(e+48);let h=load64(e+56);let width=load64(e+64);let height=load64(e+72);
    let u=src+2*w*h;let v=u+w*h/2;let j=0;
    while j<h {
        let i=0;
        while i<w {
            let pair=bytes_load32(src+2*i);if pair&0xfc00fc00 {return 0;}
            bytes_store32(y+2*i,pair<<6);i=i+2;
        }
        let last=bytes_load32(y+2*w-4)>>16;
        while i<width {bytes_store32(y+2*i,last|(last<<16));i=i+2;}
        if !(j&1) {
            i=0;
            while i<w {
                let cb=load8(u+i)|(load8(u+i+1)<<8);let cr=load8(v+i)|(load8(v+i+1)<<8);
                if (cb|cr)>1023 {return 0;}
                bytes_store32(uv+2*i,(cb<<6)|(cr<<22));i=i+2;
            }
            let pair=bytes_load32(uv+2*w-4);
            while i<width {bytes_store32(uv+2*i,pair);i=i+2;}
            uv=uv+cs;u=u+w;v=v+w;
        }
        src=src+2*w;y=y+ys;j=j+1;
    }
    return 1;
}
fn vcn_upload(e,src,kind) {
    if !vcn_image(e) {return 0;}
    let device=load64(e);let img=e+352;let id=bytes_load32(img+52);
    if vcn_va(device,"vaMapBuffer",id,e+224,0,0,0) {return 0;}
    let y=load64(e+224)+bytes_load32(img+80);let uv=load64(e+224)+bytes_load32(img+84);
    let ys=bytes_load32(img+68);let cs=bytes_load32(img+72);
    let w=load64(e+48);let h=load64(e+56);let width=load64(e+64);let height=load64(e+72);
    let j=0;let row=width;
    if kind==VIDEO_INPUT_YUV10 {
        if !vcn_write10(e,src,y,uv,ys,cs) {vcn_va(device,"vaUnmapBuffer",id,0,0,0,0);return 0;}
        y=y+h*ys;uv=uv+h/2*cs;j=h;row=2*width;
    }
    while j<h {
        let i=0;
        if kind==VIDEO_INPUT_YUV {
            bytes_copy(y,src+j*w,w);bytes_copy(y+ys,src+(j+1)*w,w);
            let u=src+w*h+j*w/4;let v=u+w*h/4;
            while i<w {store8(uv+i,load8(u+i/2));store8(uv+i+1,load8(v+i/2));i=i+2;}
        }else {
            let p=src+j*w*4;
            while i<w {
                avce_quad(bytes_load32(p),bytes_load32(p+4),bytes_load32(p+4*w),
                          bytes_load32(p+4*w+4),y+i,ys,uv+i,uv+i+1);
                i=i+2;p=p+8;
            }
        }
        bytes_fill(y+w,load8(y+w-1),width-w);bytes_fill(y+ys+w,load8(y+ys+w-1),width-w);
        while i<width {store8(uv+i,load8(uv+i-2));i=i+1;}
        j=j+2;y=y+2*ys;uv=uv+cs;
    }
    while j<height {
        bytes_copy(y,y-ys,row);bytes_copy(y+ys,y,row);bytes_copy(uv,uv-cs,row);
        j=j+2;y=y+2*ys;uv=uv+cs;
    }
    return !vcn_va(device,"vaUnmapBuffer",id,0,0,0,0) &&
           !vcn_wide(e,"vaPutImage",11,bytes_load32(e+32),bytes_load32(img),0,0,width,height,0,0,width,height);
}
