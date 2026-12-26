// Compare the combined decode stages before cropping, chroma conversion
// or eight-bit rounding can conceal an error. Read back only in this test.
import "../../libs/video/rdna.flex";

// Compare the visible planes before RGB clipping could hide differences.
// The device uses padded NV12 and the oracle packs I420.
fn coded_av1(dir,path,r,ref) {
    let g=video_rdna_create(r,dir,VIDEO_RDNA_RGBA8,VIDEO_DECODE_VCN,0,0);
    h_assert(g,"AV1 fixed-function decoder");
    let device=load64(g+56);let stride=load64(device+96);let plane=stride*load64(device+104);
    let w=video_width(r);let h=video_height(r);let host=hsa_alloc_host(plane*3/2);
    h_assert(host,"NV12 readback allocation");
    let i=0;
    while i<video_frames(r) {
        let p=video_packet(r,i);let n=video_sample_size(r,i);
        let actual=vcn_dec_frame(g,load64(r+128),p,n,0,0);
        let expected=video_read_yuv(ref);
        h_assert(actual && expected && !hsa_call("hsa_memory_copy",host,actual,plane*3/2,0,0,0),"NV12 readback");
        let u=expected+w*h;let v=u+w*h/4;let y=0;
        while y<h {
            h_assert(bytes_common_prefix(host+y*stride,expected+y*w,w)==w,"VCN AV1 luma");
            if !(y&1) {
                let uv=host+plane+(y/2)*stride;let x=0;
                while x<w {
                    h_assert(load8(uv+x)==load8(u) && load8(uv+x+1)==load8(v),"VCN AV1 chroma");
                    u=u+1;v=v+1;x=x+2;
                }
            }
            y=y+1;
        }
        i=i+1;
    }
    h_print(1,h_cat3(path,"  matched VCN NV12=",h_cat(h_int(i),"\n")));
    hsa_free(host);video_rdna_close(g);return 1;
}
fn coded_movie(dir,path,vcn) {
    let r=video_open(path);let ref=video_open(path);
    h_assert(r && ref && video_decoder_ready(ref),"coded picture input");
    if !vid_planar(r) {video_close(ref);video_close(r);return 0;}
    if video_codec(r)==VIDEO_AV1 {
        if vcn {coded_av1(dir,path,r,ref);}
        video_close(ref);video_close(r);return 0;
    }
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
    h_assert(argc>=3,"rdna_coded KERNEL_DIR [--vcn] MOVIE ...");
    if !hsa_open() {h_die(hsa_error());}
    let vcn=h_equal(load64(argv+16),"--vcn");let i=2+vcn;
    while i<argc {
        let mark=h_mark();coded_movie(load64(argv+8),load64(argv+8*i),vcn);h_reset(mark);
        i=i+1;
    }
    return hsa_close();
}
