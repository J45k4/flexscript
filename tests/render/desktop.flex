import "../../lib/platform/desktop.flex";

// Exercise all native policies without opening a display or loading a driver.
fn desktop_profiles() {
    let linux=PLATFORM_LINUX;let win=PLATFORM_WINDOWS;let mac=PLATFORM_MACOS;
    check_engine(h_equal(platform_vulkan_loader(linux),"libvulkan.so.1") &&
                 h_equal(platform_vulkan_loader(win),"vulkan-1.dll") && !platform_vulkan_loader(mac),
                 "Vulkan loader is independent of window and raster selection");
    check_engine(platform_hsa(linux) && !platform_hsa(win) && !platform_hsa(mac) &&
                 h_equal(platform_webgpu_loader(linux),"libwebgpu.so") &&
                 !platform_webgpu_loader(win) && !platform_webgpu_loader(mac),"native compute adapters");
    check_engine(platform_window_driver(linux,0)==PLATFORM_WINDOW_SDL &&
                 platform_window_driver(linux,1)==PLATFORM_WINDOW_WAYLAND &&
                 platform_gl_driver(linux,0)==PLATFORM_GL_SDL && platform_gl_driver(linux,1)==PLATFORM_GL_EGL,
                 "Linux offers opt-in native Wayland and offscreen EGL");
    check_engine(h_equal(platform_egl_loader(linux),"libEGL.so.1") && h_equal(platform_gl_loader(linux),"libGL.so.1") &&
                 platform_font_driver(linux)==PLATFORM_FONT_FONTCONFIG &&
                 h_equal(platform_fontconfig_loader(linux),"libfontconfig.so.1"),"Linux GL and font loaders");
    check_engine(platform_window_driver(win,0)==PLATFORM_WINDOW_WIN32 && !platform_window_driver(win,1) &&
                 platform_gl_driver(win,0)==PLATFORM_GL_WGL && platform_gl_driver(win,1)==PLATFORM_GL_WGL &&
                 !platform_egl_loader(win) && !platform_gl_loader(win),"Win32 uses SDL and hidden WGL offscreen");
    check_engine(h_equal(platform_sdl_loader(win),"SDL2.dll") && h_equal(platform_sdl_ttf_loader(win),"SDL2_ttf.dll") &&
                 platform_font_driver(win)==PLATFORM_FONT_GDI,"Windows SDL and GDI font selection");
    check_engine(h_equal(platform_sdl_loader(linux),"libSDL2-2.0.so.0") &&
                 h_equal(platform_sdl_ttf_loader(linux),"libSDL2_ttf-2.0.so.0") &&
                 h_equal(platform_sdl_loader(mac),platform_sdl_loader(linux)) &&
                 h_equal(platform_sdl_ttf_loader(mac),platform_sdl_ttf_loader(linux)),"macOS SDL framework aliases");
    check_engine(platform_window_driver(mac,0)==PLATFORM_WINDOW_SDL && !platform_window_driver(mac,1) &&
                 platform_font_driver(mac)==PLATFORM_FONT_SYSTEM_FILES && !platform_fontconfig_loader(mac) &&
                 !platform_gl_driver(mac,0) && !platform_gl_driver(mac,1),"macOS SDL canvas without native GL 4.5");
    check_engine(!platform_window_driver(99,0) && !platform_window_driver(99,1) &&
                 !platform_sdl_loader(99) && !platform_gl_driver(99,1) &&
                 !platform_vulkan_loader(99) && !platform_hsa(99) && !platform_webgpu_loader(99),
                 "unknown hosts leave offscreen software available");
    return 1;
}

// Laituri 09 composites an offscreen scene and a HUD in a separate canvas.
// Both drivers may cache a current GL context. Test the pixels on each side
// of the handoff, including a second frame and a surviving window.
fn desktop_canvas(canvas_first) {
    let e=0;
    if !canvas_first {e=fixture(96,80,4,ENGINE_GL);}
    let w=gui_open("Engine canvas",96,80,GUI_HIDDEN);
    check_engine(w && gui_canvas_open(w,0),"open a canvas alongside the renderer");
    let width=gui_pixel_width(w);let height=gui_pixel_height(w);
    let size=width*height*4;let pixels=engine_buffer(size);
    check_engine(pixels && width>0 && height>0 && gui_clear(w,0x05101b) && gui_present(w),"prime the canvas");
    if canvas_first {e=fixture(96,80,4,ENGINE_GL);}
    let id=engine_add(e,0,engine_box(e,900,900,900),engine_material(e,0xf5c03a));
    let i=0;
    while i<2 {
        let red=37+i*134;
        engine_background(e,(red<<16)|0x2244);
        check_engine(id && engine_position(e,id,i*110,0,0) && engine_render(e),"render after a canvas operation");
        let source=engine_rgba(e);
        check_engine(source && load8(source)==red && load8(source+4*(40*96+48))!=red,
                     "offscreen renderer updates the scene in its own context");
        check_engine(gui_clear(w,0x05101b) && gui_pixels(w,source,96,80,384,96*80*4) &&
                     gui_read_pixels(w,pixels,width*4,size),"read back the composed frame");
        let center=pixels+4*((height/2)*width+width/2);
        check_engine(load8(pixels)==red && load8(center)!=red &&
                     (width!=96 || height!=80 || bytes_common_prefix(center,source+4*(40*96+48),3)==3) &&
                     gui_present(w),"canvas shows the current background and box");
        i=i+1;
    }
    if canvas_first {
        engine_close(e);
        check_engine(gui_clear(w,0x581155) && gui_read_pixels(w,pixels,width*4,size) &&
                     load8(pixels)==88,"canvas survives renderer shutdown");
        gui_close(w);
    }else {
        gui_close(w);
        engine_background(e,0x581155);frame(e);
        check_engine(load8(pixel(e,0,0))==88,"renderer survives canvas shutdown");
        engine_close(e);
    }
    engine_buffer_free(pixels,size);return 1;
}
