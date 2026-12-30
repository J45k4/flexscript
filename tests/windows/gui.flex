import "gui";
import "gui/draw.flex";
import "../../scripts/lib/host.flex";

fn check_gui(ok,why) {
    if !ok && gui_error {h_print(2,gui_error);h_print(2,"\n");}
    h_assert(ok,why);return 1;
}
fn check_input(w) {
    let event=gui_event();while gui_poll(event) {}
    // Send a real SDL_KEYDOWN through the queue without injecting desktop input.
    let key=gui__zero(alloc(64),64);
    gui__put32(key,768);gui__put32(key+8,load64(gui__record(w)+32));
    store8(key+12,1);gui__put32(key+16,26);gui__put32(key+20,119);
    check_gui(gui__int("SDL_PushEvent",key,0,0,0,0,0)==1 && gui_wait(200),"SDL event wait");
    let found=0;
    while gui_poll(event) {
        if gui_event_kind(event)==GUI_KEY_DOWN && gui_event_window(event)==w &&
           gui_event_code(event)==26 {found=1;}
    }
    check_gui(found && gui_key(w,26),"SDL keyboard event decoding");
    syscall(11,key,64,0,0,0,0);syscall(11,event,128,0,0,0,0);return 1;
}
fn check_wait_sources() {
    // A bound loopback socket is writable without sending any traffic.
    let fd=syscall(41,2,2,0,0,0,0);
    let addr=alloc(16);store64(addr,0x0100007f00000002);store64(addr+8,0);
    check_gui(fd>=0 && syscall(49,fd,addr,16,0,0,0)==0,"loopback datagram bind");
    let source=alloc(24);store64(source,fd);store64(source+8,GUI_WAIT_WRITE);
    check_gui(gui_wait_sources(50,source,1) && (load64(source+16)&GUI_WAIT_WRITE),"Winsock wait through SDL");
    syscall(3,fd,0,0,0,0,0);syscall(11,addr,16,0,0,0,0);syscall(11,source,24,0,0,0,0);
    return 1;
}
fn check_fonts(w,image) {
    let f=gui_font_open("sans-serif",14,0);
    check_gui(f && gui_font_has(f,228) && gui_font_height(f)>0 && gui_text_width(f,"ä")>0,"font metrics");
    check_gui(gui_clear(w,0) && gui_text_draw(w,f,"Ää",0xffffff,1,1),"UTF-8 text");
    check_gui(gui_read_pixels(w,image,256,64*48*4),"text readback");
    let i=0;while i<64*48 && !load8(image+i*4) {i=i+1;}
    check_gui(i<64*48,"glyph pixels");gui_font_close(f);
    f=gui_font_fallback("monospace",16,1,65);
    check_gui(f && gui_font_has(f,65),"monospace fallback");gui_font_close(f);
    return 1;
}
fn check_gl() {
    let gl=gui_gl_open_headless(64,48,3,3);check_gui(gl,"hidden OpenGL 3.3 context");
    check_gui(gui_gl_call(gl,"glGetString",0x1f02,0,0,0,0,0),"OpenGL dispatch");
    let vs="#version 330 core\nvoid main(){gl_Position=vec4(0,0,0,1);}";
    let fs="#version 330 core\nout vec4 color;void main(){color=vec4(1);}";
    let program=gui_gl_program(gl,vs,fs);
    check_gui(program && gui_gl_call(gl,"glIsProgram",program,0,0,0,0,0),"GLSL link");
    let probe=gui_gl_open_headless(8,8,9,9);
    if probe {gui_close(probe);}
    check_gui(gui_gl_call(gl,"glIsProgram",program,0,0,0,0,0),"WGL context after failed probe");
    gui_gl_call(gl,"glDeleteProgram",program,0,0,0,0,0);gui_close(gl);return 1;
}
fn main(argc,argv) {
    let w=gui_open("Windows GUI test",64,48,GUI_HIDDEN|GUI_RESIZABLE);
    check_gui(w && gui_width(w)==64 && gui_height(w)==48,"hidden window");
    check_gui(gui_title(w,"Ikkuna ä") && gui_canvas_open(w,1),"software canvas");
    check_gui(gui_clear(w,0x123456) && gui_fill(w,8,6,20,12,0xdac08e),"canvas draw");
    let image=alloc(64*48*4);
    check_gui(gui_read_pixels(w,image,256,64*48*4),"canvas readback");
    check_gui(gui__u32(image)==0xff563412 && gui__u32(image+4*(8+6*64))==0xff8ec0da,"RGBA order");
    let pixels=alloc(24);
    store64(pixels,0xffaa5a1effaa5a1e);store64(pixels+12,0xffaa5a1effaa5a1e);
    check_gui(gui_pixels(w,pixels,2,2,12,20) && gui_read_pixels(w,image,256,64*48*4) &&
              gui__u32(image)==0xffaa5a1e && gui_present(w),"strided texture upload");
    let i=1;let gl=0;
    while i<argc {
        let arg=load64(argv+i*8);
        if h_equal(arg,"--fonts") {check_fonts(w,image);}
        else if h_equal(arg,"--gl") {gl=1;}
        else {h_die("usage: gui [--fonts] [--gl]");}
        i=i+1;
    }
    check_gui(gui_resize(w,80,60) && gui_width(w)==80 && gui_height(w)==60,"resize");
    check_input(w);check_wait_sources();
    check_gui(gui_close(w) && !gui_close(w),"invalidate closed handle");
    if gl {check_gl();}
    gui_quit();syscall(11,pixels,24,0,0,0,0);syscall(11,image,64*48*4,0,0,0,0);
    h_print(1,"Windows GUI passed\n");return 0;
}
