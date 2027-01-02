// Device-local, retained acceleration structures for the native preview.
// The shader reads the SDK vertex layout directly. A mesh has one BLAS,
// regardless of how many objects reference it. A changed transform only
// revises its instance and rebuilds the small top-level tree.
import "../../lib/vulkan.flex";
import "film.flex";
import "rays-compiled.flex";

// Ray context (2048 bytes). Offsets 0 and 136 save device and caller state.
// 272 separate full-resolution film, 280 film resolve, 288 opaque preview command, 296 scene scope,
// 336 frame scope, 376 GL presenter,
// 384 scene, histories, readback and instance buffers, 416 TLAS plan,
// 424 mesh slots, texture slots, 440 update and draw commands, 456 submit,
// 464 mesh and texture counts, 480 frame width/height, 496 raster bytes,
// 504 image and lighting revisions, sequence, 528 instance stamps,
// 536 active count, triangle count, 552 begin and barrier info, 568 blended scene,
// 576 upload scope, 640 previous camera, 704 frame header,
// 1216 instance staging, 1344 cached uniform block, 1856 compute programs,
// 1904 opaque preview programs sharing the same filters and resolve.
// Scene buffer: header (512 B), one 64-byte material record per node,
// packed mesh vertices, then tightly packed RGBA maps prefixed by W and H.
// All shader offsets are words relative to the end of the header.
fn en_ray_unpack() {
    let n=(en_ray_packed_bytes+2)/3*4;let data=en_alloc(n+256);
    if !data {return 0;}
    if en_ray_encoded(data)!=n {en_release(data,n+256);return 0;}
    return en_program_unpack(data,n,en_ray_packed_bytes,en_ray_raw_bytes);
}
fn en_ray_programs(c) {
    let raw=en_ray_unpack();if !raw {return 0;}
    let p=raw;let end=p+en_ray_raw_bytes;let i=0;
    let first=0;let limit=en_ray_passes;
    if load64(c+272) {first=limit;limit=first+en_ray_film_passes;}
    while i<limit && p+8<=end {
        let bytes=load64(p);p=p+8;
        if bytes<20 || bytes>end-p {en_release(raw,en_ray_raw_bytes);return 0;}
        if i>=first {
            let pipeline=vk_ray_program(p,bytes,3);
            if !pipeline {en_release(raw,en_ray_raw_bytes);return 0;}
            store64(c+1856+(i-first)*8,pipeline);
            if !first {
                if i==0 || i==4 {
                    pipeline=vk_ray_specialize(p,bytes,3,0,0);
                    if !pipeline {en_release(raw,en_ray_raw_bytes);return 0;}
                }
                store64(c+1904+i*8,pipeline);
            }
        }
        p=p+bytes;i=i+1;
    }
    en_release(raw,en_ray_raw_bytes);return i==limit;
}
// Include user and generated LOD chains so a distance change can select
// another BLAS without uploading vertices. Ignore unreferenced assets.
fn en_ray_inventory(e,c) {
    store64(c+464,load64(e+112));store64(c+472,load64(e+128));
    store64(c+424,vk_mem((load64(c+464)+1)*en_ray_mesh_bytes));store64(c+432,vk_mem((load64(c+472)+1)*8));
    return 512+en_ray_index(e,c,(load64(e)+1)*64);
}
// Do not shade from a host-visible mapping. On a discrete GPU a small
// PCIe aperture can turn scattered texture reads into host round trips.
// Retire all transient transfer commands before allocating BVH storage.
fn en_ray_upload(e,c,buf) {
    vk_mark(c+576);let cmd=vk_commands();if !cmd {return 0;}
    let i=1;
    while i<=load64(c+464) {
        let a=en_mesh(e,i);let offset=load64(en_ray_mesh(c,i));
        if offset {
            if vk_update(cmd,buf,512+offset*4,load64(a),load64(a+8)) {return 0;}
            en_inc(e,ENGINE_GEOMETRY_BYTES,load64(a+8));
        }
        i=i+1;
    }
    i=1;
    while i<=load64(c+472) {
        let t=en_tex(e,i);let offset=load64(en_ray_map(e,c,t));
        if offset {
            let p=c+1216;vk_u32(p,load64(t+24));vk_u32(p+4,load64(t+32));
            if vk_update(cmd,buf,512+offset*4,p,8) ||
               vk_update(cmd,buf,520+offset*4,load64(t),load64(t+8)) {return 0;}
            en_inc(e,ENGINE_TEXTURE_BYTES,load64(t+8)+8);
        }
        i=i+1;
    }
    if vk_barrier(cmd) || vk_submit(cmd) {return 0;}
    vk_discard(c+576);return 1;
}
fn en_ray_geometry(e,c,buf) {
    let i=1;
    let top=vk_build_plan(vk_instance_geometry(load64(c+408)),0,load64(e),8);if !top {return 0;}
    store64(c+416,top);
    let storage=(load64(top+96)+255)& -256;let scratch=load64(top+112);
    while i<=load64(c+464) {
        let a=en_mesh(e,i);let slot=en_ray_mesh(c,i);
        if load64(slot) {
            let offset=load64(slot)*4;
            let g=vk_triangle_geometry(buf,32,load64(a+16));
            store64(g+48,load64(buf+24)+512+offset);
            let plan=vk_build_plan(g,1,load64(a+16)/3,4);if !plan {return 0;}
            store64(slot+8,plan);store64(slot+16,storage);
            storage=storage+((load64(plan+96)+255)& -256);
            scratch=en_max(scratch,load64(plan+112));
        }
        i=i+1;
    }
    // A single scratch range is reused in submission order. A barrier
    // separates every writer, including the later instance builds.
    let pool=vk_buffer(storage,0x120000,0);if !pool {return 0;}
    let work=vk_buffer(scratch+vk_scratch_alignment,0x20020,0);if !work {return 0;}
    if !vk_build_bind(top,pool,0,work) {return 0;}
    let cmd=vk_commands();if !cmd {return 0;}i=1;
    while i<=load64(c+464) {
        let slot=en_ray_mesh(c,i);let plan=load64(slot+8);
        if plan {
            let blas=vk_build_bind(plan,pool,load64(slot+16),work);
            if !blas || vk_build_record(cmd,plan) || vk_barrier(cmd) {return 0;}
            store64(slot+24,vk_acceleration_address(blas));if !load64(slot+24) {return 0;}
            en_inc(e,ENGINE_AS_BUILDS,1);
        }
        i=i+1;
    }
    return !vk_submit(cmd);
}
fn en_ray_scene(e,c) {
    vk_discard(c+296);render__view_zero(c+384,112);render__view_zero(c+504,56);
    let bytes=en_ray_inventory(e,c);
    if bytes>vk_storage_range {vk_status=-10012;return 0;}
    let buf=vk_buffer(bytes,0xa0022,0);if !buf {return 0;}
    store64(c+384,buf);
    let instances=vk_buffer_prefer(load64(e)*64,0xa0000,1,1);if !instances {return 0;}
    store64(c+408,instances);store64(c+528,vk_mem((load64(e)+1)*160));
    if !en_ray_upload(e,c,buf) || !en_ray_geometry(e,c,buf) {return 0;}
    vk_mark(c+336);return 1;
}
fn en_ray_record(c,w,h,count,programs) {
    let cmd=vk_record(0);if !cmd {return 0;}
    let top=load64(load64(c+416)+40);let i=0;
    while i<count {
        if vk_ray_record(cmd,load64(programs+i*8),top,c+384,(w+7)/8,(h+7)/8,1) {return 0;}
        i=i+1;
    }
    if vk_call("vkEndCommandBuffer",cmd,0,0,0,0,0) {return 0;}
    return cmd;
}
fn en_ray_frame(c,w,h) {
    let n=w*h;
    if w==load64(c+480) && h==load64(c+488) {return 1;}
    vk_discard(c+336);store64(c+440,0);store64(c+552,0);
    let stride=64;let passes=en_ray_passes;
    if load64(c+272) {stride=48;passes=1;}
    if n*stride>vk_storage_range {vk_status=-10012;return 0;}
    let work=vk_buffer(n*stride,0x20,0);if !work {return 0;}
    let image=vk_buffer_prefer(n*4,0x20,1,8);if !image {return 0;}
    store64(c+392,work);store64(c+400,image);
    let cmd=en_ray_record(c,w,h,passes,c+1856);if !cmd {return 0;}
    if load64(c+272) {
        let last=en_ray_record(c,w,h,en_ray_film_passes,c+1856);if !last {return 0;}
        store64(c+280,last);
    }else {
        let opaque=en_ray_record(c,w,h,passes,c+1904);if !opaque {return 0;}
        store64(c+288,opaque);
    }
    store64(c+448,cmd);store64(c+456,vk_struct(88,4));
    store64(c+480,w);store64(c+488,h);store64(c+504,0);store64(c+520,0);
    store64(c+552,vk_struct(32,42));store64(c+560,vk_barrier_info());return 1;
}
// Reuse one resettable command buffer for all per-frame changes. The
// previous submission is complete before any mapped instance is edited.
fn en_ray_begin_updates(c) {
    let cmd=load64(c+440);
    if !cmd {cmd=vk_record(0);store64(c+440,cmd);return cmd;}
    return !vk_call("vkBeginCommandBuffer",cmd,load64(c+552),0,0,0,0);
}
// A deformation retains the triangle count and device address. Re-record
// only affected bottom-level builds, with the original plans and storage.
// The same scratch buffer serves every BLAS and the subsequent TLAS.
fn en_ray_deform(e,c) {
    if !load64(e+152) {return 1;}
    let cmd=load64(c+440);let barrier=load64(c+560);let i=1;
    while i<=load64(c+464) {
        let m=en_mesh(e,i);let slot=en_ray_mesh(c,i);
        if en_ray_stale(slot,m) {
            if vk_update(cmd,load64(c+384),512+load64(slot)*4,load64(m),load64(m+8)) ||
               vk_void("vkCmdPipelineBarrier2KHR",cmd,barrier,0,0,0,0) ||
               vk_build_record(cmd,load64(slot+8)) ||
               vk_void("vkCmdPipelineBarrier2KHR",cmd,barrier,0,0,0,0) {return 0;}
            en_inc(e,ENGINE_GEOMETRY_BYTES,load64(m+8));en_inc(e,ENGINE_AS_BUILDS,1);
            en_ray_synced(slot,m);
        }
        i=i+1;
    }
    return 1;
}
fn en_ray_end_updates(e,c) {
    let cmd=load64(c+440);
    if engine_stat(e,ENGINE_AS_BUILDS) && (!load64(c+272) || !load64(c+504)) {
        let plan=load64(c+416);vk_u32(plan+120,load64(c+536));
        if vk_build_record(cmd,plan) {return 0;}
    }
    return !vk_void("vkCmdPipelineBarrier2KHR",cmd,load64(c+560),0,0,0,0) &&
           !vk_call("vkEndCommandBuffer",cmd,0,0,0,0,0);
}
// The CPU stamps avoid reading uncached mapped VRAM. Compare the packed
// matrix separately so a tint change cannot force an acceleration build.
fn en_ray_instances(e,c) {
    if !load64(e+152) && load64(c+504) {return 1;}
    let root=load64(e+64);let n=load64(root+16);let count=0;let triangles=0;
    let buf=load64(c+384);let inst=load64(load64(c+408)+16);
    let v=c+1216;let dirty=0;let blend=0;
    while n {
        if load64(n+320) && load64(n+40) {
            let id=load64(n);let slot=id&65535;
            let visible=engine_visible(e,id);let mesh=load64(n+40);
            if load64(c+272) {visible=1;}else if visible {mesh=load64(n+328);}
            let mask=2+visible+4*((load64(n+56)&ENGINE_NO_SHADOW)==0);
            let stamp=load64(c+528)+count*160;
            if !blend && en_alpha(en_mat(e,load64(n+48))) {blend=1;}
            let revision=load64(n+232);
            if load64(stamp)!=id || load64(stamp+8)!=revision || load64(stamp+16)!=mesh ||
               load64(stamp+24)!=mask || id==load64(engine_packet(e)+240) {
                en_instance(e,n,v);
                let m=en_mat(e,load64(n+48));let flags=1;
                // Force non-opaque candidates per instance, so an alpha
                // material can share a mesh with an opaque one.
                if load64(m+80) || load64(m+8)<255 {flags=flags|8;}
                vk_u32(v+48,slot|(mask<<24));vk_u32(v+52,flags<<24);
                store64(v+56,load64(en_ray_mesh(c,mesh)+24));
                if !en_equal(stamp+32,v,64) {
                    en_copy(stamp+32,v,64);en_copy(inst+count*64,v,64);
                    en_inc(e,ENGINE_INSTANCE_BYTES,64);dirty=1;
                }
                en_ray_material(e,c,n,v+64,mesh);
                // Materials are addressed by permanent node slot, unlike the
                // compact TLAS. Siblings can move when another branch hides.
                let material=load64(c+528)+slot*160+96;
                if !en_equal(material,v+64,64) {
                    if vk_update(load64(c+440),buf,512+slot*64,v+64,64) {return 0;}
                    en_copy(material,v+64,64);
                    en_inc(e,ENGINE_INSTANCE_BYTES,64);
                }
                en_vec(stamp,id,revision,mesh);store64(stamp+24,mask);
                en_inc(e,ENGINE_UPDATED_RANGES,1);
            }else {en_inc(e,ENGINE_CACHE_HITS,1);}
            count=count+1;triangles=triangles+load64(en_mesh(e,mesh)+16)/3;
        }
        if load64(n+320) && load64(n+16) {n=load64(n+16);}else {n=en_after(n,root);}
    }
    if !count {return 0;}
    if dirty || count!=load64(c+536) || engine_stat(e,ENGINE_AS_BUILDS) {en_inc(e,ENGINE_AS_BUILDS,1);}
    store64(c+568,blend);store64(c+536,count);store64(c+544,triangles);return 1;
}
