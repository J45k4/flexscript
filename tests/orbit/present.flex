// The presenter owns no renderer or graphics context. Exercise the same
// surface and event code as the flight game using an opaque RGBA test card.
import "../../scripts/lib/host.flex";
import "../../libs/render/rdna_film/present.flex";

fn card(rgba,frame){
    let y=0;
    while y<360 {
        let w=rgba+y*640*4;let x=0;
        while x<640 {
            // Different red and blue bytes catch a missing ARGB conversion.
            bytes_store32(w+x*4,0xff000000|(frame+1)|((47+100*(x>=320))<<8)|((80+129*(y>=180))<<16));
            x=x+1;
        }
        y=y+1;
    }
    return rgba;
}
fn check_card(rgba,driver,pass){
    let win=film_window(rgba,640,360);
    let lib=load64(win);let handle=load64(win+8);let display=load64(win+32);
    let wayland=h_equal(driver,"wayland");
    h_assert(h_equal(ffi_call(film_sdl(lib,"SDL_GetCurrentVideoDriver"),0,0,0,0,0,0),driver),"wrong video driver");
    h_assert((load64(display)!=0)==wayland,"wrong software presentation path");
    let i=0;
    while i<32 {
        card(rgba,pass*32+i);
        h_assert(film_present(win),"early window close");
        i=i+1;
    }
    // A fast producer can fill all three buffers. Wait for one final
    // successful commit before the external readback.
    let ok=2;let limit=film_ticks(win)+3000;
    while ok==2 && film_ticks(win)<limit {ok=sdl_pixels_send(display,load64(win+16));}
    h_assert(ok==1,"last frame");
    h_assert(!ffi_call(film_sdl(lib,"SDL_GetRenderer"),handle,0,0,0,0,0),"unexpected SDL renderer");
    h_assert(!(ffi_call(film_sdl(lib,"SDL_GetWindowFlags"),handle,0,0,0,0,0)&0x30000002),"graphics context flag");
    h_assert(bytes_load32(rgba)==0xff502f00+(pass+1)*32,"changed source pixels");
    if wayland {
        h_assert(load64(display+216)>=1 && load64(display+216)<=3,"buffer lifetime");
        h_assert(wl_sync(display),"flush last frame");
        h_print(1,"ready\n");
        h_assert(syscall(0,0,win+64,1,0,0,0)==1,"readback acknowledgment");
    }
    film_window_close(win);
    return 0;
}
fn main(argc,argv){
    h_environment(argc,argv);
    h_assert(argc==2,"pass the expected video driver");
    let p=alloc(640*360*4);h_assert(p>0,"RGBA test image");
    check_card(p,load64(argv+8),0);
    check_card(p,load64(argv+8),1);
    syscall(11,p,640*360*4,0,0,0,0);
    h_print(1,"Software presentation and reopen passed.\n");
    return 0;
}
