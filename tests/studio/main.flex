import "ui.flex";

fn demo_float(n){
    if !n{return 0;}let sign=0;if n<0{sign=0x80000000;n=-n;}
    let bit=word_high_bit(n);return sign|((127+bit)<<23)|((n<<(23-bit))&8388607);
}
fn demo_send_mouse(type,x,y,button){
    let e=stu_event;bytes_fill(e,0,128);bytes_store32(e,type);
    store8(e+24,button);store8(e+26,1);bytes_store32(e+28,demo_float(x));bytes_store32(e+32,demo_float(y));
    return stu_native_event(e);
}
fn demo_send_key(key,mod){
    bytes_fill(stu_event,0,128);bytes_store32(stu_event,0x300);bytes_store32(stu_event+24,key);
    bytes_store32(stu_event+32,mod);store8(stu_event+36,1);return stu_native_event(stu_event);
}
fn demo_send_text(text){
    bytes_fill(stu_event,0,128);bytes_store32(stu_event,0x303);store64(stu_event+24,text);
    return stu_native_event(stu_event);
}
fn demo_native(){
    let s=studio_new();let path="build/studio-test/native.studio";
    verify_studio(studio_save(s,path),"create native loop test document");
    verify_studio(stu_ui_open(0,s,path,1024,720) && stu_window_open(),"open SDL3 software surface");
    verify_studio(!(stu_sdl("SDL_GetWindowFlags",stu_window,0,0,0,0,0)&0x30000002),"graphics context flag set");
    verify_studio(stu_sdl("SDL_SetWindowSize",stu_window,800,540,0,0,0)&255,"resize software window");
    verify_studio(stu_window_size() && hud_w>=1024 && hud_h>=720,"minimum layout on compact screen");
    stu_draw();verify_studio(stu_present(),"blit and update SDL surface");
    verify_studio(!stu_sdl("SDL_GetRenderer",stu_window,0,0,0,0,0),"unexpected SDL renderer");
    let tile=stu_find(STU_ADD+2);
    let x=(load64(tile+8)+20)*stu_window_w/hud_w;let y=(load64(tile+16)+20)*stu_window_h/hud_h;
    demo_send_mouse(0x401,x,y,1);demo_send_mouse(0x402,x,y,1);
    verify_studio(studio_count(s)==1 && load64(studio_object(s,0))==2,"scaled SDL pointer maps to box button");
    demo_send_key(59,0);verify_studio(stu_typing && stu_edit==STU_NAME,"SDL text entry enabled");
    demo_send_text("Box A");demo_send_key(40,0);
    verify_studio(!stu_typing && demo_equal(stu_name(s,1),"Box A"),"SDL text event and return");
    let cam=stu_pose(s,0);let distance=load64(cam+48);let angle=load64(cam+32);
    demo_send_mouse(0x401,360,240,3);demo_send_mouse(0x400,380,270,0);demo_send_mouse(0x402,390,275,3);
    verify_studio(load64(cam+32)!=angle,"SDL mouse float conversion and orbit");
    let e=stu_event;bytes_fill(e,0,128);bytes_store32(e,0x403);bytes_store32(e+28,demo_float(2));
    bytes_store32(e+36,demo_float(380));bytes_store32(e+40,demo_float(270));stu_native_event(e);
    verify_studio(load64(cam+48)<distance,"SDL wheel conversion");
    demo_send_mouse(0x401,360,240,3);demo_send_mouse(0x400,460,340,0);
    bytes_store32(e,0x20f);stu_native_event(e);
    verify_studio(!stu_drag && !load64(s+56),"focus loss cancels in-progress drag");
    stu_window_close();stu_ui_close();studio_free(s);

    let result=alloc(8);demo_events=1;
    verify_studio(studio_run(result,path)==0 && load64(result),"studio_run receives SDL events and exits");
    s=studio_new();verify_studio(studio_load(s,path) && studio_count(s)==1 && load64(studio_object(s,0))==1,
        "public loop handles queued key events and saves changes");
    hud_release(result,8);studio_free(s);return 1;
}
fn main(argc,argv){
    if argc==2 && demo_equal(load64(argv+8),"--test"){
        demo_test_state();demo_test_files();demo_test_bounds();
        demo_capture();demo_editing();demo_layouts();demo_native();
        let text=alloc(64);let n=label_dec(text,demo_checks,1);
        label_copy_text(text+n," studio checks passed\n",48);syscall(1,1,text,label_len(text),0,0,0);
        hud_release(text,64);return 0;
    }
    if argc==2{return studio_run(0,load64(argv+8));}
    stu_log("Usage: build/studio-test/studio --test | scene.studio");return 2;
}
