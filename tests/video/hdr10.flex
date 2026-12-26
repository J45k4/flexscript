// Native transfer-function tests. With arguments, convert a packed
// picture from a file, and write its exact pre-quantization 10-bit YUV.
import "../../scripts/lib/host.flex";
import "../../libs/video/hdr10.flex";

fn test_pq(nits,expected) {
    let v=vh_pq(nits<<16);let diff=v-expected;
    h_assert(diff>= -640 && diff<=640,"ST 2084 forward transfer");
    diff=vh_eotf(expected)-(nits<<16);
    h_assert(diff>= -256 && diff<=256,"ST 2084 inverse transfer");
    return 1;
}
fn test_hdr_grey(mode,peak,pixel,code) {
    let c=video_hdr10_open(2,2,mode,peak);let rgb=h_take(32);let i=0;
    while i<4 {store64(rgb+8*i,pixel);i=i+1;}
    let yuv=video_hdr10_convert(c,rgb);
    h_assert(yuv && load64(yuv)==code*0x0001000100010001 && bytes_load32(yuv+8)==0x02000200,
             "HDR grey must have neutral chroma and expected luma");
    video_hdr10_close(c);return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    if argc==6 {
        let w=h_number(load64(argv+8));let h=h_number(load64(argv+16));
        let mode=h_number(load64(argv+24));let peak=h_number(load64(argv+32));
        let rgb=h_read(load64(argv+40));let stride=8;if mode==VIDEO_HDR_SRGB {stride=4;}
        let c=video_hdr10_open(w,h,mode,peak);
        h_assert(c && h_file_size==w*h*stride,"colour arguments");
        let yuv=video_hdr10_convert(c,rgb);
        h_assert(yuv && h_write(1,yuv,w*h*3)==w*h*3,"colour output");return video_hdr10_close(c);
    }
    h_assert(argc==1,"hdr10 [WIDTH HEIGHT MODE PEAK INPUT]");
    test_pq(0,785);test_pq(1,161003004);test_pq(10,321799450);
    test_pq(100,545545051);test_pq(203,623509938);test_pq(400,700700934);
    test_pq(600,747640082);test_pq(1000,807268198);test_pq(10000,1073741824);
    test_hdr_grey(VIDEO_HDR_SCENE,0,0,64);
    test_hdr_grey(VIDEO_HDR_SCENE,0,0x100010001000,573);
    test_hdr_grey(VIDEO_HDR_SCENE,0,0xffffffffffff,723);
    test_hdr_grey(VIDEO_HDR_LINEAR,1000,0xffffffffffff,723);
    test_hdr_grey(VIDEO_HDR_SRGB,0,0x00ffffff00ffffff,573);
    test_hdr_grey(VIDEO_HDR_SRGB16,0,0xffffffffffff,573);
    h_assert(!video_hdr10_open(3,2,VIDEO_HDR_SCENE,0) && !video_hdr10_open(2,2,VIDEO_HDR_LINEAR,1001) &&
             !video_hdr10_open(2,2,VIDEO_HDR_LINEAR,0) && !video_hdr10_open(2,2,4,0) &&
             !video_hdr10_convert(0,0),"invalid conversions");
    h_print(1,"HDR10 transfer functions and 203-nit reference white passed\n");return 0;
}
