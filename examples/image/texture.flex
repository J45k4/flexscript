import "../../libs/image/video-rdna.flex";
import "../../scripts/lib/host.flex";

fn main(argc,argv) {
    h_assert(argc>=4 && argc<=10,"texture KERNELS INPUT OUTPUT.mp4 [DENOISE [SHARPEN [SCALE [RATE_MULTIPLIER [SMOOTHING [CROP_PER_MILLE]]]]]]");
    let denoise=20;let sharpen=32;let scale=1;
    if argc>=5 {denoise=h_number(load64(argv+32));}
    if argc>=6 {sharpen=h_number(load64(argv+40));}
    if argc>=7 {scale=h_number(load64(argv+48));}
    let factor=1;let smoothing=1;let crop=0;
    if argc>=8 {factor=h_number(load64(argv+56));}
    if argc>=9 {smoothing=h_number(load64(argv+64));}
    if argc==10 {crop=h_number(load64(argv+72));}
    let c=image_context_scalar();h_assert(c,"image context");
    if !hsa_open() {h_die(hsa_error());}
    let input=load64(argv+16);let output=load64(argv+24);let dir=load64(argv+8);
    let ok=0;
    if argc>=8 {ok=image_video_enhance_rdna(c,input,output,dir,denoise,sharpen,scale,factor,smoothing,crop);}
    else {ok=image_video_rdna(c,input,output,dir,denoise,sharpen,scale);}
    hsa_close();
    if !ok {h_die(image_error(c));}
    return image_context_free(c);
}
