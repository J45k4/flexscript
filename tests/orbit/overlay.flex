// The flight display and captured movie must use identical HUD colours.
// Exercise every background value with every 8-bit tint alpha, including
// unaligned pairs, a final single pixel and both sides of the clip.
import "../../scripts/lib/host.flex";
import "../../libs/gui/overlay.flex";

fn background(i) {
    return (i&255)|((255-(i&255))<<8)|(((73*i)&255)<<16)|(((17*i)&255)<<24);
}
fn check_tint(rgb,alpha,expected) {
    let n=hud_w*hud_h;let i=0;
    while i<n {
        bytes_store32(hud_pixels+i*4,background(i));
        i=i+1;
    }
    hud_clip(1,1,257,2);
    hud_tint(-1,0,hud_w+2,hud_h,rgb,alpha);
    i=0;
    while i<n {
        bytes_store32(expected,background(i));
        let x=i%hud_w;let y=i/hud_w;
        if x>=1 && x<258 && y>=1 && y<3 {hud_blend(expected,rgb,alpha);}
        h_assert(bytes_load32(expected)==bytes_load32(hud_pixels+i*4),"packed tint differs from single pixel");
        i=i+1;
    }
    return 0;
}
fn main(argc,argv) {
    h_assert(hud_canvas(259,4),"HUD test canvas");
    let a=0;let expected=h_take(4);
    while a<=255 {
        check_tint(0x040a18,a,expected);check_tint(0xffffff,a,expected);check_tint(0x80ffc0,a,expected);a=a+1;
    }
    let p=alloc(4096);
    h_assert(p>0 && hud_canvas_from(32,32,p),"borrow canvas");
    hud_rect(0,0,32,32,0x34758c);
    h_assert(hud_canvas(10,10) && bytes_load32(p)==hud_pack(0x34758c),"replace borrowed canvas");
    h_assert(hud_canvas_from(32,32,p),"reuse borrowed canvas");
    hud_paint_close();
    h_assert(bytes_load32(p+4092)==hud_pack(0x34758c),"release borrowed canvas");
    syscall(11,p,4096,0,0,0,0);
    h_print(1,"HUD tint, clipping and borrowed display canvas passed.\n");return 0;
}
