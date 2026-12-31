// Retained 3D pass for an application with its own render device, input
// loop and overlays. Import only the scheduler and the device adapter.
import "gl.flex";

// Draw between render_begin and the application's first overlay. The
// caller keeps the window and decides when to capture or swap it. Browser
// hosts supply the synchronous adapter from engine/web.js through FFI.
fn engine_viewport_open(d,w,h,capacity) {
    if !render_live(d) {return 0;}
    let e=en_create(w,h,capacity,ENGINE_AUTO);if !e {return 0;}
    store64(e+7544,d);
    if render_is_webgpu(d) || load64(d+64) {
        let host=ffi_open("libflexscript-viewport.so");
        if !host {return en_destroy(e);}
        let submit=ffi_symbol(host,"engine_viewport");
        let caps=0;
        if submit {caps=ffi_call(submit,0,engine_packet(e),capacity,0,0,0);}
        if !caps {ffi_close(host);return en_destroy(e);}
        store64(e+7552,submit);store64(e+7560,host);
        store64(e+24,caps&255);store64(engine_packet(e)+184,(caps&256)!=0);
    }else {
        let sub=render__attach_gl(render_window(d));
        if !sub || !en_gl_init(e,sub) {return en_destroy(e);}
        if load64(d+120) {store64(sub+72,load64(d+72));}
    }
    return e;
}

fn engine_viewport_close(e) {
    if !e || !load64(e+7544) {return 0;}
    if load64(e+7552) {
        ffi_call(load64(e+7552),2,engine_packet(e),0,0,0,0);
        ffi_close(load64(e+7560));
    }else {en_gl_close(e);}
    en_release(load64(e+7104),load64(e)*96);
    return en_destroy(e);
}

// Keep points with dot(normal, world) <= distance, in the same units as
// render_studio_set_clip_slot. A section plane also cuts the shadow casters.
fn engine_viewport_clip(e,slot,enabled,nx,ny,nz,dist_nm) {
    if !e || !load64(e+7544) || slot<0 || slot>3 {return 0;}
    let plane=e+5376+slot*16;let tmp=e+7168;
    if enabled {
        if !nx && !ny && !nz {return 0;}
        render_float(tmp,nx,1000000);render_float(tmp+4,ny,1000000);
        render_float(tmp+8,nz,1000000);render_float(tmp+12,dist_nm,1000000000);
    }else {render__view_zero(tmp,16);}
    if en_equal(plane,tmp,16) {return 1;}
    en_copy(plane,tmp,16);
    let packet=engine_packet(e);store64(packet+152,load64(packet+152)& ~2048);
    return en_change(e,1);
}

// For applications with their own rigid-body solver. A top-level leaf can
// borrow the solver's absolute pose in place of its local position/rotation.
// Copy nine row-major millionths and three nanometre offsets. Culling uses
// conservative mm bounds, while the GPU gets the full translation. Pass
// zero to resume the ordinary local pose. Static scenes need no pose table.
fn engine_viewport_pose(e,id,pose) {
    let n=en_node(e,id);
    if !n || !load64(e+7544) || load64(n+8)!=load64(e+64) || load64(n+16) {return 0;}
    let old=load64(n+392);
    if !pose {
        if !old {return 1;}
        store64(n+392,0);
    }else {
        if old && en_equal(old,pose,96) {return 1;}
        let k=0;
        while k<72 {
            let a=load64(pose+k);if a< -1001000 || a>1001000 {return 0;}
            k=k+8;
        }
        k=0;
        while k<24 {
            if !en_coord(load64(pose+72+k)/1000000) {return 0;}
            let row=pose+3*k;let j=0;
            while j<=k {
                let expected=0;if j==k {expected=1000000;}
                let dot=en_dot(pose+j*3,load64(row),load64(row+8),load64(row+16));
                if render__abs(dot-expected)>2500 {return 0;}
                j=j+8;
            }
            k=k+8;
        }
        // A reflection is orthogonal too. It is not a rigid rotation.
        let normal=e+7168;
        fixed3_cross(normal,pose,pose+24);
        if en_dot(normal,load64(pose+48),load64(pose+56),load64(pose+64))<=0 {return 0;}
        if !load64(e+7104) {
            let table=en_alloc(load64(e)*96);if !table {return 0;}
            store64(e+7104,table);
        }
        let dst=load64(e+7104)+((id&65535)-1)*96;
        store64(n+392,en_copy(dst,pose,96));
    }
    en_mark(n,1);return en_change(e,1);
}

// The HDR filter writes only colour. Keep the unfiltered scene depth
// for subsequent geometry, including when reusing an unchanged frame.
fn en_viewport_blit(e,d) {
    let g=e+10240;let main=load64(g+56);
    let dest=0;if load64(d+120) {dest=load64(d+80);}
    let w=engine_width(e);let h=engine_height(e);
    let blit=gui_gl_cached_proc(load64(d),"glBlitFramebuffer");
    let sub=load64(e+40);
    if (!main && !load64(sub+120)) || !blit {return 0;}
    let args=render__view_zero(e+10752,96);
    store64(args+16,w);store64(args+24,h);store64(args+48,w);store64(args+56,h);
    store64(args+72,0x2600);
    render_gl(d,"glBindFramebuffer",0x8ca9,dest,0,0,0,0);
    let mask=0x4100;
    if load64(engine_packet(e)+112) {
        render_gl(d,"glBindFramebuffer",0x8ca8,load64(load64(g+72)+16),0,0,0,0);
        store64(args+64,0x4000);ffi_call_words(blit,args);mask=0x0100;
    }
    let src=load64(sub+80);if main {src=load64(main+16);}
    render_gl(d,"glBindFramebuffer",0x8ca8,src,0,0,0,0);
    store64(args+64,mask);ffi_call_words(blit,args);
    render_gl(d,"glBindFramebuffer",0x8d40,dest,0,0,0,0);
    render_viewport(d,0,0,w,h);
    return !(render_gl(d,"glGetError",0,0,0,0,0,0)&0xffffffff);
}

fn engine_viewport_draw(e) {
    if !engine_running(e) {return 0;}
    let d=load64(e+7544);
    if !d || !render_live(d) || !en_plan(e) {return 0;}
    if load64(e+7552) {
        let ok=ffi_call(load64(e+7552),1,engine_packet(e),0,0,0,0);
        if ok {en_stat(e,ENGINE_DRAW_CALLS,engine_stat(e,ENGINE_BATCHES));}
        return ok;
    }
    render_cull(d,0);render_depth_lequal(d,1);
    let ok=en_gl_draw(e) && en_viewport_blit(e,d);
    render_depth_lequal(d,0);render_depth_write(d,1);
    return ok;
}
