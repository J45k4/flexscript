// The encoder must see the same pre-quantization bytes from an RGBA
// framebuffer and from a VRAM surface, including incomplete workgroups.
import "../../scripts/lib/host.flex";
import "../../libs/video/avc_input.flex";
import "../../libs/video/rdna_capture.flex";

fn check_capture(dir,w,h) {
    let mark=h_mark();let n=w*h;
    let c=video_rdna_capture_open(dir,w,h);let t=hsa_alloc_gpu(n*4);
    h_assert(c && t,"capture buffers");
    h_assert(!video_rdna_capture_yuv(c,t,n*4-1) && !video_rdna_capture_yuv(c,t+1,n*4) &&
             !video_rdna_capture_yuv(c,0,n*4),"invalid texture");
    hsa_pending_sync=1;
    let busy=!video_rdna_capture_yuv(c,t,n*4) && !video_rdna_capture_open(dir,w,h);
    hsa_pending_sync=0;h_assert(busy,"occupied capture queue");
    let rgba=h_take(n*4);let yuv=h_take(n*3/2);let pass=0;let seed=123;
    while pass<3 {
        let i=0;
        while i<n {
            seed=(seed*1664525+1013904223)&4294967295;
            let pixel=seed;if pass==1 {pixel=255<<(8*(i%3));}
            if pass==2 {pixel=0xffffffff*(i&1);}
            bytes_store32(rgba+4*i,pixel);i=i+1;
        }
        h_assert(!hsa_upload(t,rgba,n*4),"capture source upload");
        avce_rgba(rgba,w,h,yuv,w,n);
        let got=video_rdna_capture_yuv(c,t,n*4);
        h_assert(got && bytes_common_prefix(got,yuv,n*3/2)==n*3/2,"GPU vs CPU BT.709");
        pass=pass+1;
    }
    video_rdna_capture_close(c);hsa_free(t);h_reset(mark);return 1;
}
fn main(argc,argv) {
    h_assert(argc==2,"rdna_capture KERNEL_DIR");let dir=load64(argv+8);
    h_assert(!video_rdna_capture_open(dir,16,16),"closed HSA");
    if !hsa_open() {h_die(hsa_error());}
    h_assert(!video_rdna_capture_open(dir,1,1) && !video_rdna_capture_open(dir,16,15) &&
             !video_rdna_capture_open(dir,4096,4098) && !video_rdna_capture_open("",8,8),
             "bad capture arguments");
    check_capture(dir,2,2);check_capture(dir,126,14);check_capture(dir,128,64);
    check_capture(dir,130,62);check_capture(dir,960,540);
    h_print(1,"RDNA capture matched CPU BT.709 conversion\n");
    return hsa_close();
}
