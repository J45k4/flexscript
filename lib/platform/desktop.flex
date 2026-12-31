import "host.flex";
import "../ffi.flex";

global PLATFORM_GL_SDL=1;
global PLATFORM_GL_EGL=2;
global PLATFORM_GL_WGL=3;

global PLATFORM_WINDOW_SDL=1;
global PLATFORM_WINDOW_WIN32=2;
global PLATFORM_WINDOW_WAYLAND=3;

global PLATFORM_FONT_FONTCONFIG=1;
global PLATFORM_FONT_GDI=2;
global PLATFORM_FONT_SYSTEM_FILES=3;

// These choices describe adapters the SDK can try. The adapter still has to
// find a runtime and a suitable device. Zero means no adapter for this host.
fn platform_vulkan_loader(os) {
    if os==PLATFORM_WINDOWS {return "vulkan-1.dll";}
    if os==PLATFORM_LINUX {return "libvulkan.so.1";}
    return 0;
}
fn platform_hsa(os) {return os==PLATFORM_LINUX;}
// The optional native shim is independent of the browser's WebGPU adapter.
fn platform_webgpu_loader(os) {
    if os==PLATFORM_LINUX {return "libwebgpu.so";}
    return 0;
}

// The native renderer needs GL 4.5. Linux uses SDL for windows and EGL
// offscreen. WGL uses SDL for both, with a hidden window offscreen.
fn platform_gl_driver(os,offscreen) {
    if os==PLATFORM_WINDOWS {return PLATFORM_GL_WGL;}
    if os==PLATFORM_LINUX {
        if offscreen {return PLATFORM_GL_EGL;}
        return PLATFORM_GL_SDL;
    }
    return 0;
}
fn platform_egl_loader(os) {
    if os==PLATFORM_LINUX {return "libEGL.so.1";}
    return 0;
}
fn platform_gl_loader(os) {
    if os==PLATFORM_LINUX {return "libGL.so.1";}
    return 0;
}

// SDL is the default. Native Wayland is an explicit choice and does not
// require SDL. The Win32 SDL adapter also owns the move/resize event pump.
fn platform_window_driver(os,wayland) {
    if wayland {
        if os==PLATFORM_LINUX {return PLATFORM_WINDOW_WAYLAND;}
        return 0;
    }
    if os==PLATFORM_WINDOWS {return PLATFORM_WINDOW_WIN32;}
    if os==PLATFORM_LINUX || os==PLATFORM_MACOS {return PLATFORM_WINDOW_SDL;}
    return 0;
}
// The macOS runtime resolves these SDL names to frameworks or dylibs.
fn platform_sdl_loader(os) {
    if os==PLATFORM_WINDOWS {return "SDL2.dll";}
    if os==PLATFORM_LINUX || os==PLATFORM_MACOS {return "libSDL2-2.0.so.0";}
    return 0;
}
fn platform_sdl_ttf_loader(os) {
    if os==PLATFORM_WINDOWS {return "SDL2_ttf.dll";}
    if os==PLATFORM_LINUX || os==PLATFORM_MACOS {return "libSDL2_ttf-2.0.so.0";}
    return 0;
}
fn platform_font_driver(os) {
    if os==PLATFORM_LINUX {return PLATFORM_FONT_FONTCONFIG;}
    if os==PLATFORM_WINDOWS {return PLATFORM_FONT_GDI;}
    if os==PLATFORM_MACOS {return PLATFORM_FONT_SYSTEM_FILES;}
    return 0;
}
fn platform_fontconfig_loader(os) {
    if platform_font_driver(os)==PLATFORM_FONT_FONTCONFIG {return "libfontconfig.so.1";}
    return 0;
}

// Borrow a process environment value before opening a display. The macOS
// runtime maps libc to libSystem. On Windows the GUI uses SDL_getenv.
fn platform_desktop_getenv(os,key) {
    if !key || (os!=PLATFORM_LINUX && os!=PLATFORM_MACOS) {return 0;}
    let lib=ffi_open("libc.so.6");if !lib {return 0;}
    let get=ffi_symbol(lib,"getenv");let value=0;
    if get {value=ffi_call(get,key,0,0,0,0,0);}
    ffi_close(lib);return value;
}
