import "../../../lib/hsa.flex";
import "../../../lib/bytes.flex";
import "solids.flex";
import "regions.flex";

// The caller owns HSA, the world and all mesh and texture handles. Eight
// growable (pointer, byte capacity) pairs hold the host scene, device scene,
// projected triangles, bin headers, references, visibility, RGBA and IDs.
// Static geometry and curve at 128/136, sky cache at 144. Modules 160..224,
// optional linear frame at 232 and launch words at 256.
// Downloaded overflow counters and diagnostics begin at 320. A lazy
// three-plane refraction buffer and peel module occupy bytes 512..535.
// A separate optional device-only display surface occupies 536..551.
// An optional device storage limit at 552 excludes host and caller memory.
fn raster_destroy(c) {
    if !c {return 0;}
    let i=0;
    while i<128 {hsa_free(load64(c+i));i=i+16;}
    hsa_free(load64(c+128));hsa_free(load64(c+136));hsa_free(load64(c+144));
    hsa_free(load64(c+232));i=160;
    while i<=224 {hsa_unload_module(load64(c+i));i=i+8;}
    hsa_free(load64(c+512));hsa_unload_module(load64(c+528));
    hsa_free(load64(c+536));return syscall(11,c,560,0,0,0,0);
}
fn raster__capacity(bytes) {return (bytes+(bytes>>2)+4095)& -4096;}
fn raster_reserve(slot,bytes,host) {
    if bytes<=load64(slot+8) {return 1;}
    let size=raster__capacity(bytes);
    let mem=0;
    if host {mem=hsa_alloc_host(size);}
    else {mem=hsa_alloc_gpu(size);}
    if !mem {return 0;}
    hsa_free(load64(slot));store64(slot,mem);store64(slot+8,size);return 1;
}
fn raster_device_bytes(c) {
    if !c {return 0;}
    let total=0;
    if load64(c+128) {total=(raster_template_bytes()+4095)& -4096;}
    if load64(c+136) {total=total+65536;}
    let i=24;
    while i<=88 {total=total+load64(c+i);i=i+16;}
    return total+load64(c+152)+load64(c+240)+load64(c+520)+load64(c+544);
}
fn raster_device_limit(c,bytes) {
    if !c || bytes<0 || (bytes && bytes<raster_device_bytes(c)) {return 0;}
    store64(c+552,bytes);return 1;
}
// All GPU buffers here are scratch. On a constrained device release an
// obsolete buffer before replacing it if the two would exceed the limit.
fn raster__reserve_gpu(c,slot,bytes) {
    let old=load64(slot+8);if bytes<=old {return 1;}
    let limit=load64(c+552);
    if limit {
        let total=raster_device_bytes(c)+raster__capacity(bytes);
        if total-old>limit {return 0;}
        if total>limit {hsa_free(load64(slot));store64(slot,0);store64(slot+8,0);}
    }
    return raster_reserve(slot,bytes,0);
}
// Exact size of the packed header, arrays, raw geometry and triangle table
// after a successful submit. Reused device mesh arrays are separate.
fn raster_upload_bytes(c) {
    if !c || !load64(c) || !load64(c+16) {return 0;}
    return load64(load64(c)+512)-load64(c+16)+((load64(c+336)+31)>>5)*8;
}
fn raster_static(c) {
    let n=raster_template_bytes();
    let data=h_take(n);
    if raster_templates(data)!=data+n {return 0;}
    store64(c+128,hsa_alloc_gpu(n));store64(c+136,hsa_alloc_gpu(65536));
    if !load64(c+128) || !load64(c+136) {return 0;}
    if hsa_upload(load64(c+128),data,n) {return 0;}
    // ACES fit and display transfer, indexed by a Q12 linear channel.
    let i=0;
    while i<65536 {
        let a=i*(251*i+3*4096);
        let b=i*(243*i+59*4096)+14*4096*4096;
        let v=f64_to_i64_nearest(f64_sqrt(f64_from_i64(65025*a/b)));
        if v>255 {v=255;}store8(data+i,v);i=i+1;
    }
    return !hsa_upload(load64(c+136),data,65536);
}
fn raster_load(c,dir) {
    let names=h_take(72);
    store64(names,"raster-clear.hsaco");store64(names+8,"raster-setup.hsaco");
    store64(names+16,"raster-ranges.hsaco");store64(names+24,"raster-bin.hsaco");
    store64(names+32,"raster-cover.hsaco");store64(names+40,"raster-shade.hsaco");
    store64(names+48,"raster-sky.hsaco");store64(names+56,"raster-atmosphere.hsaco");
    store64(names+64,"raster-effects.hsaco");
    let i=0;
    while i<72 {
        let name=load64(names+i);let path=h_join(dir,name);
        let mod=hsa_load_hsaco_file(path);
        if !mod {
            // A failed file open leaves the path in HSA's diagnostics.
            // The joined path expires at h_reset, the literal survives.
            if hsa_error_text==path {hsa_error_text=name;}
            return 0;
        }
        store64(c+160+i,mod);i=i+8;
    }
    let peel=hsa_load_hsaco_file(h_join(dir,"raster-peel.hsaco"));
    if !peel {hsa_error_text="raster-peel.hsaco";return 0;}
    store64(c+528,peel);return raster_static(c);
}
fn raster_create(dir) {
    if !hsa_is_open || !dir || !h_equal(hsa_device_name(),"gfx1201") {return 0;}
    let c=alloc(560);if c<=0 {return 0;}
    let mark=h_mark();let ok=raster_load(c,dir);h_reset(mark);
    if !ok {raster_destroy(c);return 0;}
    return c;
}
fn raster_bins(width,height) {
    return ((width+7)>>3)*((height+7)>>3)+((width+63)>>6)*((height+63)>>6)
        +((width+511)>>9)*((height+511)>>9);
}
// A radial lens maps output centres to the pinhole image. Bound |warp|
// over the whole sensor and shrink setup by its reciprocal. This includes
// geometry beyond the nominal frustum without enlarging the tile arrays.
fn raster_lens(p,w,width,height) {
    let a=load64(w+776);let b=load64(w+784);
    store64(p+520,(a&4294967295)|(b<<32));store64(p+528,65536);
    if !(a|b) {return 1;}
    if sc_abs(a)>32768 || sc_abs(b)>32768 {return 0;}
    let x=(width*load64(p+544)+32768)>>16;let y=(height*load64(p+544)+32768)>>16;
    let r=262144;
    if x<131072 && y<131072 {
        let q=((x*x+y*y)>>16)+4;if q<r {r=q;}
    }
    let bound=65536+((r*(sc_abs(a)+((r*sc_abs(b)+65535)>>16))+65535)>>16);
    store64(p+528,4294967296/bound);return 1;
}
// Copy only the live scene prefix and arrays. In our private object copy,
// replace the unused BVH bounds with [first triangle, end, source, stride].
// Path meshes already have GPU vertices and attributes. A host-only mesh
// uses +80 count, +88 pointer to Q16 xyz x 3 and one material word.
fn raster_submit(c,w,width,height) {
    return raster__submit(c,w,width,height,0);
}
fn raster__submit(c,w,width,height,keep) {
    let objects=load64(w+512);let mats=load64(w+520);let lights=load64(w+256);
    if objects<0 || objects>load64(w+528) || mats<0 || mats>load64(w+536) || lights<0 || lights>load64(w+544) {return 0;}
    if load64(w+488)<0 || load64(w+488)>32 {return 0;}
    if load64(w+320) && (load64(w+320)<2 || load64(w+320)>512 || !load64(w+328) || load64(w+312)<64) {return 0;}
    if load64(w+336) && (load64(w+344)<=0 || load64(w+352)<=0) {return 0;}
    let mat=688;let light=mat+(mats+1)*96;let jet=light+lights*80;
    let obj=jet+load64(w+488)*104;
    let data=obj+objects*256;let raw=0;let n=0;let i=0;
    while i<objects {
        let o=load64(w+560)+i*256;let kind=load64(o);let id=load64(o+8);
        if kind<1 || kind>4 || id<0 || id>mats || (!id && kind!=3) {return 0;}
        if kind==3 {
            let mesh=load64(o+240);if !mesh {return 0;}
            let count=load64(mesh+80);
            if count<1 || count>65535 {return 0;}
            if !id && (load64(o+248)<0 || load64(mesh+72)+load64(o+248)>mats) {return 0;}
            if !load64(o+32) || !load64(o+232) {
                if !load64(mesh+88) {return 0;}raw=raw+count*80;
            }
            n=n+count;
        }else if kind==2 {n=n+12;}
        else {
            let s=raster_segments(o,w,height);
            if kind==4 {n=n+s*4;}else {n=n+s*(s-2);}
        }
        if n>16777216 {return 0;}i=i+1;
    }
    let table=data+raw;let bytes=table+((n+31)>>5)*8;
    if !raster_reserve(c,bytes,1) || !raster__reserve_gpu(c,c+16,bytes) {return 0;}
    let p=load64(c);let device=load64(c+16);
    bytes_copy(p,w,512);
    bytes_copy(p+mat,load64(w+568),(mats+1)*96);
    store64(p+680,0);
    let j=1;while j<=mats && !load64(p+680) {
        if load64(p+mat+j*96+32) {
            if !raster__reserve_gpu(c,c+512,width*height*24) {return 0;}
            store64(p+680,load64(c+512));
        }
        j=j+1;
    }
    bytes_copy(p+light,load64(w+576),lights*80);
    bytes_copy(p+obj,load64(w+560),objects*256);
    store64(p+360,device+mat);store64(p+368,device+obj);store64(p+384,device+light);
    store64(p+496,device+jet);store64(p+512,device+table);store64(p+536,mats);
    store64(p+120,0);
    if load64(w+320) && load64(w+600) {store64(p+120,device+608);sc_words(p+608,w+608,72);}
    store64(p+568,0);
    if raster_regions(p,w,p+jet,width,height) || keep {
        if !raster__reserve_gpu(c,c+232,width*height*8) {return 0;}
        store64(p+568,load64(c+232));
    }
    store64(p+544,140737488355328/(height*load64(w+96)));
    if !raster_lens(p,w,width,height) {return 0;}
    store64(p+552,0);
    if load64(w+272)==2 && !load64(w+336) {
        let step=1;if width*height>1048576 {step=2;}
        let size=((width+step-1)/step)*((height+step-1)/step)*8;
        if size>load64(c+152) {store64(c+352,0);}
        if !raster__reserve_gpu(c,c+144,size) {return 0;}
        store64(p+552,step);store64(p+560,load64(c+144));
    }
    // Bound the near-plane corners even when the lens is very wide.
    let guard=65+((width+height)*2097152/(height*load64(w+96)))*65536/load64(p+528);
    let first=0;let row=0;i=0;
    while i<objects {
        let o=p+obj+i*256;let count=0;
        store64(o+184,80);
        if load64(o)==3 {
            let mesh=load64(o+240);count=load64(mesh+80);
            if load64(o+32) && load64(o+232) {
                store64(o+176,load64(o+32));store64(o+184,64);
            }else {
                bytes_copy(p+data,load64(mesh+88),count*80);
                store64(o+176,device+data);data=data+count*80;
            }
        }else {count=raster_solid(o,w,height,load64(c+128),guard);}
        store64(o+160,first);first=first+count;store64(o+168,first);
        while row*32<first {store64(p+table+row*8,i);row=row+1;}
        i=i+1;
    }
    if first!=n || data!=table {return 0;}
    store64(c+336,n);
    return !hsa_call("hsa_memory_copy",device,p,bytes,0,0,0);
}
fn raster_linear(c,mod,n,src,dst,lds,sync) {
    return !hsa_dispatch_3d(load64(c+mod),(n+63)>>6,1,1,64,1,1,lds,src,dst,n,c+256,sync);
}
fn raster_pixels(c,mod,width,height,src,dst,sync) {
    // The encoder masks lanes with flattened index >= count. Dispatch
    // complete 8x8 tiles and check the actual x/y at each pixel kernel.
    let gx=(width+7)>>3;let gy=(height+7)>>3;
    let lds=0;if mod==200 {lds=3584;}
    return !hsa_dispatch_3d(load64(c+mod),gx,gy,1,64,1,1,lds,src,dst,gx*gy*64,c+256,sync);
}
fn raster_prepare(c,bins) {
    let n=load64(c+336);let a=c+256;
    // Unclipped triangles have fixed slots. Only extra triangles generated
    // by clipping need the append counter. Grow and replay setup on overflow.
    let needed=n+64;
    while 1 {
        if !raster__reserve_gpu(c,c+32,needed*96) {return 0;}
        store64(a+32,load64(c+32));
        let capacity=load64(c+40)/96;
        if !raster_linear(c,160,bins,0,load64(c+48),0,0) {return 0;}
        if n && !raster_linear(c,168,n,load64(c+16),capacity,24576,0) {return 0;}
        if !raster_linear(c,176,bins,load64(c+48),0,0,1) {return 0;}
        if hsa_download(c+320,load64(c+48),16) {return 0;}
        needed=n+load64(c+320);
        if needed<=capacity {
            let refs=load64(c+328);
            if !raster__reserve_gpu(c,c+64,refs*4+4) {return 0;}
            store64(a+40,load64(c+64));
            if refs && !raster_linear(c,184,needed,load64(c+32),load64(c+64),0,0) {return 0;}
            return 1;
        }
    }
    return 0;
}
// An infinite environment depends on camera orientation, optics and the
// planet parameters. Moving the eye, objects or materials needs no refresh.
fn raster_atmosphere(c,w,width,height) {
    let step=load64(load64(c)+552);
    if !step {return 1;}
    let lens=load64(load64(c)+520);
    if width==load64(c+352) && height==load64(c+360) && lens==load64(c+504) &&
       bytes_common_prefix(c+368,w+24,80)==80 && bytes_common_prefix(c+448,w+408,56)==56 {return 1;}
    let sw=(width+step-1)/step;let sh=(height+step-1)/step;
    if !raster_pixels(c,216,sw,sh,step,load64(c+144),0) {return 0;}
    store64(c+352,width);store64(c+360,height);store64(c+504,lens);
    bytes_copy(c+368,w+24,80);bytes_copy(c+448,w+408,56);return 1;
}
fn raster_render(c,w,width,height,rgba,ids) {
    if !rgba {return 0;}
    let pixels=raster_surface(c,w,width,height,ids,0);if !pixels {return 0;}
    bytes_copy(rgba,pixels,width*height*4);return 1;
}
fn raster_surface(c,w,width,height,ids,device) {
    return raster__surface(c,w,width,height,ids,device,0);
}
// A caller-supplied target is borrowed for this render only. Keep the
// renderer's saved allocations untouched when drawing into a queue slot.
fn raster__surface(c,w,width,height,ids,device,external) {
    if !c || !w || !hsa_is_open || width<1 || height<1 || width>8192 || height>8192 ||
       width*height>16777216 || load64(w+96)<=0 || load64(w+96)>8388608 {return 0;}
    let n=width*height;let bins=raster_bins(width,height);let a=c+256;
    if !raster__submit(c,w,width,height,device==2) {return 0;}
    let target=c+96;if device {target=c+536;}
    if !raster__reserve_gpu(c,c+48,(bins+1)*16) || !raster__reserve_gpu(c,c+80,n*8) {return 0;}
    if !external || device==2 {
        if device {if !raster__reserve_gpu(c,target,n*4) {return 0;}}
        else if !raster_reserve(target,n*4,1) {return 0;}
    }
    store64(a+48,0);
    if ids {
        if !raster_reserve(c+112,n*8,1) {return 0;}
        store64(a+48,load64(c+112));
    }
    store64(a,width);store64(a+8,height);store64(a+16,load64(c+16));
    store64(a+24,load64(c+48));store64(a+56,load64(c+136));
    if !raster_prepare(c,bins) {return 0;}
    let vis=load64(c+80);let pixels=external;if !pixels || device==2 {pixels=load64(target);}
    if !raster_pixels(c,192,width,height,0,vis,0) {return 0;}
    let linear=load64(load64(c)+568);let dst=pixels;if linear {dst=linear;}
    if !raster_atmosphere(c,w,width,height) {return 0;}
    let layer=load64(load64(c)+680);
    if layer {
        // [opaque visibility, linear lighting, front depth and thickness].
        // Only the front glass pixels need a second lighting evaluation.
        if !raster_pixels(c,528,width,height,vis,layer,0) ||
           !raster_pixels(c,200,width,height,layer,layer+n*8,0) ||
           !raster_pixels(c,208,width,height,layer,layer+n*8,0) ||
           !raster_pixels(c,200,width,height,vis,dst,!linear) {return 0;}
    }else {
        if !raster_pixels(c,200,width,height,vis,dst,0) {return 0;}
        if !raster_pixels(c,208,width,height,vis,dst,!linear) {return 0;}
    }
    if linear {
        // The effects pass no longer needs the object-ID destination.
        // Retain the completed linear lighting alongside the monitor.
        let result=0;
        if device==2 {result=linear;if external {result=external;}}
        store64(a+48,result);
        if !raster_pixels(c,224,width,height,vis,pixels,1) {return 0;}
    }
    if ids {bytes_copy(ids,load64(c+112),n*8);}
    if device==2 {return load64(a+48);}
    return pixels;
}
