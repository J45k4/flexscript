// Predecode distinct display frames before starting the timer. Measure
// synchronous packet production, or an entire recording session including
// optional audio, queue drain and publication. Inspect the file afterwards.
import "lib/video_bench.flex";
import "../libs/video/rdna_export.flex";

fn veb_load(r,frames,size,surface) {
    let mem=0;let stage=0;
    if surface {
        mem=hsa_alloc_gpu(size*frames);stage=hsa_alloc_host(size);
        h_assert(mem && stage,"VRAM fixture allocation");
    }else {
        mem=alloc(size*frames);h_assert(mem>0,"host fixture allocation");
    }
    let i=0;
    while i<frames {
        let p=mem+i*size;
        if surface {
            let rgba=video_read_frame(r);h_assert(rgba,"source RGBA frame");
            bytes_copy(stage,rgba,size);
            h_assert(!hsa_call("hsa_memory_copy",p,stage,size,0,0,0),"surface upload");
        }else {
            let yuv=video_read_yuv(r);h_assert(yuv,"source YUV frame");
            bytes_copy(p,yuv,size);
        }
        i=i+1;
    }
    hsa_free(stage);return mem;
}
// Throughput includes copying the input to a device queue slot, encoding,
// optional AAC and publication. Paced runs sleep until each producer tick.
// Record a late submission if it consumed the following frame's budget.
fn veb_record(dir,w,h,unique,repeat,qp,gop,output,bps,audio,mode,mem,bytes,slots) {
    let frames=unique*repeat;
    let x=video_export_create(VIDEO_AVC,w,h,60,1,gop,frames,qp,0);
    h_assert(x && (!bps || video_export_bitrate(x,bps)) && (!audio || video_export_wav(x,audio,0)) &&
             video_export_rdna(x,dir) && video_export_file(x,output,0),"export session");
    let paced=h_equal(mode,"paced");let queue=0;
    if !h_equal(mode,"record") {
        queue=video_export_queue(x,slots);h_assert(queue,"asynchronous export");
        h_print(1,h_cat3("  queue slots=",h_int(slots),"\n"));
    }
    let times=h_take(8*frames);let late_start=0;let late_full=0;let max_pending=0;let copy_peak=0;
    let clock=h_take(16);let i=0;let start=veb_now(clock);let late=0;let blocked=0;let peak=0;let peak_at=0;
    while i<frames {
        if i && paced {veb_wait(clock,start+i*1000000000/60);}
        let before=veb_now(clock);let p=mem+bytes*(i%unique);let ok=0;let full=0;
        if queue {
            let rc=video_async_surface(queue,p,bytes);
            if !rc {full=1;blocked=blocked+1;rc=video_async_surface_wait(queue,p,bytes);}
            ok=rc==1;
        }else {ok=video_export_surface(x,p,bytes);}
        if !ok {video_async_abort(queue);video_export_abort(x);h_die("device submission");}
        let now=veb_now(clock);let elapsed=now-before;
        store64(times+8*i,elapsed/1000);
        if queue {
            let pending=video_async_pending(queue);
            if pending>max_pending {max_pending=pending;}
            if !full && elapsed>copy_peak {copy_peak=elapsed;}
        }
        if elapsed>peak {peak=elapsed;peak_at=i;}
        i=i+1;let deadline=start+i*1000000000/60;
        if paced && now>deadline {
            late=late+1;
            if before>deadline {late_start=late_start+1;}
            else if full {late_full=late_full+1;}
        }
    }
    let submitted=veb_now(clock);
    h_assert(!queue || video_async_close(queue),"drain queue");
    h_assert(video_export_finish(x) && video_export_packets(x)==frames,"finish export");
    h_assert(video_export_close(x),"publish export");
    let end=veb_now(clock);let ns=end-start;
    h_print(1,h_cat3("  mode=",mode,h_cat("  frames/s=",veb_fps(frames,ns))));
    h_print(1,h_cat3("  total us=",h_int(ns/1000),h_cat("  drain+close us=",h_int((end-submitted)/1000))));
    h_print(1,h_cat3("\n  producer peak us=",h_int(peak/1000),h_cat(" at frame ",h_int(peak_at))));
    h_print(1,h_cat("  p99 us=",h_int(veb_p99(times,frames,peak))));
    h_print(1,h_cat("  queue full=",h_int(blocked)));
    if queue {
        h_print(1,h_cat("\n  peak pending=",h_int(max_pending)));
        h_print(1,h_cat("  peak us with free slot=",h_int(copy_peak/1000)));
    }
    if paced {
        h_print(1,h_cat("\n  missed 60 Hz producer deadlines=",h_int(late)));
        h_print(1,h_cat("  already late=",h_int(late_start)));
        h_print(1,h_cat("  queue full at entry=",h_int(late_full)));
        h_print(1,h_cat("  free slot at entry=",h_int(late-late_start-late_full)));
    }
    veb_check(output,frames,bps,audio);
    h_print(1,"\n");hsa_free(mem);return hsa_close();
}
fn main(argc,argv) {
    let repeat=1;let slots=0;let options=1;
    while argc>=5 && options {
        let opt=load64(argv+8*(argc-2));let value=load64(argv+8*(argc-1));
        if h_equal(opt,"--repeat") {repeat=h_number(value);argc=argc-2;}
        else if h_equal(opt,"--slots") {
            slots=h_number(value);h_assert(slots>=1 && slots<=64,"expected 1..64 slots");argc=argc-2;
        }else {options=0;}
    }
    h_assert(argc>=3 && argc<=10,"bench-video-encode KERNEL_DIR INPUT.mp4 [FRAMES [QP [GOP [yuv|surface|record|queued|paced [OUTPUT.mp4 [BPS [SOUND.wav]]]]]]] [--repeat N] [--slots N]");
    let dir=load64(argv+8);let path=load64(argv+16);
    let r=video_open(path);h_assert(r && video_decoder_ready(r),"source video");
    let w=video_width(r);let h=video_height(r);let frames=video_frames(r);
    let qp=21;let interval=60;let surface=0;let output=0;
    if argc>=4 {frames=vid_min(frames,h_number(load64(argv+24)));}
    if argc>=5 {qp=h_number(load64(argv+32));}
    if argc>=6 {interval=h_number(load64(argv+40));}
    let session=0;let extra=0;let audio=0;
    if argc>=7 {
        let form=load64(argv+48);
        if h_equal(form,"record") || h_equal(form,"queued") || h_equal(form,"paced") {session=form;}
        surface=session || h_equal(form,"surface");
        h_assert(surface || h_equal(form,"yuv"),"input mode");
    }
    if argc>=8 {
        output=load64(argv+56);let len=file_atomic_len(output,4064);
        h_assert(len>0 && vrp_distinct(output,len,path),"distinct output path");
    }
    h_assert((session && output) || (!session && argc<=8),"record, queued and paced require OUTPUT.mp4");
    if argc>=9 {extra=h_number(load64(argv+64));}
    if argc>=10 {audio=load64(argv+72);h_assert(!h_equal(audio,output),"distinct audio and output");}
    let bytes=w*h*3/2;
    if surface {bytes=w*h*4;}else {h_assert(video_yuv_bytes(r)==bytes,"source must be 8-bit 4:2:0");}
    h_assert(frames>0 && bytes*frames<=2147483648,"choose a positive frame count fitting 2 GiB of fixture storage");
    h_assert(repeat>=1 && repeat<=1000000/frames && (session || repeat==1),
             "repeat needs a recording mode and at most one million total frames");
    h_assert(!slots || (session && !h_equal(session,"record") && slots*bytes<=536870912),
             "slots require queued or paced mode and at most 512 MiB of surfaces");
    if !slots {slots=4;}
    if !hsa_open() {h_die(hsa_error());}
    let mode="host YUV";if surface {mode="VRAM RGBA";}
    h_print(1,h_cat3(hsa_device_name(),"  ",path));
    h_print(1,h_cat3("  ",h_int(w),h_cat("x",h_int(h))));
    h_print(1,h_cat3("  frames=",h_int(frames),h_cat("  QP=",h_int(qp))));
    h_print(1,h_cat3("  GOP=",h_int(interval),h_cat3("  ",mode,"\n")));
    if repeat>1 {h_print(1,h_cat3("  passes=",h_int(repeat),h_cat3("  total frames=",h_int(repeat*frames),"\n")));}
    let mem=veb_load(r,frames,bytes,surface);video_close(r);
    if session {return veb_record(dir,w,h,frames,repeat,qp,interval,output,extra,audio,session,mem,bytes,slots);}
    let e=0;
    if output {e=video_mp4_open(output,w,h,60,1,interval,frames,qp);}
    else {e=video_h264_open(w,h,60,1,interval,qp);}
    h_assert(e,"encoder open");
    let g=video_rdna_encoder_open(dir,e);h_assert(g,"RDNA encoder open");
    let t=h_take(16);let ring=h_take(480);let size=0;
    let slow=0;let first=0;let peak=0;let peakAt=0;let idr=0;let keys=0;
    let i=0;let start=veb_now(t);let now=start;
    while i<frames {
        store64(ring+8*(i%60),now);
        let packet=0;let src=mem+i*bytes;
        if surface {packet=video_rdna_encoder_surface(g,src,bytes);}
        else {packet=video_rdna_encoder_yuv(g,src);}
        let n=video_h264_size(e);let key=video_h264_is_key(e);
        if !packet || (output && !video_mp4_sample(load64(e+120),packet,n,key)) {
            video_rdna_encoder_close(g);
            if output {video_mp4_abort(e);}else {video_h264_close(e);}
            h_die("encoding or sample write");
        }
        size=size+n;
        let before=now;now=veb_now(t);let elapsed=now-before;
        if elapsed>peak {peak=elapsed;peakAt=i;}
        if key {idr=idr+elapsed;keys=keys+1;}
        i=i+1;
        if i>=60 {
            let window=now-load64(ring+8*(i%60));
            if window>slow {slow=window;first=i-60;}
        }
    }
    let ns=now-start;
    video_rdna_encoder_close(g);
    if output {h_assert(video_mp4_close(e),"finish MP4");}else {video_h264_close(e);}
    if surface {hsa_free(mem);}else {syscall(11,mem,bytes*frames,0,0,0,0);}
    h_print(1,h_cat3("  us/frame=",h_int(ns/(frames*1000)),h_cat("  frames/s=",veb_fps(frames,ns))));
    h_print(1,h_cat3("  bytes=",h_int(size),h_cat("  kb/s at 60 fps=",h_int(480*size/(1000*frames)))));
    h_print(1,h_cat3("\n  IDR us/frame=",h_int(idr/(keys*1000)),""));
    if frames>keys {h_print(1,h_cat("  P us/frame=",h_int((ns-idr)/((frames-keys)*1000))));}
    h_print(1,h_cat3("  slowest us=",h_int(peak/1000),h_cat3(" at frame ",h_int(peakAt),"\n")));
    if slow {
        h_print(1,h_cat3("  slowest 60 frames from ",h_int(first),h_cat3("  frames/s=",veb_fps(60,slow),"\n")));
    }
    return hsa_close();
}
