// Device-independent side of the WebGPU tracer. The browser only creates
// buffers, applies these upload ranges and submits the compute passes.
import "web-tree.flex";

// Ray packet, 64-bit fields except the shader block.
//   0 upload ranges (binding, destination byte, source, bytes), count
//  16 buffer sizes in binding order (assets, BLAS, TLAS, objects)
//  48 tile width/height, useful strides, tile count, image width/height
// 104 submit, 112 film, 120 share live assets, 128 working set, 136 new assets
// 152 allocation size, 160 temporary BLAS and size, 176 tree, prior tree,
// 192 boxes, partition pointers, 208 object table and prior tree bytes,
// 224 stamps, map sizes, 240 object epoch, refit count, 256 dynamic BLAS and size.
// 272..1215 see ray-common.flex, 568 blended scene. 1216 tile origin, extent and crop (u32),
// 1248 scratch object, 2048 tree scratch, 3328 film state and layout.
fn en_web_op(c,binding,offset,src,bytes) {
    let count=load64(c+8);let p=load64(c)+count*32;
    if count && load64(p-32)==binding && load64(p-24)+load64(p-8)==offset &&
       load64(p-16)+load64(p-8)==src {
        store64(p-8,load64(p-8)+bytes);return 1;
    }
    en_vec(p,binding,offset,src);store64(p+24,bytes);store64(c+8,count+1);return 1;
}
fn en_web_alloc(e,film) {
    let slots=load64(e)+1;let meshes=load64(e+112)+1;
    // A photo before the first preview can create the studio map when
    // en_film_defaults visits the updated world. Reserve its descriptor.
    let textures=load64(e+128)+1+film;
    // At most two object updates and two tree nodes per slot, plus
    // vertex and BLAS uploads per mesh, textures and two initial buffers.
    let ops=4*slots+2*meshes+2*textures+2;
    let bytes=5120+ops*32+meshes*en_ray_mesh_bytes+textures*16+slots*(128+56+16+128+40);
    let c=en_alloc(bytes);if !c {return 0;}
    store64(c+152,bytes);store64(c+112,film);store64(c+272,film);
    let p=c+5120;store64(c,p);p=p+ops*32;
    store64(c+424,p);p=p+meshes*en_ray_mesh_bytes;store64(c+464,meshes-1);
    store64(c+432,p);p=p+textures*8;store64(c+472,load64(e+128));
    store64(c+232,p);p=p+textures*8;
    store64(c+176,p);p=p+slots*64;store64(c+184,p);p=p+slots*64;
    store64(c+192,p);p=p+slots*56;store64(c+200,p);p=p+slots*16;
    store64(c+208,p);p=p+slots*128;store64(c+224,p);
    store64(c+32,slots*64);store64(c+40,slots*128);return c;
}
fn engine_browser_uploaded(c) {
    // GPUQueue.writeBuffer has copied the data by the time it returns.
    en_release(load64(c+160),load64(c+168));store64(c+160,0);store64(c+168,0);
    store64(c+8,0);store64(c+136,0);return 1;
}
fn en_web_free_ray(c) {
    if c {
        engine_browser_uploaded(c);en_release(load64(c+256),load64(c+264));
        en_release(c,load64(c+152));
    }
    return 0;
}
fn en_web_ray_close(e) {
    let c=load64(e+17168);
    if c {
        en_stat(e,ENGINE_RESIDENT_BYTES,load64(c+496));
        en_web_free_ray(c);store64(e+17168,0);en_ray_reset_raster(e);
    }
    store64(e+17264,0);return 0;
}
// A photo can precede the next preview. Never let it borrow stale
// vertices, or mutate the live upload list during a separate capture.
fn en_web_deform(e,c,check_only) {
    if !load64(c+256) {return 1;}
    let i=1;
    while i<=load64(c+464) {
        let m=en_mesh(e,i);let slot=en_ray_mesh(c,i);
        if en_ray_stale(slot,m) && (check_only || !en_tree_deform(e,c,slot,m)) {return 0;}
        i=i+1;
    }
    return 1;
}
// Validate the binding sizes before building any mesh. A still may borrow
// current meshes, reference lists and maps. Its instance masks and LODs
// always live in an independent TLAS.
fn en_web_assets(e,c,limit) {
    let live=load64(e+17168);
    if load64(c+112) && live && en_ray_known(e,live) && en_web_deform(e,live,1) {
        store64(c+120,1);store64(c+424,load64(live+424));store64(c+432,load64(live+432));
        store64(c+16,load64(live+16));store64(c+24,load64(live+24));return 1;
    }
    let bytes=en_ray_index(e,c,16);let total=0;let largest=0;let i=1;
    while i<=load64(c+464) {
        let start=load64(en_ray_mesh(c,i));
        if start {
            let m=en_mesh(e,i);let count=load64(m+16)/3;total=total+count;largest=en_max(largest,count);
            en_web_op(c,1,start*4,load64(m),load64(m+8));en_inc(e,ENGINE_GEOMETRY_BYTES,load64(m+8));
        }
        i=i+1;
    }
    if !total || bytes+4*total>load64(e+17280) || bytes+4*total>limit {return 0;}
    i=1;
    while i<=load64(c+472) {
        let t=en_tex(e,i);let start=load64(en_ray_map(e,c,t));
        if start {
            let p=load64(c+232)+8*i;gui__put32(p,load64(t+24));gui__put32(p+4,load64(t+32));
            en_web_op(c,1,start*4,p,8);en_web_op(c,1,start*4+8,load64(t),load64(t+8));
            en_inc(e,ENGINE_TEXTURE_BYTES,load64(t+8)+8);
        }
        i=i+1;
    }
    store64(c+16,bytes+4*total);
    if !en_tree_bottom(e,c,total,largest,bytes) || load64(c+24)>load64(e+17280) {return 0;}
    store64(c+384,1);store64(c+136,1);return 1;
}
fn en_web_objects(e,c) {
    if !load64(e+152) && load64(c+504) {return 1;}
    let root=load64(e+64);let n=load64(root+16);let count=0;let faces=0;
    let epoch=load64(c+240)+1;let moved=0;let rebuild=0;let blend=0;let v=c+1248;
    while n {
        if load64(n+320) && load64(n+40) {
            let id=load64(n);let slot=id&65535;let mesh=load64(n+40);
            if !blend && en_alpha(en_mat(e,load64(n+48))) {blend=1;}
            let visible=engine_visible(e,id);
            if load64(c+112) {visible=1;}else if visible {mesh=load64(n+328);}
            let mask=2+visible+4*((load64(n+56)&ENGINE_NO_SHADOW)==0);
            let stamp=load64(c+224)+slot*40;let box=load64(c+192)+slot*56;
            let fresh=load64(stamp)!=id || load64(stamp+32)!=epoch-1;
            let revision=load64(n+232);let m=en_mesh(e,mesh);
            if fresh || load64(stamp+8)!=revision || load64(stamp+16)!=mesh ||
               load64(stamp+24)!=mask || id==load64(engine_packet(e)+240) {
                if fresh {rebuild=1;}
                let obj=load64(c+208)+slot*128;
                en_instance(e,n,v);
                gui__put32(v+48,load64(en_ray_mesh(c,mesh)+8));gui__put32(v+52,mask);
                let scale=load64(n+224);render_float(v+56,1000000,scale*scale);gui__put32(v+60,0);
                // A deformation can move the bounds without touching
                // either the transform or the mesh root.
                if fresh || en_ray_dynamic(m) || !en_equal(obj,v,52) {
                    en_tree_instance(v+128,n,m);
                    if fresh || !en_equal(box,v+128,48) {
                        en_copy(box,v+128,56);moved=moved+1;
                    }
                }
                if fresh || !en_equal(obj,v,64) {
                    en_copy(obj,v,64);en_web_op(c,4,slot*128,obj,64);en_inc(e,ENGINE_INSTANCE_BYTES,64);
                }
                en_ray_material(e,c,n,v+64,mesh);
                if fresh || !en_equal(obj+64,v+64,64) {
                    en_copy(obj+64,v+64,64);en_web_op(c,4,slot*128+64,obj+64,64);en_inc(e,ENGINE_INSTANCE_BYTES,64);
                }
                en_vec(stamp,id,revision,mesh);store64(stamp+24,mask);en_inc(e,ENGINE_UPDATED_RANGES,1);
            }else {en_inc(e,ENGINE_CACHE_HITS,1);}
            store64(stamp+32,epoch);store64(load64(c+200)+count*8,box);
            count=count+1;faces=faces+load64(m+16)/3;
        }
        if load64(n+320) && load64(n+16) {n=load64(n+16);}else {n=en_after(n,root);}
    }
    if !count {return 0;}
    // Refit sparse motion. Repartition after large changes or prolonged
    // deformation to avoid leaving a badly overlapping tree in service.
    if count!=load64(c+536) || moved*4>count || (moved && load64(c+248)>=120) {rebuild=1;}
    if rebuild || moved {
        en_tree_top(e,c,count,rebuild);
        if rebuild {store64(c+248,0);}else {store64(c+248,load64(c+248)+1);}
    }
    store64(c+568,blend);store64(c+240,epoch);store64(c+536,count);store64(c+544,faces);return 1;
}
fn en_web_scene_bytes(c) {
    let bytes=load64(c+32)+load64(c+40)+544;
    if !load64(c+120) {bytes=bytes+load64(c+16)+load64(c+24);}
    return bytes;
}
fn en_web_ray_counts(e,c) {
    en_stat(e,ENGINE_INSTANCES,load64(c+536));en_stat(e,ENGINE_GPU_BYTES,load64(c+128));
    en_stat(e,ENGINE_PACKED_BYTES,engine_stat(e,ENGINE_INSTANCE_BYTES));
    en_stat(e,ENGINE_UPLOAD_BYTES,engine_stat(e,ENGINE_GEOMETRY_BYTES)+engine_stat(e,ENGINE_TEXTURE_BYTES)+
        engine_stat(e,ENGINE_INSTANCE_BYTES)+engine_stat(e,ENGINE_UNIFORM_BYTES));
    return 1;
}
fn en_web_tile(c,x,y,w,h,dx,dy,dw,dh) {
    let a=c+1216;
    gui__put32(a,x);gui__put32(a+4,y);gui__put32(a+8,w);gui__put32(a+12,h);
    gui__put32(a+16,dx);gui__put32(a+20,dy);gui__put32(a+24,dw);gui__put32(a+28,dh);
    return 1;
}
fn en_web_limit(e) {if load64(e+344) {return load64(e+344);}return 4294967296;}
fn en_web_resident(e) {
    // Raster uniforms and the empty texture exist from device creation.
    return en_max(engine_stat(e,ENGINE_RESIDENT_BYTES),load64(e)*80+9*256+32+4);
}
fn en_web_preview(e,prior) {
    let c=load64(e+17168);let w=engine_width(e);let h=engine_height(e);
    if c {prior=load64(c+496);}
    let limit=en_web_limit(e)-prior;
    let fit=load64(e+17272) && load64(e+184)==ENGINE_ADAPTIVE;
    let minimum=w*h;if fit {minimum=(minimum+3)/4;}
    if minimum*64>load64(e+17280) || limit<minimum*68 {return 0;}
    let fitted=0;let ready=0;
    while !ready {
        en_ray_visible(e);
        if !c || !en_ray_known(e,c) {
            if c && load64(c+136) {
                // A fitted size can generate new display meshes. The old
                // upload list was never submitted, so discard its counters.
                en_stat(e,ENGINE_GEOMETRY_BYTES,0);en_stat(e,ENGINE_TEXTURE_BYTES,0);en_stat(e,ENGINE_AS_BUILDS,0);
            }
            en_web_free_ray(c);c=en_web_alloc(e,0);store64(e+17168,c);
            if !c {en_ray_reset_raster(e);return 0;}
            store64(c+496,prior);
            if !en_web_assets(e,c,limit-minimum*68) {return 0;}
        }
        let cap=en_min(load64(e+17280)/64,(limit-en_web_scene_bytes(c))/68);
        if fit {store64(e+17264,cap);}
        ready=w*h<=cap;
        if !ready {
            if !fit || fitted || cap<minimum || !en_fit_pixels(e,w,h,load64(e+17328),load64(e+17336)) {return 0;}
            w=engine_width(e);h=engine_height(e);fitted=1;
            en_stat(e,ENGINE_BUDGET_STEPS,1);
        }
    }
    let bytes=prior+en_web_scene_bytes(c)+w*h*68;
    let grid=en_ray_grid(e,c);let tw=grid&65535;let th=grid>>16;
    let active=load64(e+216) && load64(e+184)==ENGINE_ADAPTIVE;
    if !active || load64(c+48)!=tw || load64(c+56)!=th {
        store64(e+17296,0);store64(e+17304,0);
        store64(e+17320,load64(e+160)-active);
    }
    store64(c+128,bytes);store64(c+88,w);store64(c+96,h);
    store64(c+48,tw);store64(c+56,th);store64(c+80,1);
    let mode=en_ray_mode(e,c,grid);let samples=1;
    if mode==2 {samples=load64(e+17200)+1;}
    let work=samples<=en_preview_limit && (mode!=2 || !load64(e+216));
    store64(c+104,work);
    if work {
        if (load64(e+152) && !en_web_deform(e,c,0)) || !en_web_objects(e,c) {return 0;}
        en_ray_header(e,c,samples,mode,grid);en_web_tile(c,0,0,tw,th,0,0,w,h);
        store64(c+504,load64(e+144));store64(c+512,load64(e+17176));store64(e+17200,samples);
        en_stat(e,ENGINE_DISPATCHES,6);en_stat(e,ENGINE_TRIANGLES,load64(c+544));
        en_stat(e,ENGINE_UNIFORM_BYTES,544);
    }
    en_web_ray_counts(e,c);en_stat(e,ENGINE_RESIDENT_BYTES,bytes);store64(e+152,0);return 1;
}
fn engine_browser_tracer(e,limit) {
    if !engine_running(e) || engine_backend(e)!=ENGINE_WEBGPU || load64(e+32) {return 0;}
    engine_shutter_cancel(e);en_web_ray_close(e);
    // Keep word offsets and the allocation sizes representable on Wasm32.
    store64(e+17280,render__limit(limit,0,268435456));
    en_vec(e+17288,0,0,0);store64(e+17208,0);
    store64(e+17192,ENGINE_RAY_FAILED*(limit<0));return 1;
}
// Ignore stale timing callbacks, isolated stalls and stationary samples.
// Change ray density on a sustained miss or sustained spare capacity.
// Keep the learned size for the next drag.
fn engine_browser_motion(e) {
    if !load64(e+17168) || !load64(e+216) || load64(e+184)!=ENGINE_ADAPTIVE {return 0;}
    return load64(e+160);
}
fn engine_browser_completed(e,serial,us) {
    // A genuinely slow GPU may lag by many frames. Count its completions
    // in order, discarding duplicates and samples from previous sizes.
    if us<0 || !engine_browser_motion(e) || serial>load64(e+160) || serial<=load64(e+17320) {return 0;}
    store64(e+17320,serial);
    let goal=load64(e+192);let c=load64(e+17168);let pixels=load64(c+48)*load64(c+56);
    let slow=0;let fast=0;
    if us>goal*6/5 {slow=load64(e+17296)+1;}
    if us<goal*3/4 {fast=load64(e+17304)+1;}
    if slow>=4 || fast>=10 {
        let cap=load64(e+17288);if !cap {cap=230400;}
        if slow>=4 {cap=en_max(57600,pixels*3/4);}
        else if pixels>=cap*98/100 {cap=en_min(2097152,cap*5/4);}
        en_vec(e+17288,cap,0,0);store64(e+17320,load64(e+160));
    }else {store64(e+17296,slow);store64(e+17304,fast);}
    return 1;
}
fn engine_browser_rays(e) {return load64(e+17168);}
fn en_web_plan(e) {
    let prior=en_web_resident(e);
    if !en_begin_plan(e) {return 0;}
    let reason=ENGINE_RAY_NO_DEVICE;
    if load64(e+32) {reason=ENGINE_RAY_PINNED;}
    else if load64(e+17192) {reason=ENGINE_RAY_FAILED;}
    else if load64(e+17280) {
        if load64(e+7600)>1 || !en_ray_compatible(e) {reason=ENGINE_RAY_FEATURES;}
        else {
            let fit=load64(e+17272) && load64(e+184)==ENGINE_ADAPTIVE;
            if load64(e+17208)!=load64(e+17176) || load64(e+17216)!=load64(e+344) || load64(e+17312)!=fit {
                if en_web_preview(e,prior) {store64(e+17184,0);store64(e+17208,0);return 1;}
                store64(e+17208,load64(e+17176));store64(e+17216,load64(e+344));store64(e+17312,fit);
            }
            reason=ENGINE_RAY_MEMORY;
        }
    }
    en_web_ray_close(e);store64(e+17184,reason);
    render__view_zero(engine_stats(e)+16,240);en_vec(e+17224,0,0,0);
    return en_plan_raster(e);
}

