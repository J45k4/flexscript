import "../gui.flex";
import "webgpu.flex";
import "shaders-compiled.flex";
// Device: window, closed, dispatch table, scratch, resource list, owned window,
// lazy fullscreen VAO, webgpu context, is_gles flag, msaa_samples, msaa_fbo,
// msaa_color_rb, msaa_depth_rb, msaa_w, msaa_h, msaa_dirty.
// Resource records: next, GL kind (1 program, 2 buffer, 3 VAO, 4 texture,
// 5 framebuffer, 6 renderbuffer), name. All owned objects are released before the context.
fn render_shader_for(d,id) {
    if render_is_webgpu(d) {return render_shader_wgsl(id);}
    if load64(d+64) {return render_shader_gles(id);}
    return render_shader_glsl(id);
}
fn render_attach(window) {
    if render__wgpu_available() {
        let ctx=render__wgpu_call("wgpu_open",window,0,0,0,0,0);
        if ctx {
            let d=gui__zero(alloc(128),128);
            store64(d,window);store64(d+24,alloc(16));store64(d+56,ctx);
            store64(d+72,1);return d;
        }
    }
    return render__attach_gl(window);
}
// Explicit GL users need instancing and native targets even if a WebGPU
// FFI shim is installed. Preserve automatic selection in render_attach.
fn render__attach_gl(window) {
    if !gui_gl_current(window) {return 0;}
    let d=gui__zero(alloc(128),128);
    store64(d,window);store64(d+16,gui__zero(alloc(8192),8192));
    store64(d+24,alloc(16));store64(d+72,1);
    let drv=gui_video_driver();
    if drv && load8(drv)==119 && load8(drv+1)==101 && load8(drv+2)==98 && load8(drv+3)==0 {
        store64(d+64,1);
    }
    return d;
}
fn render_open_msaa(title,width,height,flags,samples) {
    if samples<0 || samples>16 {return gui__fail("Invalid MSAA sample count");}
    if render__wgpu_available() {
        let w=gui_open(title,width,height,flags);if !w {return 0;}
        let ctx=render__wgpu_call("wgpu_open",w,samples,0,0,0,0);
        if !ctx {gui_close(w);return 0;}
        let d=gui__zero(alloc(128),128);
        store64(d,w);store64(d+24,alloc(16));store64(d+56,ctx);
        store64(d+40,1);
        if samples>1 {store64(d+72,samples);}else {store64(d+72,1);}
        return d;
    }
    let w=gui_gl_open(title,width,height,flags,4,5,0);if !w {return 0;}
    let d=render_attach(w);if !d {gui_close(w);return 0;}
    store64(d+40,1);
    if samples>1 && !load64(d+64) {
        store64(d+72,samples);
        render_gl(d,"glEnable",0x809d,0,0,0,0,0);
    }
    return d;
}
fn render_open(title,width,height,flags) {
    return render_open_msaa(title,width,height,flags,4);
}
fn render_open_headless(width,height,samples) {
    if samples<0 || samples>16 {return gui__fail("Invalid MSAA sample count");}
    let w=gui_gl_open_headless(width,height,4,5);if !w {return 0;}
    let d=render_attach(w);if !d {gui_close(w);return 0;}
    store64(d+40,1);
    if samples>1 && !load64(d+64) {
        store64(d+72,samples);
        render_gl(d,"glEnable",0x809d,0,0,0,0,0);
    }
    return d;
}
fn render_live(d) {
    if !d || load64(d+8) {return gui__fail("Renderer is closed");}
    let w=load64(d);if !gui__record(w) {return 0;}
    if load64(d+56) {return 1;}
    if gui__gl_current!=w && !gui_gl_current(w) {return 0;}
    return 1;
}
fn render_window(d) {
    if !render_live(d) {return 0;}
    return load64(d);
}
// Literal-name cache extracted from Setaworld's hot GL dispatch. Keys must be
// immutable strings for the lifetime of the device. Cache misses are bounded.
fn render_gl(d,name,a,b,c,e,f,g) {
    if !render_live(d) || !name || load64(d+56) {return 0;}
    let table=load64(d+16);let slot=((name>>3)^(name>>12))&511;let probes=0;
    while probes<512 {
        let entry=table+slot*16;let key=load64(entry);
        if key==name {return ffi_call(load64(entry+8),a,b,c,e,f,g);}
        if !key {
            let function=gui_gl_cached_proc(load64(d),name);if !function {return 0;}
            store64(entry,name);store64(entry+8,function);return ffi_call(function,a,b,c,e,f,g);
        }
        slot=(slot+1)&511;probes=probes+1;
    }
    return gui__fail("Renderer dispatch cache is full");
}
fn render_track(d,kind,id) {
    if !id {return 0;}
    let r=alloc(24);store64(r,load64(d+32));store64(r+8,kind);store64(r+16,id);store64(d+32,r);return id;
}
fn render_program(d,vertex,fragment) {
    if !render_live(d) {return 0;}
    if load64(d+56) {
        return render_track(d,1,render__wgpu_call("wgpu_program",load64(d+56),vertex,fragment,0,0,0));
    }
    return render_track(d,1,gui_gl_program(load64(d),vertex,fragment));
}
fn render_buffer(d) {
    if !render_live(d) {return 0;}
    if load64(d+56) {
        return render_track(d,2,render__wgpu_call("wgpu_buffer",load64(d+56),0,0,0,0,0));
    }
    let p=load64(d+24);gui__put32(p,0);render_gl(d,"glGenBuffers",1,p,0,0,0,0);
    return render_track(d,2,gui__u32(p));
}
fn render_array(d) {
    if !render_live(d) {return 0;}
    if load64(d+56) {
        return render_track(d,3,render__wgpu_call("wgpu_array",load64(d+56),0,0,0,0,0));
    }
    let p=load64(d+24);gui__put32(p,0);render_gl(d,"glGenVertexArrays",1,p,0,0,0,0);
    return render_track(d,3,gui__u32(p));
}
fn render_delete(d,kind,id) {
    if !id || !render_live(d) {return 0;}
    let r=load64(d+32);let found=0;
    while r {if load64(r+8)==kind && load64(r+16)==id {store64(r+16,0);found=1;}r=load64(r);}
    if !found {return gui__fail("Renderer does not own this resource");}
    if load64(d+56) {
        render__wgpu_call("wgpu_delete",load64(d+56),kind,id,0,0,0);
        return 1;
    }
    let p=load64(d+24);gui__put32(p,id);
    if kind==1 {render_gl(d,"glDeleteProgram",id,0,0,0,0,0);}
    if kind==2 {render_gl(d,"glDeleteBuffers",1,p,0,0,0,0);}
    if kind==3 {render_gl(d,"glDeleteVertexArrays",1,p,0,0,0,0);}
    if kind==4 {render_gl(d,"glDeleteTextures",1,p,0,0,0,0);}
    if kind==5 {render_gl(d,"glDeleteFramebuffers",1,p,0,0,0,0);}
    if kind==6 {render_gl(d,"glDeleteRenderbuffers",1,p,0,0,0,0);}
    return 1;
}
// Retire deleted GL-name records in streaming contexts. Call outside
// render_close, which traverses the list while deleting live names.
fn render_trim(d) {
    if !d || load64(d+8) {return 0;}
    let link=d+32;
    while load64(link) {
        let p=load64(link);
        if load64(p+16) {link=p;}
        else {store64(link,load64(p));syscall(11,p,24,0,0,0,0);}
    }
    return 1;
}
fn render_upload(d,buffer,target,bytes,data,usage) {
    if !buffer || bytes<0 || bytes>134217728 || !render_live(d) {return gui__fail("Invalid renderer upload");}
    if load64(d+56) {
        render__wgpu_call("wgpu_buffer_data",load64(d+56),buffer,target,bytes,data,usage);
        return 1;
    }
    render_gl(d,"glBindBuffer",target,buffer,0,0,0,0);
    render_gl(d,"glBufferData",target,bytes,data,usage,0,0);return 1;
}
// Attribute records: location, components, GL type, normalized, byte offset,
// integer input. Both floating and integer custom shader inputs are supported.
fn render_layout(d,vao,buffer,stride,attributes,count) {
    if !vao || !buffer || stride<1 || stride>4096 || count<1 || count>16 || !attributes || !render_live(d) {return gui__fail("Invalid renderer vertex layout");}
    let i=0;while i<count {
        let a=attributes+i*48;let type=load64(a+16);let bytes=0;
        if type==0x1406 || type==0x1404 || type==0x1405 {bytes=4;}
        if type==0x1402 || type==0x1403 {bytes=2;}
        if type==0x1400 || type==0x1401 {bytes=1;}
        if load64(a)<0 || load64(a)>15 || load64(a+8)<1 || load64(a+8)>4 || !bytes || load64(a+32)<0 || load64(a+32)+load64(a+8)*bytes>stride || (load64(a+40) && type==0x1406) {return gui__fail("Invalid renderer vertex attribute");}
        let j=0;while j<i {if load64(attributes+j*48)==load64(a) {return gui__fail("Duplicate renderer vertex attribute");}j=j+1;}i=i+1;
    }
    if load64(d+56) {
        return render__wgpu_call("wgpu_layout",load64(d+56),vao,buffer,stride,attributes,count)!=0;
    }
    render_gl(d,"glBindVertexArray",vao,0,0,0,0,0);render_gl(d,"glBindBuffer",0x8892,buffer,0,0,0,0);
    i=0;while i<count {
        let a=attributes+i*48;render_gl(d,"glEnableVertexAttribArray",load64(a),0,0,0,0,0);
        if load64(a+40) {render_gl(d,"glVertexAttribIPointer",load64(a),load64(a+8),load64(a+16),stride,load64(a+32),0);}
        else {render_gl(d,"glVertexAttribPointer",load64(a),load64(a+8),load64(a+16),load64(a+24),stride,load64(a+32));}i=i+1;
    }return 1;
}
fn render_draw(d,vao,mode,first,count) {
    if !vao || first<0 || count<0 || !render_live(d) {return gui__fail("Invalid renderer draw");}
    if load64(d+56) {
        return render__wgpu_call("wgpu_draw",load64(d+56),vao,mode,first,count,0)!=0;
    }
    render_gl(d,"glBindVertexArray",vao,0,0,0,0,0);render_gl(d,"glDrawArrays",mode,first,count,0,0,0);return 1;
}
fn render_close(d) {
    if !d || load64(d+8) {return 1;}
    // An externally closed context already released its GL objects. Never use
    // cached entry points against a later window generation.
    if render_live(d) {
        let r=load64(d+32);while r {if load64(r+16) {render_delete(d,load64(r+8),load64(r+16));}r=load64(r);}
        if load64(d+56) {render__wgpu_call("wgpu_close",load64(d+56),0,0,0,0,0);store64(d+56,0);}
        if load64(d+40) {gui_close(load64(d));}
    }
    let r=load64(d+32);while r {let next=load64(r);syscall(11,r,24,0,0,0,0);r=next;}
    if load64(d+16) {syscall(11,load64(d+16),8192,0,0,0,0);}
    syscall(11,load64(d+24),16,0,0,0,0);
    store64(d+8,1);store64(d+32,0);return 1;
}
