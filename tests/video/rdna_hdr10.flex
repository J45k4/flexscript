import "../../scripts/lib/host.flex";
import "../../libs/video/rdna_capture.flex";

fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(argc==2 && hsa_open(),"rdna_hdr10 KERNEL_DIR");
    let dir=load64(argv+8);let w=326;let h=202;let n=w*h;
    let cpu=video_hdr10_open(w,h,VIDEO_HDR_SCENE,0);
    let gpu=video_rdna_hdr10_open(dir,w,h);let tex=hsa_alloc_gpu(n*8);
    let p=h_take(n*8);let overlay=h_zero(h_take(n*4),n*4);let i=0;
    h_assert(cpu && gpu && tex,"HDR test resources");
    while i<n {
        let c=(i&65535)|(((i*271)&65535)<<16)|(((i*1901)&65535)<<32);
        if i<128 {c=i*0x000100010001;}
        store64(p+i*8,c);i=i+1;
    }
    h_assert(!hsa_upload(tex,p,n*8),"upload film");
    let ref=video_hdr10_convert(cpu,p);let result=video_rdna_hdr10_yuv(gpu,tex,n*8);
    h_assert(result && ref && h_bytes(result,ref,n*3),"CPU and RDNA PQ, primaries and subsampling");
    h_assert(!video_rdna_capture_yuv(gpu,tex,n*8) && !video_rdna_hdr10_yuv(gpu,tex,n*8-1) &&
             !video_rdna_hdr10_overlay(gpu,overlay,1) && video_rdna_hdr10_overlay(gpu,overlay,0) &&
             !video_rdna_hdr10_composite(gpu,tex,n*8) &&
             !video_rdna_hdr10_yuv(gpu,tex,n*8),"input type and incomplete overlay");
    bytes_store32(overlay,0xffffffff);
    h_assert(video_rdna_hdr10_overlay(gpu,overlay,1),"HUD");
    result=video_rdna_hdr10_yuv(gpu,tex,n*8);
    h_assert(result && (bytes_load32(result)&65535)==573 && h_bytes(result+2,ref+2,n*2-2),"SDR overlay on HDR");
    let composite=h_take(n*3);bytes_copy(composite,result,n*3);
    h_assert(!video_rdna_hdr10_composite(gpu,tex,n*8-1) && video_rdna_hdr10_composite(gpu,tex,n*8)==tex &&
             video_rdna_hdr10_overlay(gpu,0,0) && video_rdna_hdr10_yuv(gpu,tex,n*8) &&
             h_bytes(result,composite,n*3),"GPU encoder overlay");
    h_assert(!hsa_upload(tex,p,n*8) && !video_rdna_hdr10_composite(gpu,tex,n*8) && video_rdna_hdr10_yuv(gpu,tex,n*8) &&
             h_bytes(result,ref,n*3),"remove overlay");
    video_hdr10_close(cpu);video_rdna_capture_close(gpu);hsa_free(tex);
    h_print(1,"HDR10 CPU and RDNA output matched byte for byte\n");return hsa_close();
}