// A photo never edits the preview camera, its history, or its objects.
// Save the interactive counters across a canceled exposure as well.
fn en_film_recommended(e) {
    if !load64(e+17280) || !en_ray_film_supported(e) {return 0;}
    let need=en_web_resident(e)+load64(e)*192+engine_width(e)*engine_height(e)*4+131072;
    if need>=en_web_limit(e) {return 0;}
    return en_film_samples;
}
fn en_film_cancel(e) {
    let c=load64(e+8064);
    if c {
        en_ray_film_restore(e,c+3328+128);
        store64(e+8064,0);en_web_free_ray(c);
    }
    return 0;
}
fn engine_browser_ray_photo(e,samples,aperture,focus,softness,w,h) {
    if !engine_running(e) || !load64(e+17280) {return 0;}
    en_photo_reset(e,ENGINE_PHOTO_NO_DEVICE);
    if samples<8 {store64(e+8056,ENGINE_PHOTO_PREVIEW);return 0;}
    store64(e+8056,ENGINE_PHOTO_FEATURES);
    if !en_dimensions(w,h) || !en_lens_valid(e,samples,aperture,focus,softness) ||
       !en_ray_film_supported(e) {return 0;}
    let prior=en_web_resident(e);
    let limit=en_web_limit(e)-prior-w*h*4;
    store64(e+8056,ENGINE_PHOTO_MEMORY);
    if limit<1 {return 0;}
    let c=en_web_alloc(e,1);if !c {return 0;}
    let f=c+3328;store64(e+8064,c);en_ray_film_save(e,f+128);
    render__view_zero(engine_stats(e),256);en_vec(e+17224,0,0,0);
    if !en_world(e) || !en_follow(e) {engine_shutter_cancel(e);return 0;}
    en_film_defaults(e);store64(c+472,load64(e+128));
    if !en_web_assets(e,c,limit) || !en_web_objects(e,c) {engine_shutter_cancel(e);return 0;}
    let fixed=en_web_scene_bytes(c);let cap=en_min(load64(e+17280)/48,(limit-fixed)/48);
    // Keep individual WebGPU submissions bounded so a camera edit can
    // interrupt a large export even on an integrated device.
    let pixels=en_film_layout(f,w,h,en_min(cap,524288));
    if !pixels {engine_shutter_cancel(e);return 0;}
    if !focus {focus=render_view_distance(e+1024);}
    en_vec(f,prior,aperture,focus);en_vec(f+24,softness,samples,3+2*(samples>=32));
    store64(c+128,prior+fixed+pixels*48+w*h*4);store64(c+104,1);
    store64(c+48,load64(f+1104));store64(c+56,load64(f+1112));
    store64(c+64,load64(f+1264));store64(c+72,load64(f+1272));
    en_vec(c+80,load64(f+1232),w,h);
    store64(e+8000,1);store64(e+8112,load64(e+144));return c;
}
fn engine_browser_ray_step(e,step) {
    let c=load64(e+8064);
    if !c || load64(e+8112)!=load64(e+144) || load64(e+8000)!=step+1 {return 0;}
    let f=c+3328;let count=load64(f+32);let j=step%count;let tile=step/count;
    if tile>=load64(c+80) {return 0;}
    if !j {
        let w=load64(c+88);let h=load64(c+96);let tw=load64(c+48);let th=load64(c+56);
        let dx=load64(c+64);let dy=load64(c+72);let across=(w+dx-1)/dx;
        let x=tile%across*dx;let y=tile/across*dy;
        en_web_tile(c,render__limit(x-en_film_guard,0,w-tw),render__limit(y-en_film_guard,0,h-th),
                    tw,th,x,y,en_min(dx,w-x),en_min(dy,h-y));
    }
    store64(c+520,j);let a=en_ray_header(e,c,count,load64(f+40),0);
    // Rays use the vertical focal length and the sensor aspect ratio.
    // Keep an adaptively sized preview and its history alive throughout.
    gui__put32(a+208,load64(c+88));gui__put32(a+212,load64(c+96));
    if load64(f+24) {render_float(a+140,load64(f+24),1000);}
    render_float(a+248,load64(f+8),1000);render_float(a+252,load64(f+16),1000);
    en_inc(e,ENGINE_UNIFORM_BYTES,544);en_inc(e,ENGINE_DISPATCHES,1+4*(j+1==count));
    store64(e+8000,step+2);return 1;
}
fn engine_browser_ray_exposed(e,us,plan_us) {
    let c=load64(e+8064);if !c {return 0;}
    let f=c+3328;let samples=load64(f+32);
    if load64(e+8112)!=load64(e+144) || load64(e+8000)!=1+samples*load64(c+80) {return 0;}
    en_web_ray_counts(e,c);en_stat(e,ENGINE_RESIDENT_BYTES,load64(f));
    en_stat(e,ENGINE_TRIANGLES,load64(c+544));en_stat(e,ENGINE_SAMPLES,samples);
    en_stat(e,ENGINE_LINEAR_SAMPLES,samples);en_stat(e,ENGINE_FRAME_US,us);
    en_stat(e,ENGINE_PLAN_US,plan_us);en_stat(e,ENGINE_EXPOSURE_US,us);
    store64(e+8048,ENGINE_PATH_TRACED);store64(e+8056,0);store64(e+17256,2);
    store64(e+8088,load64(f+40));store64(e+8096,load64(c+80));
    store64(e+8064,0);en_web_free_ray(c);engine_shutter_cancel(e);return 1;
}
