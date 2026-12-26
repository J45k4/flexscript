// Exercise packet validation and the public export API without external tools.
import "../../scripts/lib/host.flex";
import "../../libs/video.flex";

fn check_obu_mux(src) {
    let e=video_av1_open(34,26,30,1,3,22);h_assert(e,"AV1 encoder");
    let cfg=video_av1_config(e);let len=video_av1_config_size(e);
    let p=video_av1_frame(e,src);let n=video_av1_size(e);let seq=len-4;
    h_assert(p && n>seq && h_bytes(cfg+4,p,seq),"key must repeat the exact sequence");
    let m=video_mux_create(VIDEO_AV1,34,26,30,1,0,cfg,len);
    h_assert(m && vm_picture(m,p,n,1) && !vm_picture(m,p,n,0) && !vm_picture(m,p,n-1,1) &&
             !vm_picture(m,p+seq,n-seq,1) && !vm_picture(m,p,seq,1),"one complete labelled key");
    let copy=h_take(n*2+2);bytes_copy(copy,p,n);bytes_copy(copy+n,p,n);
    h_assert(!vm_picture(m,copy,n*2,1),"reject concatenated samples");
    bytes_copy(copy+seq,p,n);h_assert(!vm_picture(m,copy,n+seq,1),"reject duplicate sequence");
    bytes_copy(copy,p,n);store8(copy+seq-1,load8(p+seq-1)^64);
    h_assert(!vm_picture(m,copy,n,1),"reject changed sequence");
    bytes_copy(copy,cfg,len);store8(copy+1,0);
    h_assert(!video_mux_create(VIDEO_AV1,34,26,30,1,0,copy,len) &&
             !video_mux_create(VIDEO_AV1,34,26,30,1,0,cfg,len-1) &&
             !video_mux_create(VIDEO_AV1,32,26,30,1,0,cfg,len),"reject inconsistent av1C");
    p=video_av1_frame(e,src);n=video_av1_size(e);
    h_assert(p && vm_picture(m,p,n,0) && !vm_picture(m,p,n,1),"inter picture is not a key");
    video_mux_abort(m);
    let other=h_unhex("811f0c000a0d000000f997ffe210ac8101028a");
    m=video_mux_create(VIDEO_AV1,128,64,12,1,1,other,19);h_assert(m,"AV1 BT.601 configuration");
    let entry=h_zero(h_take(512),512);let next=vm_visual(entry,vm_video(m),VIDEO_AV1);
    let color=vid_find(entry+102,next,"colr",19);
    h_assert(color>0 && vid_u16(color+12)==2 && vid_u16(color+14)==2 &&
             vid_u16(color+16)==5 && !load8(color+18),"AV1 nclx preserves colour description");
    let d=h_zero(h_take(304),304);
    h_assert(vid_av1_config(d,h_unhex("81000c000a0b0000000227ffc0daf98040"),17,32,32) &&
             vid_av1_picture(d,h_unhex("1a03900710"),5,0)==2 &&
             !vid_av1_picture(d,h_unhex("1a03900700"),5,0) &&
             !vid_av1_picture(d,h_unhex("1a0198"),3,0),"IVF display ID and trailing bits");
    h_assert(vid_av1_picture(d,h_unhex("320170"),3,0)==2 &&
             vid_av1_picture(d,h_unhex("320160320130"),6,0)==2,"IVF switch pictures require preroll");
    video_mux_abort(m);return video_av1_close(e);
}
fn check_sink(path,src) {
    let x=video_export_create(VIDEO_AV1,34,26,30,1,3,0,20,0);
    h_assert(x && video_export_replay(x,6,1048576) && !video_export_ivf(x,path),"no replay on IVF");
    video_export_abort(x);
    x=video_export_create(VIDEO_AV1,34,26,30,1,3,0,20,0);
    h_assert(x && video_export_audio(x,48000,1,96000,0) && !video_export_ivf(x,path),"no audio on IVF");
    video_export_abort(x);
    x=video_export_create(VIDEO_AV1,34,26,30,1,3,0,20,0);
    h_assert(x && !video_export_annexb(x,path) && video_export_ivf(x,path) &&
             !video_export_replay(x,6,1048576) && !video_export_audio(x,48000,1,96000,0),"IVF only");
    h_assert(video_export_frame(x,src) && video_export_close(x),"open-ended IVF publication");
    let r=video_open(path);
    h_assert(r && video_codec(r)==VIDEO_AV1 && video_frames(r)==1 && video_read_yuv(r),"read back IVF");
    video_close(r);
    let saved=h_read(path);let size=h_file_size;
    x=video_export_create(VIDEO_AV1,34,26,30,1,3,2,20,0);
    h_assert(x && video_export_ivf(x,path) && video_export_frame(x,src) && !video_export_close(x),
             "reject short IVF");
    let got=h_read(path);
    h_assert(size==h_file_size && h_bytes(got,saved,size),"short IVF preserves prior recording");
    return 1;
}
fn check_light_levels(path) {
    let report=h_take(32);let copy=h_cat(path,".master.mp4");
    h_assert(video_hdr10_master(path,0,report) && load64(report)>=load64(report+8) &&
             load64(report+8)>0 && load64(report)<=10000,"content light measurement");
    h_assert(!video_hdr10_master(path,path,report) && !video_hdr10_master(path,0,0) &&
             video_hdr10_master(path,copy,report),"publish only to a distinct path");
    let r=video_open(copy);let a=video_open(path);
    h_assert(r && a && video_is_hdr10(r) && video_frames(r)==5,"open mastered movie");
    let i=0;
    while i<5 {
        let p=video_read_yuv(a);let q=video_read_yuv(r);
        h_assert(p && q && h_bytes(p,q,video_yuv_bytes(a)) && video_is_key(r,i)==video_is_key(a,i),
                 "master retains decoded YUV and sync samples");i=i+1;
    }
    video_close(a);video_close(r);

    // Black introduces a new 00 00 03 escape in the prefix SEI.
    let src=h_take(128);let dst=h_take(160);let tmp=h_take(64);
    let n=hevce_hdr10_sei(src+4,64,tmp);vid_put32(src,n);store8(src+4+n,91);
    h_zero(report,32);
    h_assert(vh_light_packet(dst,src,n+5,report)==n+6 && vid_u32(dst)==n+1 &&
             load8(dst+n+5)==91 && hevc_unescape(tmp,dst+6,n-1)==33 &&
             vid_u32(tmp+28)==0,"black metadata resizes the NAL and preserves its suffix");
    h_assert(!vh_light_packet(dst,src,n+4,report),"reject metadata without a picture");
    return 1;
}
fn check_formats(codec,path,src) {
    let hdr=codec==VIDEO_HEVC10;let caps=video_encoder_caps(video_encoder_cpu(),0,codec);
    h_assert((caps&VIDEO_CAP_ASYNC) && ((caps&VIDEO_CAP_YUV10)!=0)==hdr &&
             ((caps&VIDEO_CAP_YUV)!=0)!=hdr && !(caps&VIDEO_CAP_BFRAMES),"planar capabilities");
    let x=video_export_create(codec,34,26,24000,1001,3,5,21,0);
    h_assert(x && (!hdr || !video_export_ivf(x,path)) && video_export_file(x,path,0),"file export");
    let ok=0;
    if hdr {ok=video_export_yuv10(x,src);}else {ok=video_export_yuv(x,src);}
    let a=video_export_queue(x,2);h_assert(ok && a,"attach after first frame");
    let i=1;
    while i<5 {
        if hdr {ok=video_async_yuv10_wait(a,src);}else {ok=video_async_yuv_wait(a,src);}
        h_assert(ok==1,"submit to wrapped queue");i=i+1;
    }
    h_assert(video_async_close(a) && video_export_packets(x)==5 && video_export_close(x),"publish");
    let r=video_open(path);
    h_assert(r && video_frames(r)==5 && video_duration(r)==5005 && video_is_hdr10(r)==hdr &&
             video_yuv_bytes(r)==34*26*3*(1+hdr)/2 && video_seek(r,4) && video_read_frame(r),"read and seek");
    video_close(r);
    let saved=h_read(path);let size=h_file_size;
    i=0;
    while i<2 {
        x=video_export_create(codec,34,26,30,1,3,0,20,0);
        h_assert(x && video_export_file(x,path,0),"bad format setup");
        if !i {
            if hdr {ok=video_export_yuv(x,src);}else {ok=video_export_yuv10(x,src);}
            h_assert(!ok,"reject incompatible sync input");
        }else {
            a=video_export_queue(x,1);h_assert(a,"bad format queue");
            if hdr {ok=video_async_yuv(a,src);}else {ok=video_async_yuv10(a,src);}
            h_assert(ok== -1 && video_async_failed(a) && !video_async_close(a),"reject incompatible async input");
        }
        h_assert(!video_export_close(x),"cannot publish format failure");
        let got=h_read(path);
        h_assert(size==h_file_size && h_bytes(got,saved,size),"preserve previous movie");i=i+1;
    }
    return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(argc==2,"pass output path");
    let path=load64(argv+8);let src=h_take(34*26*4);let i=0;
    while i<34*26*2 {bytes_store32(src+i*2,(i%256+300)|((512+i%256)<<16));i=i+2;}
    check_obu_mux(src);check_sink(h_cat(path,".ivf"),src);
    check_formats(VIDEO_AV1,path,src);
    h_assert(!video_hdr10_master(path,0,h_take(32)),"reject SDR mastering");
    check_formats(VIDEO_HEVC10,path,src);check_light_levels(path);
    h_print(1,"AV1 and HDR10 packet, queue, seek and publication checks passed\n");return 0;
}
