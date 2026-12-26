// Optional native RDNA4 video output. Borrow both the reader and the
// renderer's open HSA session. No GPU runtime is imported by video.flex.
import "live.flex";
import "rdna/avc.flex";
import "rdna/hevc.flex";
import "rdna/avc_motion.flex";
import "rdna/hevc_motion.flex";
import "vcn_decode.flex";
import "../compositor/color.flex";
import "../scene/world.flex";

global VIDEO_RDNA_RGBA8=1;
global VIDEO_RDNA_LINEAR=2;
global VIDEO_DECODE_CPU=0;
global VIDEO_DECODE_RDNA=1;
global VIDEO_DECODE_AUTO=2;
global VIDEO_DECODE_VCN=3;

// 0 reader, 8 texture, 16 owned, 24 mapped input, 32 kernel, 40 format,
// 48 filter callback, 56 context, 64 motion context, 72 error.
// 80..143 texture kernel arguments (width, pixels, matrix, transfer LUT),
// 144 last published display index, 152 decode callback, 160 coded surface,
// 168 borrowed presentation slot while decoding a reordered picture,
// 176 optional borrowed live reader.
fn video_rdna_texture(g) {
    if !g || load64(g+144)<0 {return 0;}
    return load64(g+8);
}
fn video_rdna_index(g) {if !g {return -1;}return load64(g+144);}
fn video_rdna_pts(g) {
    if video_rdna_index(g)<0 {return -1;}
    if load64(g+176) {return video_rdna_index(g)*video_live_scale(load64(g+176));}
    return video_frame_pts(load64(g),load64(g+144));
}
fn video_rdna_bytes(g) {if !g {return 0;}return load64(g+88)*4*load64(g+40);}
fn video_rdna_accelerated(g) {return g && load64(g+48)!=0;}
fn video_rdna_error(g) {return !g || load64(g+72)!=0;}
fn video_rdna_eof(g) {
    if video_rdna_error(g) {return 0;}
    let s=load64(g+176);if s {return load64(s+24) && !load64(s+128);}
    let r=load64(g);return load64(r+40)==video_frames(r);
}
fn vid_gpu_release_stages(g) {
    if video_codec(load64(g))==VIDEO_AV1 {
        vcn_dec_close(load64(g+56));
    }else if video_codec(load64(g))==VIDEO_AVC {
        vid_avc_motion_close(load64(g+64));vid_avc_gpu_close(load64(g+56));
    }else {
        vid_hevc_motion_close(load64(g+64));vid_hevc_gpu_close(load64(g+56));
    }
    store64(g+48,0);store64(g+56,0);store64(g+64,0);store64(g+152,0);return 0;
}
fn video_rdna_close(g) {
    if !g {return 0;}
    let s=load64(g+176);
    if s && load64(s+168)==g {
        store64(s+168,0);
        // A pipe cannot replay past references after the VA surfaces
        // are freed. A handle closed before the first picture is reusable.
        if load64(s+112) && !load64(s+24) {
            store64(s+24,1);store64(s+128,-1);store64(s+136,0);store64(s+144,0);
        }
    }
    vid_gpu_release_stages(g);
    if load64(g+16) {hsa_free(load64(g+8));}
    hsa_free(load64(g+24));hsa_free(load64(g+104));
    hsa_unload_module(load64(g+32));syscall(11,g,184,0,0,0,0);
    return 0;
}

