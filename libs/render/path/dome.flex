// Bake the analytic celestial background as a portable 2:1 Radiance map.
// Same orientation as asset_hdr_direction, +X at the centre, +Y at the top.
import "host.flex";
import "../../assets/hdri.flex";
fn path_planet_hdr(w,dir,width) {
    if !w || load64(w+272)!=2 || load64(w+336) || width<8 || width>5792 || width%2 {return 0;}
    let height=width/2;let n=width*height;let image=asset_hdr_create(width,height);
    if !image {return 0;}
    let size=512+32*(width+height);let mark=h_mark();let src=h_take(size);let args=h_zero(h_take(64),64);
    sc_words(src,w,512);store64(args,width);
    let i=0;
    while i<2*(width+height) {
        let a=((2*i+1)*6283185)/(4*width)-3141593;
        if i>=2*width {a=1570796-((2*(i-2*width)+1)*3141593)/(4*height);}
        let dst=src+512+16*i;
        store64(dst,sc_cos(a));store64(dst+8,sc_sin(a));i=i+1;
    }
    let input=film_upload(src,size);let output=film_memory(24*n);let program=film_program(dir,"dome");
    film_dispatch(program,n,input,output,args);
    film_check(hsa_download(asset_hdr_pixels(image),output,24*n));
    film_check(hsa_free(input));film_check(hsa_free(output));hsa_unload_module(program);
    h_reset(mark);return image;
}
