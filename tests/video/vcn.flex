// Opt-in test on an AMD GPU with AVC, HEVC and AV1 encode entry points.
// Each run records the same unaligned crop via host and shared surfaces.
import "../../scripts/lib/host.flex";
import "../../libs/video/vcn.flex";
import "../../libs/video/rdna_capture.flex";
import "../../libs/video/export.flex";
import "../../libs/video/read.flex";

fn test_vcn_codec(i) {
    if i==0 {return VIDEO_AVC;}if i==1 {return VIDEO_HIGH;}
    if i==2 {return VIDEO_HEVC;}if i==3 {return VIDEO_HEVC10;}
    return VIDEO_AV1;
}
fn test_vcn_record(d,path,codec,mode,dir) {
    let ten=codec==VIDEO_HEVC10;
    let w=322;let h=182;let bytes=(w*h*4)<<ten;let n=53;
    let x=video_export_open(video_encoder_vcn(),d,codec,w,h,60,1,25,n,20,0);
    h_assert(x && h_equal(video_export_backend(x),"vcn") && !video_export_threads(x,2) &&
             video_export_file(x,path,0),"open VCN session");
    let pixels=h_take(bytes);let tex=0;let a=0;let cap=0;let cpu=0;
    if ten {cpu=video_hdr10_open(w,h,VIDEO_HDR_SCENE,0);h_assert(cpu,"linear input");}
    if mode {
        tex=hsa_alloc_gpu(bytes);
        let surface=VIDEO_SURFACE_HSA_RGBA8;if ten {surface=VIDEO_SURFACE_HSA_SCENE;}
        h_assert(tex && video_export_surface_type(x)==surface,"shared HSA input");
    }
    if mode==2 {
        a=video_export_queue(x,3);
        if ten {cap=video_rdna_hdr10_open(dir,w,h);}else {cap=video_rdna_capture_open(dir,w,h);}
        h_assert(a && cap,"queued input");
    }
    let t=0;
    while t<n {
        let i=0;
        while i<w*h {
            let r=(i%w+3*t)&255;let g=(i/w+t)&255;let b=((i/w+i%w)/2+5*t)&255;
            if ten {store64(pixels+i*8,(r*257)|((g*63)<<16)|((b*19)<<32));}
            else {bytes_store32(pixels+i*4,r|(g<<8)|(b<<16)|(255<<24));}
            i=i+1;
        }
        if !mode && ten {h_assert(video_export_yuv10(x,video_hdr10_convert(cpu,pixels)),"host 10-bit");}
        else if !mode {h_assert(video_export_frame(x,pixels),"host pixels");}
        else if !a {
            h_assert(!hsa_upload(tex,pixels,bytes) && video_export_surface(x,tex,bytes),"direct pixels");
        }else if !(t&3) {
            let dst=video_async_target_wait(a);
            h_assert(dst && !hsa_upload(dst,pixels,bytes) && video_async_surface_wait(a,dst,bytes)==1,"borrowed slot");
        }else if (t&3)==1 {
            h_assert(!hsa_upload(tex,pixels,bytes) && video_async_surface_wait(a,tex,bytes)==1,"copy device pixels");
            bytes_fill(pixels,0,bytes);h_assert(!hsa_upload(tex,pixels,bytes),"reuse source");
        }else if (t&3)==2 {
            if ten {h_assert(video_async_yuv10_wait(a,video_hdr10_convert(cpu,pixels))==1,"queue host 10-bit");}
            else {h_assert(video_async_frame_wait(a,pixels)==1,"queue host RGBA");}
            bytes_fill(pixels,0,bytes);
        }else {
            h_assert(!hsa_upload(tex,pixels,bytes),"upload input");
            let yuv=0;
            if ten {
                yuv=video_rdna_hdr10_yuv(cap,tex,bytes);
                h_assert(yuv && video_async_yuv10_wait(a,yuv)==1,"queue PQ");
            }else {
                yuv=video_rdna_capture_yuv(cap,tex,bytes);
                h_assert(yuv && video_async_yuv_wait(a,yuv)==1,"queue I420");
            }
            bytes_fill(yuv,1,(w*h*3/2)<<ten);
        }
        t=t+1;
    }
    if a {h_assert(video_async_close(a),"drain");video_rdna_capture_close(cap);}
    if tex {hsa_free(tex);}video_hdr10_close(cpu);
    h_assert(video_export_close(x),"publish");
    return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(argc==3 || argc==4,"vcn KERNEL_DIR TEST_DIR [RENDER_NODE]");
    let dir=load64(argv+8);let path=load64(argv+16);let node=0;if argc==4 {node=load64(argv+24);}
    let driver=video_encoder_vcn();
    h_assert(!video_vcn_open("/dev/null",0) && !video_vcn_open(node,dir) &&
             !video_encoder_caps(driver,0,VIDEO_AVC),"reject invalid device or missing HSA");
    let d=video_vcn_open(node,0);h_assert(d && video_vcn_vendor(d),"AMD VA display");
    h_print(1,h_cat(video_vcn_vendor(d),"\n"));
    let host=VIDEO_CAP_RGBA|VIDEO_CAP_YUV|VIDEO_CAP_ASYNC;
    h_assert(!video_encoder_caps(driver,d,VIDEO_QTRLE) &&
             !video_export_open(driver,d,VIDEO_HIGH,64,64,30,1,60,0,20,2) &&
             !video_export_open(driver,d,VIDEO_AVC,8192,64,30,1,60,0,20,0),"capability checks");
    let i=0;
    while i<5 {
        let codec=test_vcn_codec(i);let caps=host;
        if codec==VIDEO_HEVC10 {caps=VIDEO_CAP_YUV10|VIDEO_CAP_ASYNC;}
        h_assert(video_encoder_caps(driver,d,codec)==caps,"VCN host profile");
        test_vcn_record(d,h_cat3(path,"/vcn-",h_cat(h_int(i),".mp4")),codec,0,dir);i=i+1;
    }
    video_vcn_close(d);
    h_assert(hsa_open(),"HSA");
    h_assert(!video_vcn_open(node,"/no/kernels"),"missing converter");
    d=video_vcn_open(node,dir);
    h_assert(d && video_encoder_caps(driver,d,VIDEO_AVC)==(host|VIDEO_CAP_SURFACE|VIDEO_CAP_TARGET),"VCN plus HSA");
    let scratch=h_cat(path,"/vcn-check.mp4");i=0;
    while i<5 {
        let codec=test_vcn_codec(i);
        let movie=h_cat3(path,"/vcn-",h_cat(h_int(i),".mp4"));
        let data=h_read(movie);let size=h_file_size;
        let mode=1;
        while mode<=2 {
            test_vcn_record(d,scratch,codec,mode,dir);
            let got=h_read(scratch);
            h_assert(size==h_file_size && h_bytes(data,got,size),"host, direct and mixed queue outputs differ");
            mode=mode+1;
        }
        let r=video_open(movie);
        let format=codec;if i==1 {format=VIDEO_AVC;}if i==3 {format=VIDEO_HEVC;}
        h_assert(r && video_width(r)==322 && video_height(r)==182 && video_frames(r)==53 &&
                 video_codec(r)==format && video_depth(r)==8+2*(i==3) && video_is_hdr10(r)==(i==3),
                 "VCN format, depth and crop");
        if i<2 {h_assert(load8(video_config(r)+1)==66+i*34,"AVC profile");}
        let j=0;
        while j<53 {
            h_assert(video_is_key(r,j)==(j%25==0) && video_read_yuv(r),"native decode and sync flags");j=j+1;
        }
        h_assert(video_seek(r,52) && video_read_yuv(r) && video_seek(r,25) && video_read_yuv(r),"random access");
        h_print(1,h_cat3("VCN passed ",movie,"\n"));video_read_close(r);i=i+1;
    }
    let x=video_export_open(driver,d,VIDEO_AVC,128,128,60,1,16,1,20,0);
    let previous=h_read(scratch);let n=h_file_size;
    h_assert(x && video_export_file(x,scratch,0),"rollback setup");
    let q=video_export_queue(x,2);let p=video_async_target_wait(q);
    h_assert(p && video_async_surface(q,p,65535)== -1 && !video_async_close(q) &&
             !video_export_close(x),"reject undersized slot");
    let got=h_read(scratch);h_assert(n==h_file_size && h_bytes(previous,got,n),"failed output was published");
    video_vcn_close(d);h_print(1,"VCN host, shared GPU and queued recordings match for all five profiles\n");
    return hsa_close();
}
