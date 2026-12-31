import "window.flex";
// Desktop core profile or OpenGL ES. Request the version the renderer needs.
fn gui__gl_try_open(title,width,height,flags,major,minor,es,samples) {
    // WGL can unbind the previous context even when a version probe fails.
    // Force the next dispatch to rebind the owning window on that path too.
    if gui__gl_current && platform_windows() {
        if gui__int("SDL_GL_MakeCurrent",0,0,0,0,0,0)<0 {return gui__sdl_error();}
        gui__gl_current=0;
    }
    gui__call("SDL_GL_ResetAttributes",0,0,0,0,0,0);
    let profile=1;if es {profile=4;}
    if gui__int("SDL_GL_SetAttribute",17,major,0,0,0,0)<0 || gui__int("SDL_GL_SetAttribute",18,minor,0,0,0,0)<0 || gui__int("SDL_GL_SetAttribute",21,profile,0,0,0,0)<0 || gui__int("SDL_GL_SetAttribute",5,1,0,0,0,0)<0 || gui__int("SDL_GL_SetAttribute",6,24,0,0,0,0)<0 || gui__int("SDL_GL_SetAttribute",7,8,0,0,0,0)<0 {return gui__sdl_error();}
    if samples>1 {
        if gui__int("SDL_GL_SetAttribute",13,1,0,0,0,0)<0 || gui__int("SDL_GL_SetAttribute",14,samples,0,0,0,0)<0 {return gui__sdl_error();}
    }
    let window=gui__create(title,width,height,flags,1);if !window {return 0;}
    let p=gui__record(window);let context=gui__call("SDL_GL_CreateContext",load64(p),0,0,0,0,0);
    if !context {gui__sdl_error();gui_close(window);return 0;}
    store64(p+24,context);gui__gl_current=0;
    if !gui_gl_current(window) {gui_close(window);return 0;}
    gui__dimensions(p);return window;
}
fn gui_gl_open_msaa(title,width,height,flags,major,minor,es,samples) {
    if major<1 || major>9 || minor<0 || minor>9 {return gui__fail("Invalid OpenGL version");}
    if samples<0 || samples>16 {return gui__fail("Invalid MSAA sample count");}
    if !gui_init() {return 0;}
    let window=gui__gl_try_open(title,width,height,flags,major,minor,es,samples);
    if !window && samples>1 {
        gui_error=0;
        window=gui__gl_try_open(title,width,height,flags,major,minor,es,0);
    }
    return window;
}
fn gui_gl_open(title,width,height,flags,major,minor,es) {
    return gui_gl_open_msaa(title,width,height,flags,major,minor,es,0);
}
fn gui__egl_fail_cleanup(egl_lib,gl_lib,dpy,surf,ctx,st,msg) {
    if dpy {
        // No successful makeCurrent precedes a failure here. Preserve the
        // caller's current context, including a previous headless engine.
        if surf {ffi_call(ffi_symbol(egl_lib,"eglDestroySurface"),dpy,surf,0,0,0,0);}
        if ctx {ffi_call(ffi_symbol(egl_lib,"eglDestroyContext"),dpy,ctx,0,0,0,0);}
        gui__egl_release_display(egl_lib,dpy,0);
    }
    if gl_lib {ffi_close(gl_lib);}
    if egl_lib {ffi_close(egl_lib);}
    if st {syscall(11,st,64,0,0,0,0);}
    return gui__fail(msg);
}
fn gui_gl_open_headless(width,height,major,minor) {
    if width<1 || height<1 || width>16384 || height>16384 {return gui__fail("Invalid headless dimensions");}
    if major<1 || major>9 || minor<0 || minor>9 {return gui__fail("Invalid OpenGL version");}
    // On Windows let SDL own the hidden HWND, device context and WGL context.
    // The regular SDL record then handles current-context changes and cleanup.
    if platform_windows() {return gui_gl_open("Flexscript offscreen",width,height,GUI_HIDDEN,major,minor,0);}
    if !gui__records {
        gui__records=gui__zero(alloc(32*704),32*704);
        gui__raw=alloc(64);gui__scratch=alloc(1088);
    }
    let i=0;while i<32 && load64(gui__records+i*704) {i=i+1;}
    if i==32 {return gui__fail("GUI window limit (32) reached");}
    let egl_lib=ffi_open("libEGL.so.1");
    if !egl_lib {return gui__fail("EGL runtime is required (libEGL.so.1)");}
    let gl_lib=ffi_open("libGL.so.1");
    if !gl_lib {ffi_close(egl_lib);return gui__fail("OpenGL runtime is required (libGL.so.1)");}
    let fn_plat=ffi_symbol(egl_lib,"eglGetPlatformDisplay");
    let fn_dpy=ffi_symbol(egl_lib,"eglGetDisplay");
    let fn_init=ffi_symbol(egl_lib,"eglInitialize");
    let fn_bind=ffi_symbol(egl_lib,"eglBindAPI");
    let fn_cfg=ffi_symbol(egl_lib,"eglChooseConfig");
    let fn_pb=ffi_symbol(egl_lib,"eglCreatePbufferSurface");
    let fn_ctx=ffi_symbol(egl_lib,"eglCreateContext");
    let fn_mc=ffi_symbol(egl_lib,"eglMakeCurrent");
    let fn_proc=ffi_symbol(egl_lib,"eglGetProcAddress");
    if !fn_init || !fn_bind || !fn_cfg || !fn_pb || !fn_ctx || !fn_mc || !fn_proc {
        return gui__egl_fail_cleanup(egl_lib,gl_lib,0,0,0,0,"Incomplete EGL runtime");
    }
    let dpy=0;
    if fn_plat {dpy=ffi_call(fn_plat,0x31dd,0,0,0,0,0);}
    if !dpy && fn_dpy {dpy=ffi_call(fn_dpy,0,0,0,0,0,0);}
    if !dpy || ffi_call_i32(fn_init,dpy,0,0,0,0,0)!=1 {
        return gui__egl_fail_cleanup(egl_lib,gl_lib,0,0,0,0,"Cannot initialize headless EGL display");
    }
    if ffi_call_i32(fn_bind,0x30a2,0,0,0,0,0)!=1 {
        return gui__egl_fail_cleanup(egl_lib,gl_lib,dpy,0,0,0,"Cannot bind OpenGL API in headless EGL");
    }
    let attrs=gui__scratch;
    gui__put32(attrs,0x3033);gui__put32(attrs+4,1);
    gui__put32(attrs+8,0x3040);gui__put32(attrs+12,8);
    gui__put32(attrs+16,0x3024);gui__put32(attrs+20,8);
    gui__put32(attrs+24,0x3023);gui__put32(attrs+28,8);
    gui__put32(attrs+32,0x3022);gui__put32(attrs+36,8);
    gui__put32(attrs+40,0x3021);gui__put32(attrs+44,8);
    gui__put32(attrs+48,0x3025);gui__put32(attrs+52,24);
    gui__put32(attrs+56,0x3026);gui__put32(attrs+60,8);
    gui__put32(attrs+64,0x3038);
    let cfg_out=attrs+128;let num_out=attrs+136;
    store64(cfg_out,0);gui__put32(num_out,0);
    if ffi_call_i32(fn_cfg,dpy,attrs,cfg_out,1,num_out,0)!=1 || !gui__u32(num_out) {
        gui__put32(attrs+56,0x3038);
        if ffi_call_i32(fn_cfg,dpy,attrs,cfg_out,1,num_out,0)!=1 || !gui__u32(num_out) {
            return gui__egl_fail_cleanup(egl_lib,gl_lib,dpy,0,0,0,"No headless EGL pbuffer config for OpenGL");
        }
    }
    let cfg=load64(cfg_out);
    gui__put32(attrs,0x3057);gui__put32(attrs+4,width);
    gui__put32(attrs+8,0x3056);gui__put32(attrs+12,height);
    gui__put32(attrs+16,0x3038);
    let surf=ffi_call(fn_pb,dpy,cfg,attrs,0,0,0);
    if !surf {
        return gui__egl_fail_cleanup(egl_lib,gl_lib,dpy,0,0,0,"Cannot create headless EGL pbuffer surface");
    }
    gui__put32(attrs,0x3098);gui__put32(attrs+4,major);
    gui__put32(attrs+8,0x30fb);gui__put32(attrs+12,minor);
    gui__put32(attrs+16,0x30fd);gui__put32(attrs+20,1);
    gui__put32(attrs+24,0x3038);
    let ctx=ffi_call(fn_ctx,dpy,cfg,0,attrs,0,0);
    if !ctx {
        return gui__egl_fail_cleanup(egl_lib,gl_lib,dpy,surf,0,0,"Cannot create headless OpenGL context");
    }
    if ffi_call_i32(fn_mc,dpy,surf,surf,ctx,0,0)!=1 {
        return gui__egl_fail_cleanup(egl_lib,gl_lib,dpy,surf,ctx,0,"Cannot make headless EGL context current");
    }
    let st=gui__zero(alloc(64),64);
    store64(st,egl_lib);store64(st+8,gl_lib);store64(st+16,dpy);
    store64(st+24,surf);store64(st+32,ctx);store64(st+40,fn_proc);store64(st+48,fn_mc);
    let p=gui__records+i*704;let generation=load64(p+48)+1;
    let dispatch=load64(p+656);let shader_scratch=load64(p+672);
    gui__zero(p,704);store64(p+656,dispatch);store64(p+672,shader_scratch);
    store64(p,st);store64(p+24,ctx);store64(p+48,generation);
    store64(p+56,width);store64(p+64,height);store64(p+72,width);store64(p+80,height);
    store64(p+648,2);store64(p+664,0);
    let handle=gui__handle(p);gui__gl_current=handle;gui_error=0;
    return handle;
}
fn gui_gl_current(window) {
    let p=gui__record(window);if !p {return 0;}
    if !load64(p+24) {return gui__fail("Window has no OpenGL context");}
    if load64(p+648)==2 {
        let st=load64(p);
        if ffi_call_i32(load64(st+48),load64(st+16),load64(st+24),load64(st+24),load64(st+32),0,0)!=1 {
            return gui__fail("Headless EGL makeCurrent failed");
        }
        gui__gl_current=window;return 1;
    }
    if gui__int("SDL_GL_MakeCurrent",load64(p),load64(p+24),0,0,0,0)<0 {return gui__sdl_error();}gui__gl_current=window;return 1;
}
// External device discovery can temporarily bind its own context on this
// thread. Detach first so SDL and the driver agree on the next makeCurrent.
fn gui_gl_release_current() {
    if !gui__gl_current {return 1;}
    let p=gui__record(gui__gl_current);if !p {return 0;}
    if load64(p+648)==2 {
        let st=load64(p);
        if ffi_call_i32(load64(st+48),load64(st+16),0,0,0,0,0)!=1 {
            return gui__fail("Headless EGL release failed");
        }
    }else if gui__int("SDL_GL_MakeCurrent",0,0,0,0,0,0)<0 {return gui__sdl_error();}
    gui__gl_current=0;return 1;
}
fn gui_gl_proc(window,name) {
    if !name {return gui__fail("OpenGL symbol name is null");}if !gui_gl_current(window) {return 0;}
    let p=gui__record(window);
    if p && load64(p+648)==2 {
        let st=load64(p);
        let sym=ffi_symbol(load64(st+8),name);
        if !sym {sym=ffi_call(load64(st+40),name,0,0,0,0,0);}
        if !sym {return gui__fail(name);}
        return sym;
    }
    let fn_ptr=gui__call("SDL_GL_GetProcAddress",name,0,0,0,0,0);
    if !fn_ptr {gui__sdl_error();}return fn_ptr;
}
fn gui_gl_swap_interval(window,interval) {
    if interval< -1 || interval>1 {return gui__fail("Invalid OpenGL swap interval");}if !gui_gl_current(window) {return 0;}
    let p=gui__record(window);if p && load64(p+648)==2 {return 1;}
    if gui__int("SDL_GL_SetSwapInterval",interval,0,0,0,0,0)<0 {return gui__sdl_error();}return 1;
}
fn gui_gl_swap(window) {
    if !gui_gl_current(window) {return 0;}let p=gui__record(window);
    if load64(p+648)==2 {gui_gl_call(window,"glFinish",0,0,0,0,0,0);return 1;}
    gui__call("SDL_GL_SwapWindow",load64(p),0,0,0,0,0);return 1;
}
// Cache belongs to the live window generation. Names are copied, so callers may
// reuse their string buffers. Storage is bounded and reused when a slot reopens.
fn gui_gl_cached_proc(window,name) {
    if !name {return gui__fail("OpenGL symbol name is null");}
    let p=gui__record(window);if !p {return 0;}
    if !load64(p+24) {return gui__fail("Window has no OpenGL context");}
    if gui__gl_current!=window && !gui_gl_current(window) {return 0;}
    let cache=load64(p+656);let count=load64(p+664);
    let length=0;while length<64 && load8(name+length) {length=length+1;}
    if !length || length==64 {return gui__fail("OpenGL symbol name must contain 1 to 63 bytes");}
    let i=0;while i<count {
        let entry=cache+i*72;let j=0;
        while j<length && load8(entry+j)==load8(name+j) {j=j+1;}
        if j==length && !load8(entry+j) {return load64(entry+64);}
        i=i+1;
    }
    if count==128 {return gui__fail("OpenGL dispatch limit (128) reached");}
    let function=gui_gl_proc(window,name);if !function {return 0;}
    if !cache {cache=alloc(128*72);store64(p+656,cache);}
    let entry=cache+count*72;i=0;
    while i<=length {store8(entry+i,load8(name+i));i=i+1;}
    store64(entry+64,function);store64(p+664,count+1);return function;
}
// Returns the raw integer/pointer result. Zero can be a successful GL result;
// callers that need to distinguish lookup failure can resolve the pointer first.
fn gui_gl_call(window,name,a,b,c,d,e,f) {
    let function=gui_gl_cached_proc(window,name);if !function {return 0;}
    return ffi_call(function,a,b,c,d,e,f);
}
fn gui__gl_scratch(window) {
    let p=gui__record(window);if !p {return 0;}
    let scratch=load64(p+672);if !scratch {scratch=alloc(8208);store64(p+672,scratch);}
    return scratch;
}
// Compile a NUL-terminated GLSL stage. Failed objects are deleted and the
// driver's diagnostic is exposed through gui_error, without terminating apps.
fn gui_gl_shader(window,kind,source) {
    if !source {return gui__fail("OpenGL shader source is null");}
    if !gui_gl_cached_proc(window,"glCreateShader") || !gui_gl_cached_proc(window,"glShaderSource") || !gui_gl_cached_proc(window,"glCompileShader") || !gui_gl_cached_proc(window,"glGetShaderiv") || !gui_gl_cached_proc(window,"glGetShaderInfoLog") || !gui_gl_cached_proc(window,"glDeleteShader") {return 0;}
    let scratch=gui__gl_scratch(window);
    let shader=gui_gl_call(window,"glCreateShader",kind,0,0,0,0,0);
    if !shader {return gui__fail("OpenGL could not create shader");}
    store64(scratch,source);
    gui_gl_call(window,"glShaderSource",shader,1,scratch,0,0,0);
    gui_gl_call(window,"glCompileShader",shader,0,0,0,0,0);
    gui_gl_call(window,"glGetShaderiv",shader,0x8b81,scratch,0,0,0);
    if !gui__u32(scratch) {
        store8(scratch+16,0);
        gui_gl_call(window,"glGetShaderInfoLog",shader,8192,0,scratch+16,0,0);
        gui_gl_call(window,"glDeleteShader",shader,0,0,0,0,0);
        return gui__fail(scratch+16);
    }
    return shader;
}
// Link vertex/fragment source, releasing temporary stages on every path.
// Programs returned successfully remain owned by the caller/context.
fn gui_gl_program(window,vertex,fragment) {
    if !gui_gl_cached_proc(window,"glCreateProgram") || !gui_gl_cached_proc(window,"glAttachShader") || !gui_gl_cached_proc(window,"glLinkProgram") || !gui_gl_cached_proc(window,"glGetProgramiv") || !gui_gl_cached_proc(window,"glGetProgramInfoLog") || !gui_gl_cached_proc(window,"glDeleteProgram") {return 0;}
    let v=gui_gl_shader(window,0x8b31,vertex);if !v {return 0;}
    let f=gui_gl_shader(window,0x8b30,fragment);
    if !f {gui_gl_call(window,"glDeleteShader",v,0,0,0,0,0);return 0;}
    let program=gui_gl_call(window,"glCreateProgram",0,0,0,0,0,0);
    if program {
        gui_gl_call(window,"glAttachShader",program,v,0,0,0,0);
        gui_gl_call(window,"glAttachShader",program,f,0,0,0,0);
        gui_gl_call(window,"glLinkProgram",program,0,0,0,0,0);
    }
    gui_gl_call(window,"glDeleteShader",v,0,0,0,0,0);
    gui_gl_call(window,"glDeleteShader",f,0,0,0,0,0);
    if !program {return gui__fail("OpenGL could not create program");}
    let scratch=gui__gl_scratch(window);
    gui_gl_call(window,"glGetProgramiv",program,0x8b82,scratch,0,0,0);
    if !gui__u32(scratch) {
        store8(scratch+16,0);
        gui_gl_call(window,"glGetProgramInfoLog",program,8192,0,scratch+16,0,0);
        gui_gl_call(window,"glDeleteProgram",program,0,0,0,0,0);
        return gui__fail(scratch+16);
    }
    return program;
}