// The same transfer as a renderer image asset, including straight alpha.
// Interpolate the curve at ten-bit code values before rounding to Q12.
// Limited-range coefficients map nominal white to 255*4, full to 1023.
fn vid_gpu_lut(p,params) {
    let i=0;
    while i<256 {
        store64(p+8*i,comp_srgb8_linear(i));
        store64(p+2048+8*i,(i*4096+127)/255);i=i+1;
    }
    if !(params>>56) {return 4096;}
    let top=1023;if (params>>50)&63 {top=1020;}
    i=1023;
    while i>=0 {
        let pos=vid_min(i,top)*255;
        let j=pos/top;let f=pos-j*top;
        let a=load64(p+j*8);let b=load64(p+vid_min(j+1,255)*8);
        store64(p+i*8,a+((b-a)*f+top/2)/top);i=i-1;
    }
    return 8192;
}
// A complete filtered picture is written into its rotating device slot.
// Publish its copy tag only on success. A partial slice cannot replace a
// full slot, so use the mapped, fully reconstructed picture in that case.
fn vid_gpu_avc(g,b,first,end,nal,f) {
    let motion=load64(g+64);let filter=load64(g+56);
    if first || end!=load64(b+48)*load64(b+56) {
        return vid_avc_gpu_filter(filter,b,first,end);
    }
    let slot=load64(load64(b+168)+16)-1;
    if slot<0 || slot>load64(motion+96) || load64(b+176)!=load64(motion+16) {return 0;}
    let dst=load64(motion+64)+slot*load64(motion+72);
    store64(motion+168+8*slot,0);
    let readback=(nal&96) || load64(g+168);
    if !vid_avc_gpu_filter_to(filter,b,first,end,dst,readback) {return 0;}
    vid_avc_motion_mark(motion,b,slot);
    if load64(g+168) {store64(load64(g+168)+16,load64(avc_copy_tag(b,slot)));}
    store64(g+160,dst);return 1;
}
fn vid_gpu_hevc(g,b,c,d,e,f) {
    let motion=load64(g+64);let slot=load64(b+496);
    let k=vid_hevc_motion_index(motion,b,slot);if k<0 {return 0;}
    let dst=load64(motion+24)+3*load64(b+528)*k;
    store64(motion+128+8*k,0);
    let readback=hevc_is_reference(load64(b+832)) || load64(g+168);
    if !vid_hevc_gpu_filter_to(load64(g+56),b,hevc_slice_type(b)!=2,dst,readback) {return 0;}
    vid_hevc_motion_mark(motion,b,slot,k);
    if load64(g+168) {store64(load64(g+168)+16,load64(hevc_copy_tag(b,slot)));}
    store64(g+160,dst);return 1;
}
// A future reference decoded ahead of B pictures is usually still in
// VRAM when its display time arrives. Never trust a slot number alone.
fn vid_gpu_cached(g,b,tag) {
    let motion=load64(g+64);
    if !tag || !motion {return 0;}
    let tags=motion+128;let slots=load64(motion+32);
    let base=load64(motion+24);let bytes=3*load64(b+528);
    if video_codec(load64(g))==VIDEO_AVC {
        tags=motion+168;slots=load64(motion+96)+1;
        base=load64(motion+64);bytes=load64(motion+72);
    }
    let k=0;
    while k<slots {
        if load64(tags+8*k)==tag {return base+bytes*k;}
        k=k+1;
    }
    return 0;
}
fn vid_gpu_decode(g,b,p,n,out,slot) {
    if !p {return vid_gpu_cached(g,b,load64(slot+16));}
    store64(g+160,0);store64(g+168,slot);
    let filter=load64(g+48);let motion=load64(g+64);
    if video_codec(load64(g))==VIDEO_AVC {
        let frame=avc_decode_coded(b,p,n,filter,g,motion);if !frame {return 0;}
        if out==load64(g+24) {
            if load64(g+160) {return load64(g+160);}
            return frame;
        }
        if !out {return frame;} // seeking past this picture
        return avc_output_into(b,frame,out);
    }
    if !vid_hevc_tx_begin(load64(motion+48),b) {return 0;}
    let decoded=hevc_decode_rows(b,p,n,filter,g,motion,load64(motion+56));
    store64(b+992,0);
    if !decoded {return 0;}
    if !out || out==load64(g+24) {return load64(g+160);}
    return hevc_output_into(b,out);
}
fn vid_gpu_stages(g,dir,mode) {
    let r=load64(g);
    if mode==VIDEO_DECODE_CPU {return 1;}
    if mode==VIDEO_DECODE_VCN {
        // AV1 may hide and repeat frames inside a temporal unit. An
        // additional container presentation queue needs CPU pictures.
        let s=load64(g+176);
        if video_codec(r)!=VIDEO_AV1 {return 0;}
        if s {
            if load64(s+112) || load64(r+208) || load64(load64(r+128)+304) {return 0;}
        }else if load64(r+160) {return 0;}
        store64(g+56,vcn_dec_open(video_width(r),video_height(r)));
        store64(g+152,native_callback(vcn_dec_frame));
        if !load64(g+56) || !load64(g+152) {return 0;}
        store64(g+48,load64(g+152));
        if s {store64(s+168,g);return 1;}
        let frame=load64(r+40);
        if frame<video_frames(r) && (frame || load64(load64(r+128)+4016)) {return video_rdna_seek(g,frame);}
        return 1;
    }
    if !vid_planar(r) || video_codec(r)==VIDEO_AV1 {return mode==VIDEO_DECODE_AUTO;}
    // For small pictures kernel launches can cost more than CPU prediction.
    if mode==VIDEO_DECODE_AUTO && load64(g+88)<65536 {return 1;}
    let b=load64(r+128);
    if video_codec(r)==VIDEO_AVC {
        store64(g+48,native_callback(vid_gpu_avc));
        store64(g+56,vid_avc_gpu_open(dir,b));
        if load64(g+56) {store64(g+64,vid_avc_motion_open(dir,b));}
    }else {
        store64(g+48,native_callback(vid_gpu_hevc));
        store64(g+56,vid_hevc_gpu_open(dir,b));
        if load64(g+56) {store64(g+64,vid_hevc_motion_create(dir,b,load64(g+56)));}
    }
    store64(g+152,native_callback(vid_gpu_decode));
    if load64(g+48) && load64(g+56) && load64(g+64) && load64(g+152) {return 1;}
    vid_gpu_release_stages(g);return mode==VIDEO_DECODE_AUTO;
}
fn video_rdna_open(r,dir,format) {
    return video_rdna_create(r,dir,format,VIDEO_DECODE_AUTO,0,0);
}
// A caller-supplied target must be an aligned, disjoint, GPU-writable
// allocation of at least capacity bytes, valid until the handle closes.
fn video_rdna_create(r,dir,format,mode,target,capacity) {
    return vid_gpu_create(r,dir,format,mode,target,capacity,0);
}
fn vid_gpu_create(r,dir,format,mode,target,capacity,stream) {
    if !r || !dir || !hsa_is_open || hsa_pending_sync ||
       !h_equal(hsa_device_name(),"gfx1201") || mode<0 || mode>VIDEO_DECODE_VCN ||
       (format!=VIDEO_RDNA_RGBA8 && format!=VIDEO_RDNA_LINEAR) {return 0;}
    let w=video_width(r);let n=w*video_height(r);let size=n*format*4;
    if target<0 || (target&7) || (target && capacity<size) ||
       (!target && capacity) || !video_decoder_ready(r) {return 0;}
    let g=alloc(184);if g<=0 {return 0;}
    store64(g,r);store64(g+40,format);store64(g+144,-1);store64(g+176,stream);
    store64(g+80,w);store64(g+88,n);
    store64(g+32,vid_gpu_module(dir,"texture.hsaco"));
    if !load64(g+32) {return video_rdna_close(g);}
    let bytes=4*n;
    if vid_planar(r) {store64(g+96,vid_yuv_params(r));bytes=video_yuv_bytes(r);}
    if mode==VIDEO_DECODE_VCN {bytes=8192;}
    let hdr=video_is_hdr10(r);
    if bytes<8192 {bytes=8192;}
    if hdr && bytes<VH_INVERSE_BYTES {bytes=VH_INVERSE_BYTES;}
    store64(g+24,hsa_alloc_host(bytes));
    if !target {target=hsa_alloc_gpu(size);store64(g+16,1);}
    store64(g+8,target);
    if !target || !load64(g+24) {return video_rdna_close(g);}
    if format==VIDEO_RDNA_LINEAR || hdr {
        let len=0;
        if hdr {len=vh_inverse_table(load64(g+24));}
        else {len=vid_gpu_lut(load64(g+24),load64(g+96));}
        let lut=hsa_alloc_gpu(len);store64(g+104,lut);
        if !lut || hsa_call("hsa_memory_copy",lut,load64(g+24),len,0,0,0) {
            return video_rdna_close(g);
        }
    }
    if !vid_gpu_stages(g,dir,mode) {return video_rdna_close(g);}
    return g;
}
fn vid_gpu_convert(g,src) {
    let gx=(load64(g+88)+63)/64;let gy=1;
    if load64(g+96) {
        let r=load64(g);let stride=load64(g+80);let h=video_height(r);
        gx=(stride+127)/128;gy=h/2;
        let crop=0;let words=(load64(g+96)>>56)!=0;
        if src!=load64(g+24) {
            let b=load64(r+128);
            if video_codec(r)==VIDEO_AV1 {
                let e=load64(g+56);stride=load64(e+96);h=load64(e+104);words=8;
            }else if video_codec(r)==VIDEO_AVC {
                stride=load64(b+48)*16;h=load64(b+56)*16;
                crop=load64(b+64)|(load64(b+72)<<16);
            }else {
                stride=hevc_width(b);h=hevc_height(b);words=1;
                crop=load64(b+192)|(load64(b+200)<<16);
            }
        }
        store64(g+112,stride);store64(g+120,stride*h);
        if video_is_hdr10(r) {words=3;if load64(g+40)==VIDEO_RDNA_LINEAR {words=7;}}
        store64(g+128,crop);store64(g+136,words);
    }
    return !hsa_dispatch_3d(load64(g+32),gx,gy,1,64,1,1,0,
                           src,load64(g+8),gx*gy*64,g+80,1);
}
// All outputs are ready to sample on return. A clean EOF leaves the last
// texture available. Recover from a decode or dispatch error with a seek.
fn video_rdna_next(g) {
    if video_rdna_error(g) || load64(g+176) || !hsa_is_open || hsa_pending_sync {return 0;}
    let r=load64(g);let i=load64(r+40);if i>=video_frames(r) {return 0;}
    // Software reads and a second device handle can move the same reader.
    // Reconstruct from the preceding key if those slots belong to another
    // decoder. A seek to a key leaves no decoder until its first read.
    if video_codec(r)==VIDEO_AV1 && video_rdna_accelerated(g) {
        let d=load64(r+128);
        if d && load64(d+304) && load64(d+4016)!=load64(g+56) && !video_rdna_seek(g,i) {return 0;}
    }
    let p=0;let stage=load64(g+24);
    if vid_planar(r) {p=vid_read_into(r,stage,load64(g+152),g);}
    else {
        p=video_read_frame(r);
        if p {p=bytes_copy(stage,p,load64(g+88)*4);}
    }
    if !p {store64(g+72,1);return 0;}
    if !vid_gpu_convert(g,p) {store64(g+144,-1);store64(g+72,1);return 0;}
    store64(g+144,i);return load64(g+8);
}
fn video_rdna_seek(g,i) {
    if !g || load64(g+176) || !hsa_is_open || hsa_pending_sync || !vid_entry(load64(g),i) {return 0;}
    let ok=vid_seek_with(load64(g),i,load64(g+152),g);
    store64(g+72,!ok);return ok;
}
// Borrow a forward reader until video_rdna_close. Live presentation uses
// the same decoder, cache tags and texture layout as file playback.
fn video_rdna_live_create(s,dir,format,mode,target,capacity) {
    if s<=0 || load64(s+24) || load64(s+168) {return 0;}
    return vid_gpu_create(vl_video(s),dir,format,mode,target,capacity,s);
}
fn video_rdna_live_open(s,dir,format) {
    return video_rdna_live_create(s,dir,format,VIDEO_DECODE_AUTO,0,0);
}
// Return the same events as video_live_next. Audio remains available on
// s. Pictures update the stable texture and never expose VRAM as CPU YUV.
fn video_rdna_live_next(g) {
    if video_rdna_error(g) || !load64(g+176) || !hsa_is_open || hsa_pending_sync {return -1;}
    let s=load64(g+176);let event=vl_next_into(s,load64(g+24),load64(g+152),g);
    if event<0 {store64(g+72,1);}
    if event!=VIDEO_LIVE_PICTURE {return event;}
    let src=video_live_data(s);store64(s+136,0);store64(s+144,0);
    if !vid_gpu_convert(g,src) {
        store64(g+144,-1);store64(g+72,1);store64(s+24,1);store64(s+128,-1);
        return -1;
    }
    store64(g+144,load64(s+112)-1);return event;
}
// Materials borrow the stable texture address across updates. Unbind
// before closing the video if the world will be rendered again.
fn video_rdna_bind(g,w,mat) {
    if !video_rdna_texture(g) || load64(g+40)!=VIDEO_RDNA_LINEAR {return 0;}
    return scene_texture(w,mat,load64(g+8),load64(g+80),video_height(load64(g)));
}
fn video_rdna_unbind(g,w,mat) {
    if !g || load64(g+40)!=VIDEO_RDNA_LINEAR {return 0;}
    return scene_untexture(w,mat,load64(g+8));
}
