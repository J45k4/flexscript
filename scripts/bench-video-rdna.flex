// Compare the same display frames. Exclude open/module compilation, include
// decoding, staging, any reference transfers and the final dispatch fence.
import "../libs/video/rdna.flex";

fn vb_clock(t) {
    h_assert(!syscall(228,1,t,0,0,0,0),"monotonic clock");
    return load64(t)*1000000000+load64(t+8);
}
fn vb_decimal(value) {
    let tail=h_int(value%100);
    if value%100<10 {tail=h_cat("0",tail);}
    return h_cat3(h_int(value/100),".",tail);
}
fn vb_report(label,ns,n) {
    h_assert(ns>0,"positive elapsed time");
    h_print(1,h_cat(label,h_cat("  us/frame=",h_int(ns/(1000*n)))));
    h_print(1,h_cat3("  frames/s=",vb_decimal((100000000000*n+ns/2)/ns),"\n"));return 0;
}
fn vb_cpu(path,frames,t) {
    let r=video_open(path);h_assert(video_decoder_ready(r),"video decoder");
    let n=video_width(r)*video_height(r)*4;
    let host=hsa_alloc_host(n);let gpu=hsa_alloc_gpu(n);
    h_assert(host && gpu,"RGBA transfer buffers");
    let cpu=0;let start=vb_clock(t);let i=0;
    while i<frames {
        let before=vb_clock(t);let p=video_read_frame(r);
        cpu=cpu+vb_clock(t)-before;h_assert(p,"CPU decode");
        bytes_copy(host,p,n);
        h_assert(!hsa_call("hsa_memory_copy",gpu,host,n,0,0,0),"RGBA upload");i=i+1;
    }
    let total=vb_clock(t)-start;
    vb_report("CPU to RAM          ",cpu,frames);
    vb_report("CPU + upload RGBA8  ",total,frames);
    hsa_free(host);hsa_free(gpu);video_close(r);return total;
}
fn vb_rdna(dir,path,frames,t,format,mode,label) {
    let r=video_open(path);let g=video_rdna_create(r,dir,format,mode,0,0);
    h_assert(g,"RDNA output");
    // Measure contiguous windows. Averages alone can hide heavy scenes
    // or the cost of decoding reference pictures ahead of display.
    let ring=h_take(24*8);let slow=0;let first=0;
    let start=vb_clock(t);let now=start;let i=0;
    while i<frames {
        store64(ring+8*(i%24),now);
        h_assert(video_rdna_next(g),"RDNA decode");i=i+1;now=vb_clock(t);
        if i>=24 {
            let elapsed=now-load64(ring+8*(i%24));
            if elapsed>slow {slow=elapsed;first=i-24;}
        }
    }
    let total=now-start;
    if mode==VIDEO_DECODE_AUTO && !video_rdna_accelerated(g) {label="CPU decode + linear ";}
    vb_report(label,total,frames);
    if frames>24 {
        h_print(1,h_cat3("  slowest 24 frames from ",h_int(first),"  frames/s="));
        h_print(1,h_cat(vb_decimal((2400000000000+slow/2)/slow),"\n"));
    }
    video_rdna_close(g);video_close(r);return total;
}
fn main(argc,argv) {
    let vcn=argc>=4 && h_equal(load64(argv+8*(argc-1)),"--vcn");
    if vcn {argc=argc-1;}
    h_assert(argc==3 || argc==4,"bench-video-rdna KERNEL_DIR MOVIE [FRAMES] [--vcn]");
    let dir=load64(argv+8);let path=load64(argv+16);
    let r=video_open(path);h_assert(r,"video track");
    let frames=video_frames(r);let planar=vid_planar(r);let av1=video_codec(r)==VIDEO_AV1;
    h_assert(!vcn || av1,"VCN playback requires AV1");
    if argc==4 {frames=vid_min(frames,h_number(load64(argv+24)));}
    h_assert(frames>0,"positive frame count");
    if !hsa_open() {h_die(hsa_error());}
    h_print(1,h_cat3(hsa_device_name(),"  ",path));
    h_print(1,h_cat3("  ",h_int(video_width(r)),h_cat("x",h_int(video_height(r)))));
    h_print(1,h_cat3("  frames=",h_int(frames),"\n"));video_close(r);
    let t=h_take(16);
    if vcn {
        vb_rdna(dir,path,frames,t,VIDEO_RDNA_RGBA8,VIDEO_DECODE_VCN,"VCN decode + RGBA8  ");
        vb_rdna(dir,path,frames,t,VIDEO_RDNA_LINEAR,VIDEO_DECODE_VCN,"VCN decode + linear ");
        return hsa_close();
    }
    let cpu=vb_cpu(path,frames,t);
    let gpu=vb_rdna(dir,path,frames,t,VIDEO_RDNA_RGBA8,VIDEO_DECODE_CPU,"RDNA output RGBA8   ");
    if planar && !av1 {
        gpu=vb_rdna(dir,path,frames,t,VIDEO_RDNA_RGBA8,VIDEO_DECODE_RDNA,"RDNA decode + RGBA8 ");
    }
    vb_rdna(dir,path,frames,t,VIDEO_RDNA_LINEAR,VIDEO_DECODE_AUTO,"RDNA auto + linear  ");
    h_print(1,h_cat3("RGBA8 speedup over CPU + upload  ",vb_decimal((cpu*100+gpu/2)/gpu),"x\n"));
    return hsa_close();
}
