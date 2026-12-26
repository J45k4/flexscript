// Record the same pixels through both the renderer's default queue and
// the independent encoding queue. Reuse the source immediately, interleave
// copied and direct inputs, and leave the main queue busy during a worker flush.
import "../../scripts/lib/host.flex";
import "../../libs/video/rdna_export.flex";
import "../../libs/video/rdna_capture.flex";
import "../../libs/video/read.flex";

fn qe_pixels(p,w,h,t) {
    let i=0;
    while i<w*h {
        let v=((i%w+3*t)&255)|(((i/w+t)&255)<<8)|(((t*13+(i>>6))&255)<<16);
        bytes_store32(p+i*4,v);i=i+1;
    }
    return p;
}
fn qe_encode(dir,path,capacity) {
    let w=322;let h=182;let n=w*h;let bytes=n*4;
    let x=0;
    if capacity {x=video_export_open(video_encoder_rdna(),dir,VIDEO_AVC,w,h,60,1,16,49,21,0);}
    else {
        x=video_export_create(VIDEO_AVC,w,h,60,1,16,49,21,0);
        h_assert(x && !video_export_rdna(x,"") && h_equal(video_export_backend(x),"cpu") &&
                 video_export_rdna(x,dir),"legacy attachment and failed setup rollback");
    }
    h_assert(x && h_equal(video_export_backend(x),"rdna") && !video_export_rdna(x,dir) &&
             video_export_surface_type(x)==VIDEO_SURFACE_HSA_RGBA8 && video_export_bitrate(x,1800000) &&
             video_export_audio(x,48000,2,192000,49*800) &&
             video_export_file(x,path,0),"device export setup");
    let queue=0;
    if capacity {
        queue=video_export_queue(x,capacity);
        h_assert(video_async_width(queue)==w && video_async_height(queue)==h,"device recording dimensions");
    }
    let capture=video_rdna_capture_open(dir,w,h);let pixels=h_take(bytes);
    let tex=hsa_alloc_gpu(bytes);h_assert(tex && capture,"test surface");
    let t=0;let pcm=h_take(3200);
    while t<49 {
        let i=0;
        while i<800 {
            let sample=((800*t+i)*173)&65535;
            bytes_store32(pcm+i*4,sample|((65535-sample)<<16));i=i+1;
        }
        if queue {
            h_assert(video_async_samples(queue)==800 && video_async_pcm_wait(queue,pcm,800)==1,
                     "stage samples for the next GPU frame");
            bytes_fill(pcm,0,3200);
        }else {h_assert(video_export_pcm(x,pcm,800),"synchronous audio");}
        qe_pixels(pixels,w,h,t);h_assert(!hsa_upload(tex,pixels,bytes),"upload source");
        if !queue {h_assert(video_export_surface(x,tex,bytes),"synchronous source");}
        else if t%4==0 {
            let rc=video_async_surface(queue,tex,bytes);
            if !rc {rc=video_async_surface_wait(queue,tex,bytes);}
            h_assert(rc==1,"queued VRAM frame");
            bytes_fill(pixels,42,bytes);
            h_assert(!hsa_upload(tex,pixels,bytes),"reuse surface");
        }else if t%4==1 {
            let yuv=video_rdna_capture_yuv(capture,tex,bytes);
            h_assert(yuv && video_async_yuv_wait(queue,yuv)==1,"queued mapped YUV");
            bytes_fill(yuv,0,n*3/2);
        }else if t%4==2 {
            h_assert(video_async_frame_wait(queue,pixels)==1,"queued RGBA");
            bytes_fill(pixels,99,bytes);
        }else {
            let dst=video_async_target(queue);
            h_assert(dst && dst==video_async_target_wait(queue) && video_async_accepted(queue)==t &&
                     video_async_samples(queue)==0,"borrow next slot without publishing");
            h_assert(!hsa_upload(dst,pixels,bytes) && video_async_surface(queue,dst,bytes)==1 &&
                     video_async_accepted(queue)==t+1,"publish a direct GPU frame");
        }
        t=t+1;
    }
    if queue {
        let gx=(w+127)/128;let gy=h/2;
        // Ring a nonsignalled renderer packet now. A second, signalled
        // dispatch after the flush waits for both through the AQL barrier.
        h_assert(hsa_kernarg_slots>=2 &&
                 !hsa_dispatch_3d(load64(capture),gx,gy,1,64,1,1,0,tex,load64(capture+8),
                                  gx*gy*64,capture+16,0),"independent renderer submission");
        let index=hsa_last_pidx;let slot=hsa_kernarg_slot;hsa_ring();
        h_assert(video_async_flush(queue) && video_async_written(queue)==49 &&
                 hsa_last_pidx==index && hsa_kernarg_slot==slot &&
                 !hsa_dispatch_3d(load64(capture),gx,gy,1,64,1,1,0,tex,load64(capture+8),
                                  gx*gy*64,capture+16,1) && video_async_close(queue),"independent queue drain");
    }
    hsa_free(tex);video_rdna_capture_close(capture);
    h_assert(video_export_close(x),"release device export");return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(argc==4,"rdna_export DIR SYNC.mp4 QUEUED.mp4");
    let dir=load64(argv+8);let sync=load64(argv+16);let queued=load64(argv+24);
    let driver=video_encoder_rdna();
    h_assert(!video_encoder_caps(driver,dir,VIDEO_AVC),"unavailable without caller's HSA session");
    if !hsa_open() {h_die(hsa_error());}
    let caps=video_encoder_caps(driver,dir,VIDEO_AVC);
    h_assert((caps&VIDEO_CAP_TARGET) && (caps&VIDEO_CAP_ASYNC) && (caps&VIDEO_CAP_SURFACE) &&
             !video_encoder_caps(driver,dir,VIDEO_HIGH) && !video_encoder_caps(driver,dir,VIDEO_HEVC) &&
             !video_export_open(driver,dir,VIDEO_HEVC,64,64,60,1,16,1,21,0),
             "RDNA capabilities and no implicit CPU fallback");
    let cpu=video_export_create(VIDEO_AVC,64,64,60,1,16,1,21,0);
    h_assert(cpu && video_export_file(cpu,queued,0) && !video_export_rdna(cpu,"/missing/kernels/") &&
             video_export_frame(cpu,h_zero(h_take(16384),16384)) && video_export_close(cpu),
             "missing modules leave the existing CPU recording usable");
    qe_encode(dir,sync,0);let blob=h_read(sync);let len=h_file_size;
    let i=1;
    while i<=4 {
        qe_encode(dir,queued,i);
        let got=h_read(queued);h_assert(h_file_size==len && h_bytes(got,blob,len),"device queue changed MP4");
        i=i*2;
    }
    let x=video_export_create(VIDEO_AVC,64,64,60,1,16,0,21,0);
    h_assert(x && video_export_rdna(x,dir) && video_export_file(x,queued,0),"error case setup");
    let a=video_export_queue(x,1);
    h_assert(a && video_async_surface(a,0,16384)== -1 && video_async_failed(a) &&
             !video_async_close(a),"invalid surface must fail");
    video_export_abort(x);
    let got=h_read(queued);h_assert(h_file_size==len && h_bytes(got,blob,len),"poisoned output");
    x=video_export_create(VIDEO_AVC,64,64,60,1,16,0,21,0);
    h_assert(x && video_export_rdna(x,dir) && video_export_file(x,queued,0),"overlap setup");
    a=video_export_queue(x,2);let dst=video_async_target_wait(a);
    h_assert(dst && video_async_surface(a,dst+4,16384)== -1 && video_async_failed(a) &&
             !video_async_target(a) && !video_async_close(a),"reject a partial device slot");
    video_export_abort(x);
    got=h_read(queued);h_assert(h_file_size==len && h_bytes(got,blob,len),"overlap publication");
    // Let audio fail on the worker, after a real picture has been submitted
    // to the private AQL queue. Drain that batch before freeing its storage.
    x=video_export_create(VIDEO_AVC,64,64,60,1,16,1,21,0);
    h_assert(x && video_export_rdna(x,dir) && video_export_audio(x,48000,1,64000,799) &&
             video_export_file(x,queued,0),"audio failure setup");
    a=video_export_queue(x,1);let source=h_zero(h_take(16384),16384);
    h_assert(a && video_async_pcm_wait(a,source,800)==1 && video_async_frame_wait(a,source)==1 &&
             !video_async_close(a) && !video_export_close(x),"wait for GPU after audio error");
    got=h_read(queued);h_assert(h_file_size==len && h_bytes(got,blob,len),"audio error publication");
    let audio=video_audio_open(sync);
    h_assert(audio && video_audio_samples(audio)==39200 && video_audio_seek(audio,39199) &&
             video_audio_read(audio) && video_audio_count(audio)==1,"queued audio length");
    video_audio_close(audio);
    h_print(1,"Synchronous and queued RDNA exports match for PCM, VRAM, RGBA and YUV inputs\n");
    return hsa_close();
}
