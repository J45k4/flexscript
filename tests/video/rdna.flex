// Device readback is confined to the oracle. The video API returns VRAM.
import "../../libs/video.flex";
import "../../libs/video/rdna.flex";

fn vg_download(dst,tex,n) {
    h_assert(!hsa_pending_sync,"unfinished video dispatch");
    h_assert(!hsa_call("hsa_memory_copy",dst,tex,n,0,0,0),"texture readback");return dst;
}
fn vg_compare(a,b,n,frame) {
    let i=bytes_common_prefix(a,b,n);
    if i<n {
        h_print(2,h_cat3("frame ",h_int(frame),h_cat(" byte ",h_int(i))));
        h_print(2,h_cat(" CPU ",h_int(load8(a+i))));
        h_die(h_cat(" RDNA ",h_int(load8(b+i))));
    }
    return 1;
}
fn vg_linear(table,p) {
    return sc_rgb(load64(table+8*load8(p)),load64(table+8*load8(p+1)),
                  load64(table+8*load8(p+2)))|(((load8(p+3)*4096+127)/255)<<48);
}
fn vg_q12(table,value,top) {
    if value<=0 {return 0;}if value>=top {return 4096;}
    let x=value*255;let j=x/top;let f=x%top;
    return (load64(table+8*j)*(top-f)+load64(table+8*(j+1))*f+top/2)/top;
}
// Independent scalar Main 10 reference. Keep chroma and luma at ten bits
// through the matrix and sample the transfer curve at the resulting code.
fn vg_ten(table,r,p,i) {
    let w=video_width(r);let n=w*video_height(r);
    let j=n+(i/w/2)*(w/2)+(i%w)/2;
    let u=hevc_get16(p+2*j)-512;let v=hevc_get16(p+2*(j+n/4))-512;
    let a=vid_yuv_params(r);let black=(a>>50)&63;
    let y=(hevc_get16(p+i*2)-4*black)*(a&1023)+128;
    let max=1023;if black {max=1020;}
    return sc_rgb(vg_q12(table,(y+v*((a>>10)&1023))>>8,max),
                  vg_q12(table,(y-u*((a>>20)&1023)-v*((a>>30)&1023))>>8,max),
                  vg_q12(table,(y+u*((a>>40)&1023))>>8,max))|(4096<<48);
}
fn vg_table() {
    let t=h_take(2048);let i=0;
    while i<256 {store64(t+8*i,comp_srgb8_linear(i));i=i+1;}
    return t;
}
fn vg_color(dir) {
    // Deliberately partial last workgroup, odd chroma width, out-of-range
    // YUV, both VUI and container overrides, and both input sample widths.
    let w=258;let h=34;let n=w*h;
    let r=h_zero(h_take(192),192);let b=h_zero(h_take(1024),1024);
    store64(r+48,VIDEO_HEVC);store64(r+56,w);store64(r+64,h);store64(r+128,b);
    let rgb=h_take(4*n);let expected=h_take(8*n);let table=vg_table();
    let dst=hsa_alloc_host(8*n);h_assert(dst,"mapped check buffer");
    let k=0;
    while k<12 {
        let wide=k&1;let full=(k>>1)&1;let m=0;
        if k/4==1 {m=1;}if k/4==2 {m=9;}
        store64(b+64,8+2*wide);store64(b+208,full);store64(b+216,m);
        store64(r+184,wide);store64(r+168,m);store64(r+176,full);
        if wide {store64(b+208,!full);store64(b+216,6);}
        let format=1;
        while format<=2 {
            let g=video_rdna_create(r,dir,format,VIDEO_DECODE_CPU,0,0);
            h_assert(g && !video_rdna_accelerated(g),"output-only device");
            let input=load64(g+24);let i=0;
            while i<3*n/2 {
                let v=i*313+i/41+k*23;
                if wide {hevc_put16(input+2*i,v&1023);}else {store8(input+i,v);}
                i=i+1;
            }
            h_assert(vid_gpu_convert(g,input),"matrix dispatch");
            let bytes=video_rdna_bytes(g);vg_download(dst,load64(g+8),bytes);
            vid_yuv_rgba(r,input,w,h,rgb);
            if format==VIDEO_RDNA_RGBA8 {vg_compare(rgb,dst,bytes,k);}
            else {
                i=0;
                while i<n {
                    let v=0;
                    if wide {v=vg_ten(table,r,input,i);}
                    else {v=vg_linear(table,rgb+4*i);}
                    store64(expected+8*i,v);i=i+1;
                }
                vg_compare(expected,dst,bytes,k);
            }
            video_rdna_close(g);format=format+1;
        }
        k=k+1;
    }
    hsa_free(dst);h_print(1,"8/10-bit colour matrices, ranges and linear precision passed\n");return 0;
}
fn vg_make_mov(path,codec) {
    let w=67;let h=23;let v=video_mov_open(path,codec,w,h,24000,1001,4,7);
    h_assert(v,"odd MOV writer");let rgba=h_take(w*h*4);let i=0;
    while i<7 {
        let j=0;
        while j<w*h {
            if !i || (i+j)%3==0 {bytes_store32(rgba+4*j,(j+i*71)*26386925);}
            j=j+1;
        }
        h_assert(video_mov_frame(v,rgba),"MOV frame");i=i+1;
    }
    h_assert(video_mov_close(v),"MOV close");return 0;
}
fn vg_guarded(dst,n) {
    let buf=hsa_alloc_gpu(8*n+16);h_assert(dst && buf,"borrowed texture");
    store64(dst,0x7b7b7b7b7b7b7b7b);
    h_assert(!hsa_call("hsa_memory_copy",buf,dst,8,0,0,0) &&
             !hsa_call("hsa_memory_copy",buf+8*n+8,dst,8,0,0,0),"guard upload");
    return buf;
}
fn vg_bounds(dst,buf,n) {
    vg_download(dst,buf,8);vg_download(dst+8,buf+8*n+8,8);
    h_assert(load64(dst)==0x7b7b7b7b7b7b7b7b && load64(dst+8)==load64(dst),"texture bounds");
    hsa_free(buf);return 0;
}
fn vg_linear_mov(dir,path) {
    let r=video_open(path);let ref=video_open(path);let n=video_width(r)*video_height(r);
    let table=vg_table();let dst=hsa_alloc_host(8*n);let buf=vg_guarded(dst,n);
    h_assert(!video_rdna_create(r,dir,2,0,buf,8*n-1),"undersize refused");
    h_assert(!video_rdna_create(r,dir,2,0,buf+1,8*n),"unaligned refused");
    h_assert(!video_rdna_create(r,dir,2,VIDEO_DECODE_RDNA,0,0),"no RDNA MOV decoder");
    h_assert(!video_rdna_create(r,dir,2,VIDEO_DECODE_VCN,0,0),"no VCN MOV decoder");
    h_assert(!video_rdna_open(r,dir,7) && !video_rdna_open(r,"/no/such/kernels",2),"open errors");
    let g=video_rdna_create(r,dir,VIDEO_RDNA_LINEAR,VIDEO_DECODE_AUTO,buf+8,8*n);
    h_assert(g && !video_rdna_texture(g) && video_rdna_index(g)== -1,"unpublished");
    h_assert(!video_rdna_accelerated(g) && !hsa_pending_sync,"idle queue");
    hsa_pending_sync=1;
    let refused=!video_rdna_next(g) && !video_rdna_seek(g,0) && !video_rdna_open(r,dir,1);
    h_assert(refused && hsa_pending_sync && !video_rdna_error(g),"borrowed busy queue");
    hsa_pending_sync=0;
    let w=scene_new(1,1,1);let mat=scene_material(w,sc_rgb(4096,4096,4096),0,1000,1);
    h_assert(!video_rdna_bind(g,w,mat),"cannot sample uninitialized data");
    let i=0;
    while i<video_frames(r) {
        h_assert(video_rdna_next(g)==buf+8,"caller texture reused");
        if !i {
            let m=load64(w+568)+mat*96;
            store64(m+72,-1);
            h_assert(!video_rdna_bind(g,w,mat) && load64(m+72)== -1,"protect imported material");
            store64(m+72,0);
            h_assert(video_rdna_bind(g,w,mat) && !video_rdna_bind(g,w,2),"bind linear");
            h_assert(!scene_untexture(w,mat,buf) && !scene_texture(w,mat,buf,1,1),"bound guard");
        }
        let p=video_read_frame(ref);vg_download(dst,buf+8,8*n);
        let j=0;
        while j<n {
            h_assert(load64(dst+8*j)==vg_linear(table,p+4*j),"linear MOV RGBA");j=j+1;
        }
        i=i+1;
    }
    h_assert(video_rdna_unbind(g,w,mat) && !video_rdna_unbind(g,w,mat),"unbind");
    scene_drop(w);video_rdna_close(g);vg_bounds(dst,buf,n);
    hsa_free(dst);video_close(r);video_close(ref);return 0;
}
// A queued picture still present in the reference cache should bypass
// the upload buffer. Watch its first word without altering the CPU copy.
fn vg_cached(g,r,i) {
    let q=load64(r+160);if !q || !video_rdna_accelerated(g) {return 0;}
    let sample=video_sample_index(r,i);if sample>=load64(q+16) {return 0;}
    let slot=q+32;
    while slot<q+416 {
        if load64(slot)==sample+1 {
            return vid_gpu_cached(g,load64(r+128),load64(slot+16));
        }
        slot=slot+24;
    }
    return 0;
}
fn vg_frame(g,r,ref,i,dst,n) {
    let cached=vg_cached(g,r,i);let stage=load64(g+24);
    if video_codec(r)==VIDEO_AV1 && video_rdna_accelerated(g) {cached=1;}
    if cached {store64(stage,0x732f96d833a96081);}
    let tex=video_rdna_next(g);let p=video_read_frame(ref);
    h_assert(tex && p && video_rdna_texture(g)==tex,"decode pair");
    if cached {h_assert(load64(stage)==0x732f96d833a96081,"device frame re-uploaded");}
    h_assert(video_rdna_index(g)==i && video_rdna_pts(g)==video_frame_pts(r,i),"display order");
    if vid_planar(r) {h_assert(!video_pixels(r) && !load64(r+136),"no CPU RGBA");}
    vg_compare(p,vg_download(dst,tex,n),n,i);return tex;
}
// Inject a forbidden initial offset into the middle row of the temporary
// RBSP. Every waiting row must exit before the caller can seek and retry.
fn vg_bad_row(rows,b,p,d,e,f) {
    let mid=load64(b+544)/2;let at=p;let i=0;
    while i<mid {at=at+load64(b+26624+8*i);i=i+1;}
    store8(at,255);store8(at+1,255);
    return vid_wpp_decode(rows,b,p,0,0,0);
}
fn vg_no_thread(a,b,c,d,e,f) {return 11;}
fn vg_wavefront(g,r,ref,dst,n) {
    if video_codec(r)!=VIDEO_HEVC || !video_rdna_accelerated(g) {return 0;}
    let rows=load64(load64(g+64)+56);if !rows {return 0;}
    let decode=load64(rows);let start=load64(rows+8);
    h_assert(video_rdna_seek(g,0),"WPP restart");
    store64(rows,native_callback(vg_bad_row));
    h_assert(!video_rdna_next(g) && video_rdna_error(g) && !hsa_pending_sync,"bad WPP row");
    store64(rows,decode);
    h_assert(video_rdna_seek(g,0) && video_seek(ref,0),"WPP recovery");
    // Fail creation of every auxiliary worker. The calling thread
    // should still finish all rows and present the correct textures.
    store64(rows+8,native_callback(vg_no_thread));
    let i=0;
    while i<vid_min(3,video_frames(r)) {
        vg_frame(g,r,ref,i,dst,n);i=i+1;
    }
    store64(rows+8,start);
    h_print(1,"HEVC wavefront row recovery and worker fallback passed\n");return 1;
}
// Mix CPU and GPU reads on one reader. A CPU reference commit can reuse
// a device-cached slot, and either path may drain the presentation queue.
fn vg_mixed(g,r,ref,dst,n,dir) {
    h_assert(video_seek(r,0) && video_seek(ref,0),"mixed restart");
    let i=0;let swapped=0;
    while i<vid_min(24,video_frames(r)) {
        if i%3 {
            if !swapped && video_codec(r)==VIDEO_AV1 && i==2 {
                video_rdna_close(g);g=video_rdna_create(r,dir,1,VIDEO_DECODE_VCN,0,0);
                h_assert(g && video_rdna_accelerated(g),"reopen VCN mid-GOP");swapped=1;
            }else if !swapped && vg_cached(g,r,i) {
                // A fresh cache cannot own the prior handle's surfaces.
                // The shared CPU queue must remain valid across teardown.
                video_rdna_close(g);g=video_rdna_create(r,dir,1,1,0,0);
                h_assert(g && !vg_cached(g,r,i),"stale queued device tag");swapped=1;
            }
            vg_frame(g,r,ref,i,dst,n);
        }else {
            let a=video_read_yuv(r);let b=video_read_yuv(ref);
            h_assert(a && b,"CPU interleave");vg_compare(b,a,video_yuv_bytes(r),i);
        }
        i=i+1;
    }
    return g;
}
fn vg_linear_planar(dir,partial,r,ref,vcn) {
    let n=video_width(r)*video_height(r);let dst=hsa_alloc_host(8*n);
    let table=vg_table();let wide=video_depth(r)==10;
    let hdr=video_is_hdr10(r);
    if hdr {table=h_take(VH_INVERSE_BYTES);vh_inverse_table(table);}
    let rgb=0;if !wide {rgb=h_take(4*n);}
    h_assert(dst && video_seek(r,0) && video_seek(ref,0),"linear restart");
    let buf=vg_guarded(dst,n);
    let mode=VIDEO_DECODE_AUTO;if vcn {mode=VIDEO_DECODE_VCN;}
    let g=video_rdna_create(r,dir,VIDEO_RDNA_LINEAR,mode,buf+8,8*n);
    h_assert(g && video_rdna_accelerated(g)==(vcn || (n>=65536 && video_codec(r)!=VIDEO_AV1)),"linear decode selection");
    let i=0;
    while i<vid_min(5,video_frames(r)) {
        let tex=video_rdna_next(g);let src=video_read_yuv(ref);
        h_assert(tex==buf+8 && src,"linear decode pair");vg_download(dst,tex,8*n);
        if !wide {vid_yuv_rgba(ref,src,video_width(r),video_height(r),rgb);}
        let j=0;
        while j<n {
            let expected=0;
            if hdr {
                let width=video_width(r);let c=n+(j/width/2)*(width/2)+(j%width)/2;
                expected=vh_linear_pixel(table,hevc_get16(src+2*j),hevc_get16(src+2*c),hevc_get16(src+2*c+n/2));
            }else if wide {expected=vg_ten(table,ref,src,j);}
            else {expected=vg_linear(table,rgb+4*j);}
            h_assert(load64(dst+8*j)==expected,"linear decoded texture");j=j+1;
        }
        i=i+1;
    }
    video_rdna_close(g);vg_bounds(dst,buf,n);
    if vcn && i<video_frames(r) {
        let a=video_read_yuv(r);let b=video_read_yuv(ref);
        h_assert(a && b,"CPU resume after device close");vg_compare(b,a,video_yuv_bytes(r),i);
    }
    if partial {
        h_assert(!video_rdna_create(r,partial,1,VIDEO_DECODE_RDNA,0,0),"missing decoder kernel");
        g=video_rdna_open(r,partial,VIDEO_RDNA_RGBA8);
        h_assert(g && !video_rdna_accelerated(g) && video_rdna_seek(g,0),"fallback to CPU decode");
        h_assert(video_seek(ref,0),"fallback reference");vg_frame(g,r,ref,0,dst,n*4);
        video_rdna_close(g);
    }
    hsa_free(dst);return 0;
}
fn vg_movie(dir,path,partial,vcn) {
    let r=video_open(path);let ref=video_open(path);h_assert(r && ref,"movie");
    let mode=VIDEO_DECODE_CPU;if vid_planar(r) {mode=VIDEO_DECODE_RDNA;}
    if video_codec(r)==VIDEO_AV1 {
        h_assert(!video_rdna_create(r,dir,VIDEO_RDNA_RGBA8,VIDEO_DECODE_RDNA,0,0),"no RDNA compute AV1 decoder");
        mode=VIDEO_DECODE_CPU;
    }
    if vcn {mode=VIDEO_DECODE_VCN;}
    let g=video_rdna_create(r,dir,VIDEO_RDNA_RGBA8,mode,0,0);
    h_assert(g && video_rdna_accelerated(g)==(mode!=0),"forced decode selection");
    let n=video_rdna_bytes(g);let dst=hsa_alloc_host(n);let frames=video_frames(r);
    let w=scene_new(1,1,1);let mat=scene_material(w,1,0,0,0);
    let i=0;let addr=0;
    while i<frames {
        let tex=vg_frame(g,r,ref,i,dst,n);
        if !i {addr=tex;h_assert(!video_rdna_bind(g,w,mat),"packed texture refused");}
        h_assert(addr==tex,"stable address");i=i+1;
    }
    h_assert(video_rdna_eof(g) && !video_rdna_next(g) && !video_rdna_error(g),"clean EOF");
    h_assert(video_rdna_texture(g)==addr,"last good texture");
    h_assert(!video_rdna_seek(g,-1) && !video_rdna_seek(g,frames),"seek range");
    vg_wavefront(g,r,ref,dst,n);
    // Avoid replaying an entire feature film for each random seek.
    i=vid_min(frames-1,17);
    while i>=0 {
        h_assert(video_rdna_seek(g,i) && video_seek(ref,i),"seek");
        h_assert(vg_frame(g,r,ref,i,dst,n)==addr,"seek texture");
        if !i {i= -1;}else {i=i/3;}
    }
    // A malformed sample must not look like EOF. Restore the test reader's
    // in-memory size table and explicitly restart its decoder.
    h_assert(video_rdna_seek(g,0),"restart");
    let e=vid_entry(r,0);let saved=load64(e+8);store64(e+8,1);
    h_assert(!video_rdna_next(g) && video_rdna_error(g) && !video_rdna_eof(g),"packet error");
    store64(e+8,saved);
    h_assert(video_rdna_seek(g,0) && video_rdna_next(g)==addr,"error recovery");
    if mode && n<=4194304 {g=vg_mixed(g,r,ref,dst,n,dir);}
    h_print(1,h_cat3(path,"  matched frames=",h_int(frames)));
    h_print(1,h_cat3("  decode mode=",h_int(mode),"\n"));
    scene_drop(w);video_rdna_close(g);hsa_free(dst);
    if vid_planar(r) {vg_linear_planar(dir,partial,r,ref,vcn);}
    h_assert(hsa_is_open && !hsa_pending_sync && video_seek(r,0) && video_next(r),"borrowed session and reader");
    video_close(r);video_close(ref);return 0;
}
fn main(argc,argv) {
    h_assert(argc>=3,"rdna VIDEO_KERNELS TEMP_MOV [--partial KERNELS | --vcn] [MOVIE ...]");
    let dir=load64(argv+8);let path=load64(argv+16);
    vg_make_mov(path,VIDEO_QTRLE);
    let r=video_open(path);
    h_assert(r && !video_rdna_open(r,dir,VIDEO_RDNA_LINEAR),"closed HSA");video_close(r);
    if !hsa_open() {h_die(hsa_error());}
    h_print(1,h_cat3("Video textures on ",hsa_device_name(),"\n"));
    vg_color(dir);
    vg_linear_mov(dir,path);vg_movie(dir,path,0,0);
    vg_make_mov(path,VIDEO_RPZA);vg_linear_mov(dir,path);vg_movie(dir,path,0,0);
    let i=3;let partial=0;let vcn=0;
    if argc>=5 && h_equal(load64(argv+24),"--partial") {partial=load64(argv+32);i=5;}
    else if argc>=4 && h_equal(load64(argv+24),"--vcn") {vcn=1;i=4;}
    while i<argc {
        let file=load64(argv+8*i);let mark=h_mark();
        vg_movie(dir,file,partial,vcn);h_reset(mark);i=i+1;
    }
    return hsa_close();
}
