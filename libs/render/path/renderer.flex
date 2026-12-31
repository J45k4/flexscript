import "host.flex";
import "bands.flex";
import "deep.flex";
import "photon-map.flex";
// Context words 0..15 device scene and size. 16..95 frame storage.
// Modules 128..255, trace/filter launch words 256..319, presentation
// launch words 656..719, variance module, request, allocation and
// launch words 720..807, spectral mode at 808 and weighted cycle at 816.
// Owned memory is released independently of the caller's HSA runtime and scene.
fn path_lut() {
    // Trig, then three 16-band tables and the two camera slot lists.
    let bytes=65536+3*16*40+(32+64)*8;
    let a=alloc(bytes);let i=0;
    while i<4096 {
        let t=i*6283185/4096;
        store64(a+i*16,sc_cos(t));store64(a+i*16+8,sc_sin(t));i=i+1;
    }
    path_bands(a+65536);path_distribute(a+65536,32);path_distribute(a+65536,64);
    let table=film_upload(a,bytes);syscall(11,a,bytes,0,0,0,0);return table;
}
fn path_curve() {
    let p=alloc(65536*9);let i=0;
    while i<65536 {
        let a=i*(251*i+3*4096);
        let b=i*(243*i+59*4096)+14*4096*4096;
        let v=2+f64_to_i64_nearest(f64_sqrt(f64_from_i64(62500*a/b)));
        if v>255 {v=255;}store8(p+i,v);
        let x=f64_sqrt(f64_div(f64_from_i64(a),f64_from_i64(b)));
        let wide=514+f64_to_i64_nearest(f64_mul(f64_from_i64(64250),x));
        if wide>65535 {wide=65535;}
        store64(p+65536+8*i,wide);i=i+1;
    }
    let lut=film_upload(p,65536*9);syscall(11,p,65536*9,0,0,0,0);return lut;
}
fn path_create(dir) {
    let c=alloc(1024);let mark=h_mark();
    store64(c+96,path_lut());store64(c+104,path_curve());
    store64(c+128,film_program(dir,"camera"));store64(c+136,film_program(dir,"trace"));
    store64(c+144,film_program(dir,"emitter"));store64(c+152,film_program(dir,"sky"));
    store64(c+160,film_program(dir,"surface"));store64(c+168,film_program(dir,"guides"));
    store64(c+176,film_program(dir,"light"));store64(c+184,film_program(dir,"shadow"));
    store64(c+192,film_program(dir,"scatter"));store64(c+200,film_program(dir,"integrate"));
    store64(c+208,film_program(dir,"filter"));store64(c+216,film_program(dir,"pyramid-pass"));
    store64(c+224,film_program(dir,"print"));
    store64(c+232,film_program(dir,"jet"));store64(c+240,film_program(dir,"volume"));
    store64(c+248,film_program(dir,"gas-shadow"));
    store64(c+528,film_program(dir,"diffraction"));store64(c+552,film_program(dir,"walk"));
    store64(c+568,film_program(dir,"photon"));store64(c+576,film_program(dir,"deposit"));
    store64(c+584,film_program(dir,"gather"));
    store64(c+624,film_program(dir,"deep-tap"));
    store64(c+720,film_program(dir,"variance"));
    h_reset(mark);return c;
}
fn path_free_frame(ctx) {
    let k=16;
    while k<=72 {if load64(ctx+k) {film_check(hsa_free(load64(ctx+k)));store64(ctx+k,0);}k=k+8;}
    return 0;
}
fn path_destroy(ctx) {
    path_deep_stop(ctx);hsa_unload_module(load64(ctx+624));
    hsa_unload_module(load64(ctx+720));
    path_free_frame(ctx);
    if load64(ctx+592) {film_check(hsa_free(load64(ctx+592)));}
    hsa_unload_module(load64(ctx+568));hsa_unload_module(load64(ctx+576));hsa_unload_module(load64(ctx+584));
    hsa_unload_module(load64(ctx+528));hsa_unload_module(load64(ctx+552));
    if load64(ctx) {film_check(hsa_free(load64(ctx)));}
    film_check(hsa_free(load64(ctx+96)));film_check(hsa_free(load64(ctx+104)));
    let k=128;while k<256 {if load64(ctx+k) {hsa_unload_module(load64(ctx+k));}k=k+8;}
    return syscall(11,ctx,1024,0,0,0,0);
}
// Callers that do not know the final path count use uniform 16-path cycles.
fn path_begin(c,w,width,height) {return path_begin_samples(c,w,width,height,16);}
fn path_begin_samples(c,w,width,height,samples) {
    h_assert(width>0 && height>0 && width<=8192 && height<=8192 && width*height<=16777216,"invalid image size");
    h_assert(load64(w+96)>0,"camera needs positive focal ratio");
    let n=width*height;let a=c+256;
    if load64(c+80)!=width || load64(c+88)!=height || (load64(c+728) && !load64(c+736)) {
        path_free_frame(c);
        store64(c+16,film_memory(n*160));store64(c+24,film_memory(n*64));
        store64(c+736,load64(c+728));
        store64(c+32,film_memory(n*(96+16*load64(c+736))));store64(c+40,film_memory(n*32));
        store64(c+48,film_memory(n*8));store64(c+56,film_memory(n*8));
        store64(c+64,film_memory((n+64+2*((width+1)/2)*((height+1)/2))*8));
        store64(c+72,film_memory((n+64)*8));
        store64(c+80,width);store64(c+88,height);
    }
    store64(c+512,0);
    h_assert(!load64(c+632) || !load64(w+800),"deep capture requires RGB camera paths");
    store64(c+808,load64(w+800));store64(c+816,0);
    if load64(w+800) && !(samples%32) {
        let cycle=32;if !(samples%64) {cycle=64;}
        store64(c+816,cycle);
    }
    store64(c+536,load64(w+792));store64(c+560,load64(w+808));
    store64(c+640,load64(w+696));store64(c+648,load64(w+704));
    store64(c+488,load64(w+488));store64(c+496,load64(w+320));
    store64(w+400,load64(c+96));
    store64(a,width);store64(a+8,height);store64(a+16,path_upload(c,w));
    store64(a+48,load64(c+32));store64(c+112,load64(w+256));store64(c+120,load64(w+280));
    path_photons(c,w);
    return 0;
}
fn path_sample(c,j,bounces,last) {
    return film_check(path_try_sample(c,j,bounces,last));
}
// Same queue sequence for strict film jobs and recoverable AUTO exposures.
// A successful final dispatch synchronizes all preceding passes.
fn path_try_sample(c,j,bounces,last) {
    let a=c+256;let n=load64(a)*load64(a+8);let p=load64(c+16);let q=load64(c+24);
    // last=2 resolves an intermediate preview. Keep the same first
    // jittered ray as the eventual multi-sample exposure.
    let options=0;if last {options=4;if !j && last==1 {options=5;}}
    if load64(c+728) {options=options|16;}
    // Bits 5..6 select uniform, 32- or 64-slot spectral response.
    // Bit 7 is the retained scene extension (sensor crop and lights).
    options=options|load64(c+816)|load64(c+824);
    store64(a+24,j);store64(a+56,options);store64(a+48,load64(c+32));
    if path_try_queue(load64(c+128),n,0,p,a,0,0) {return -1;}
    let k=0;
    while k<=bounces {
        store64(a+32,k);
        if path_try_queue(load64(c+136),n,p,0,a,0,0) {return -1;}
        if k && load64(c+560) {if path_try_queue(load64(c+552),n,p,0,a,0,0) {return -1;}}
        if load64(c+488) {if path_try_queue(load64(c+232),n,p,0,a,0,0) {return -1;}}
        if load64(c+496) {if path_try_queue(load64(c+240),n,p,0,a,0,0) {return -1;}}
        if !k && load64(c+848) {if path_try_queue(load64(c+832),n,p,q,a,0,0) {return -1;}}
        if load64(c+112) && !(options&128) {if path_try_queue(load64(c+144),n,p,0,a,0,0) {return -1;}}
        if path_try_queue(load64(c+152),n,p,0,a,0,0) {return -1;}
        if path_try_queue(load64(c+160),n,p,0,a,3584,0) {return -1;}
        if !k {if path_try_queue(load64(c+168),n,p,load64(c+32),a,0,0) {return -1;}}
        if k==bounces {store64(a+56,options|2);}
        let light=0;
        while light<load64(c+112) {
            store64(a+40,light);
            if path_try_queue(load64(c+176),n,p,q,a,0,0) {return -1;}
            if load64(c+496) {if path_try_queue(load64(c+248),n,q,0,a,0,0) {return -1;}}
            if path_try_queue(load64(c+184),n,q,p,a,0,0) {return -1;}light=light+1;
        }
        if load64(c+608) {
            store64(a+40,load64(c+608));if path_try_queue(load64(c+584),n,p,0,a,0,0) {return -1;}
        }
        if !k {
            if load64(c+632) {path_deep_take(c,n,p,j,0);}
            store64(a+56,options|8);
            if path_try_queue(load64(c+200),n,p,load64(c+40),a,0,0) {return -1;}
            store64(a+56,options);
        }
        if k<bounces {if path_try_queue(load64(c+192),n,p,q,a,0,0) {return -1;}}
        k=k+1;
    }
    if load64(c+632) {path_deep_take(c,n,p,j,1);}
    store64(a+40,load64(c+48));if path_try_queue(load64(c+200),n,p,load64(c+40)+16*n,a,0,1) {return -1;}
    store64(c+512,last);store64(c+520,j+1);return 0;
}
// Set before path_finish. The caller supplies 4 or 8 bytes per pixel to
// path_read. Both layouts are RGBA, little-endian, display-referred.
fn path_precision(c,bits) {
    if !c || (bits!=8 && bits!=16) {return 0;}
    store64(c+544,bits==16);return 1;
}
fn path_finish(c,iterations,exposure) {
    path_filter(c,iterations);return path_display(c,exposure);
}
// Filter direct and scattered light independently. The finished shadow
// queue serves as scratch. Guides and unfiltered EXR passes stay untouched.
fn path_variance(c) {
    let ok=path_try_variance(c);
    if ok<0 {film_check(ok);}
    return ok;
}
fn path_try_variance(c) {
    if !load64(c+728) || !load64(c+736) || !load64(c+512) {return 0;}
    if load64(c+520)==1 {return path_filter(c,2)==0;}
    let a=c+744;let n=load64(c+80)*load64(c+88);let guides=load64(c+32);
    sc_v(a,load64(c+80),load64(c+88),guides);
    let count=load64(c+520);store64(a+48,144+2097152/(count*count));
    let scratch=load64(c+24);let channel=0;
    while channel<2 {
        let src=guides+(6+channel)*n*8;
        store64(a+56,(load64(c+824)&128)*(channel+1));
        store64(a+24,guides+(12+channel)*n*8);
        let j=0;
        while j<3 {
            let dst=scratch+n*8*j;let add=0;
            if channel && j==2 {dst=load64(c+48);add=scratch+16*n;}
            store64(a+32,1<<j);store64(a+40,add);
            if path_try_queue(load64(c+720),n,src,dst,a,0,1) {return -1;}
            src=dst;j=j+1;
        }
        channel=channel+1;
    }
    if load64(c+808) && count>=16 {
        let src=load64(c+48);let dst=load64(c+56);
        // Step zero filters only chromaticity. Fade its strength as
        // the number of paths grows to preserve real dispersive detail.
        store64(a+32,0);store64(a+40,3072*1024/(1024+count));
        if path_try_queue(load64(c+720),n,src,dst,a,0,1) {return -1;}
        store64(c+48,dst);store64(c+56,src);
    }
    store64(c+512,0);return 1;
}
fn path_filter(c,iterations) {
    h_assert(iterations>=0 && iterations<=5,"invalid filter settings");
    let a=c+256;let w=load64(a);let h=load64(a+8);let n=w*h;
    store64(a+48,load64(c+32));
    let j=0;
    while j<iterations {
        store64(a+40,1<<j);
        let src=load64(c+48);let mode=0;
        if load64(c+512) {
            mode=1;if !j {src=load64(c+32)+n*56;}
            if j+1==iterations {mode=3;}
        }
        store64(a+56,mode);
        film_dispatch(load64(c+208),n,src,load64(c+56),a);
        let front=load64(c+48);store64(c+48,load64(c+56));store64(c+56,front);j=j+1;
    }
    store64(c+512,0);
    return 0;
}
fn path_display(c,exposure) {
    return path__display(c,exposure,load64(c+72));
}
fn path__display(c,exposure,target) {
    h_assert(exposure>=0 && exposure<=2147483647,"invalid exposure");
    // Display reuses words 2 and 6 for time and an optional flare buffer.
    // Keep those separate from the world and guides needed by later passes.
    let a=c+656;let w=load64(c+80);let h=load64(c+88);let n=w*h;
    let halo=load64(c+64);
    let table=c+320;let q=halo;let src=load64(c+48);
    let x=w;let y=h;let level=0;
    while level<7 {
        let dst=table+level*24;
        store64(a,x);store64(a+8,y);store64(a+16,level>0);
        x=(x+1)/2;y=(y+1)/2;store64(a+24,x);
        sc_v(dst,q,x,y);
        film_dispatch(load64(c+216),x*y,src,q,a);
        src=q;q=q+8*x*y;level=level+1;
    }
    let flare=0;
    if load64(c+536) {
        // Keep the unblurred half-resolution highlights before reconstruction.
        // Successive tent convolutions grow an almost Gaussian line spread.
        x=(w+1)/2;y=(h+1)/2;
        store64(a,x);store64(a+8,y);store64(a+16,0);
        let tmp=q+x*y*8;flare=q;
        film_dispatch(load64(c+528),x*y,halo,flare,a);
        let stride=1;
        while stride*4<x && stride<=x/17 {
            store64(a+16,stride);
            film_dispatch(load64(c+528),x*y,flare,tmp,a);
            let swap=flare;flare=tmp;tmp=swap;stride=stride*3;
        }
    }
    level=6;
    while level>0 {
        let data=table+level*24;
        store64(a,load64(data+8));store64(a+8,load64(data+16));store64(a+16,2);store64(a+24,load64(data-16));
        film_dispatch(load64(c+216),load64(data-16)*load64(data-8),load64(data),load64(data-24),a);
        level=level-1;
    }
    store64(a,w);store64(a+8,h);
    store64(a+16,load64(c+120));store64(a+24,halo);store64(a+32,load64(c+104));store64(a+40,exposure|(load64(c+544)<<32));
    store64(a+48,flare);store64(a+56,load64(c+536));
    film_dispatch(load64(c+224),n,load64(c+48),target,a);
    return 0;
}
fn path_read(c,rgba) {
    film_check(hsa_download(rgba,load64(c+72),load64(c+80)*load64(c+88)*(4<<(load64(c+544)!=0))));return rgba;
}
// Optional 8-bit monitor from the same exposure. Reuse the resolved
// highlight pyramid, sending only the display pass to filter scratch.
fn path__monitor(c,rgba) {
    let a=c+656;let n=load64(c+80)*load64(c+88);let p=load64(c+56);
    store64(a+40,load64(a+40)&4294967295);
    film_dispatch(load64(c+224),n,load64(c+48),p,a);
    return !hsa_download(rgba,p,n*4);
}
fn path_render(c,w,width,height,samples,bounces,denoise,exposure,rgba) {
    h_assert(samples>0 && samples<=4096 && bounces>=0 && bounces<=32 && denoise>=0 && denoise<=5,"invalid path settings");
    path_begin_samples(c,w,width,height,samples);
    let j=0;while j<samples {path_sample(c,j,bounces,j+1==samples);j=j+1;}
    path_finish(c,denoise,exposure);return path_read(c,rgba);
}
