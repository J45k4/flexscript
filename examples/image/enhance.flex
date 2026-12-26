import "../../libs/image/video.flex";
import "../../scripts/lib/host.flex";

fn main(argc,argv) {
    h_assert(argc>=3 && argc<=6,"enhance INPUT OUTPUT.mp4 [RATE_MULTIPLIER [SMOOTHING [CROP_PER_MILLE]]]");
    let factor=2;let smoothing=1;let crop=0;
    if argc>=4 {factor=h_number(load64(argv+24));}
    if argc>=5 {smoothing=h_number(load64(argv+32));}
    if argc==6 {crop=h_number(load64(argv+40));}
    let c=image_context_scalar();h_assert(c,"image context");
    if !image_video_enhance(c,load64(argv+8),load64(argv+16),factor,smoothing,crop) {h_die(image_error(c));}
    return image_context_free(c);
}
