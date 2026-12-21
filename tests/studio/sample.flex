import "demo.flex";

fn demo_mm(mm){return label_round(mm*65536,1000);}
fn demo_place(s,kind,name,x,y,z,sx,sy,sz,rgb){
    let id=stu_add(s,kind);let p=stu_pose(s,id);
    bytes_fill(stu_name(s,id),0,32);label_copy_text(stu_name(s,id),name,32);
    demo_vec(p+8,demo_mm(x),demo_mm(y),demo_mm(z));
    demo_vec(p+56,demo_mm(sx),demo_mm(sy),demo_mm(sz));stu_rgb(p,rgb);
    stu_apply(s,id);return p;
}
fn demo_key(s,id,t,x,y,z){
    studio_seek(s,t);let p=stu_pose(s,id);
    demo_vec(p+8,demo_mm(x),demo_mm(y),demo_mm(z));return stu_key_put(s,id);
}
fn demo_scene(){
    let s=studio_new();if !s{return 0;}
    let cam=stu_pose(s,0);bytes_fill(cam,0,128);
    store64(cam+48,9*STU_Q);store64(cam+56,35000);stu_apply(s,0);
    let giant=demo_place(s,1,"Pelagos",-1290,260,-1400,2250,2250,2250,0x52bbeb);
    store64(giant+112,3220);stu_apply(s,1);
    let moon=demo_place(s,1,"Copper moon",1470,-610,1200,720,720,720,0xff895d);
    store64(moon+104,890);store64(moon+112,2720);stu_apply(s,2);
    demo_place(s,1,"Icy satellite",-2210,-1430,1540,306,306,306,0xc0d3e2);
    let probe=demo_place(s,2,"Surveyor",2310,1290,200,192,145,145,0xe9bd87);
    demo_vec(probe+32,490000,-480000,265000);stu_apply(s,4);
    let wing=demo_place(s,2,"Solar array",2310,1290,200,616,98,24,0x5384d2);
    demo_vec(wing+32,490000,-480000,265000);stu_apply(s,5);
    demo_place(s,3,"Key light",-3690,2260,820,1000,1000,1000,0xffdfae);
    demo_key(s,2,0,800,540,-620);demo_key(s,2,1500,1560,-40,470);
    demo_key(s,2,3250,1470,-610,1200);demo_key(s,2,5000,135,-1120,1550);
    demo_key(s,2,6500,-730,-420,820);demo_key(s,2,8000,800,540,-620);
    demo_key(s,3,0,-2950,-430,730);demo_key(s,3,2500,-2210,-1430,1540);
    demo_key(s,3,4000,-1830,-1450,1540);demo_key(s,3,8000,-2950,-430,730);
    demo_key(s,0,0,0,0,0);demo_key(s,0,3250,0,0,0);demo_key(s,0,8000,0,0,0);
    studio_seek(s,0);stu_value(s,0,4,-3500);studio_seek(s,8000);stu_value(s,0,4,-3500);
    store64(s+8,2);studio_seek(s,3250);stu_reset_history(s);stu_note(s,"Scene loaded");return s;
}
fn demo_png(path){
    let lib=ffi_open("libpng16.so.16");if !lib{return 0;}
    let state=alloc(128);let ok=0;
    let write=ffi_symbol(lib,"png_image_write_to_file");
    if write && state>0{
        bytes_store32(state+8,1);bytes_store32(state+12,hud_w);
        bytes_store32(state+16,hud_h);bytes_store32(state+20,3);
        ok=ffi_call_i32(write,state,path,0,hud_pixels,0,0);
    }
    hud_release(state,128);ffi_close(lib);return ok;
}
// Inject through the real SDL queue to complete an unattended studio_run.
fn demo_queue_close(context){
    let e=alloc(128);if e<=0{return 0;}
    bytes_store32(e,0x300);bytes_store32(e+24,30);store8(e+36,1);
    let ok=stu_sdl("SDL_PushEvent",e,0,0,0,0,0)&255;
    bytes_store32(e+24,22);bytes_store32(e+32,64);
    ok=ok && (stu_sdl("SDL_PushEvent",e,0,0,0,0,0)&255);
    bytes_store32(e,0x100);ok=ok && (stu_sdl("SDL_PushEvent",e,0,0,0,0,0)&255);
    store64(context,ok);hud_release(e,128);return ok;
}
