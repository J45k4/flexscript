// Compare the combined decode stages before cropping, chroma conversion
// or eight-bit rounding can conceal an error. Read back only in this test.
import "../../libs/video/rdna.flex";

fn coded_movie(dir,path) {
    let r=video_open(path);let ref=video_open(path);
    h_assert(r && ref && video_decoder_ready(ref),"coded picture input");
    if !vid_planar(r) {video_close(ref);video_close(r);return 0;}
    let g=video_rdna_create(r,dir,VIDEO_RDNA_RGBA8,VIDEO_DECODE_RDNA,0,0);
    h_assert(g,"accelerated decoder");
    let cpu=load64(ref+128);let gpu=load64(r+128);
    let avc=video_codec(r)==VIDEO_AVC;let bytes=3*load64(cpu+528);
    if avc {bytes=load64(cpu+48)*load64(cpu+56)*384;}
    let host=hsa_alloc_host(bytes);h_assert(host,"coded picture readback");
    let i=0;
    while i<video_frames(r) {
        let p=video_packet(r,i);let n=video_sample_size(r,i);
        h_assert(p && n,"compressed packet");
        let expected=0;
        if avc {expected=avc_decode_coded(cpu,p,n,0,0,0);}
        else {expected=hevc_decode_coded(cpu,p,n,0,0,0);}
        let src=vid_gpu_decode(g,gpu,p,n,load64(g+24),0);
        h_assert(expected && src && !hsa_pending_sync,"coded picture pair");
        let actual=host;
        if avc && src==load64(load64(g+64)+16) {actual=src;}
        else {h_assert(!hsa_call("hsa_memory_copy",host,src,bytes,0,0,0),"coded YUV transfer");}
        let j=bytes_common_prefix(expected,actual,bytes);
        if j<bytes {
            h_print(2,h_cat3(path," sample ",h_int(i)));
            h_print(2,h_cat(" byte ",h_int(j)));
            h_print(2,h_cat(" CPU ",h_int(load8(expected+j))));
            h_die(h_cat(" RDNA ",h_int(load8(actual+j))));
        }
        i=i+1;
    }
    h_print(1,h_cat3(path,"  matched coded YUV=",h_cat(h_int(i),"\n")));
    hsa_free(host);video_rdna_close(g);video_close(ref);video_close(r);return 0;
}
fn main(argc,argv) {
    h_assert(argc>=3,"rdna_coded KERNEL_DIR MOVIE ...");
    if !hsa_open() {h_die(hsa_error());}
    let i=2;
    while i<argc {
        let mark=h_mark();coded_movie(load64(argv+8),load64(argv+8*i));h_reset(mark);
        i=i+1;
    }
    return hsa_close();
}
