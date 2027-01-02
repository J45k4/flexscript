// Retained scene and assets. All bulk storage is engine-local.
// Scene coordinates are millimetres. Angles are millidegrees, basis vectors
// are millionths, and uniform scale is in thousandths. Zero is the root.
import "../render/view.flex";

// Engine header (byte offsets). The native and browser hosts supply storage,
// device selection, presentation and a clock. Scene code needs no FFI.
//   0 capacity, dimensions, backend, request, device, window, running
//  64 node/mesh/material/texture tables, free list, live count, asset counts
// 136 asset capacity, revision, invalidations, frame, features, quality
// 184 fixed quality (-1 adaptive), budget us, slow/fast streaks, interacting
// 224 background, exposure, minimum diameter (1/1000 px), distance
// 256 direction to sun, ambient, intensity, emitter mask, sunlight colour
// 336 shadow size, resource budget, retention, valid instance slots
// 368 CPU pixels, depth, shadow, post, pixel capacity, shadow capacity
// 416 sorted pointers, scratch, slot stamps, occluders, occluder count
// 456 arena bytes, shadow dirty, scene radius, last frame time, window title, studio ID, pending quality+1
// 512 stats, 768 submission header, 1024 view, 1536 view scratch,
// 2048 shadow view, 2560 orbit, 3072 per-pass uniforms, 5120 lights,
// 5248 softbox axes, 5376 shape scratch through 6799,
// 6848 projection epoch, 6856 memory-limited quality + 1 (0 unrestricted),
// 6864 environment yaw, blur, background intensity, 6888 cached image revision,
// 6896 sun radius (-1 for default), 6904 automatic passes, 6912 probe
// policy (0 automatic, 1 studio in use, 2 explicit, 3 memory-limited),
// 6920 software bloom scratch and byte size, 6936 softbox mask,
// 6944 four outward lamp normals, 7040 haze density and asymmetry,
// 7056 software camera in light space, 7080 indirect radius, occlusion,
// 7096 reflected light strength, 7104 world visibility uniforms (32B),
// 7136 visibility volume, 7144 casters (0 clean, 1 dirty, 2 empty), 7168 scratch.
// 7520 kernel directory, 7528 valid frame, 7536 GL readback revision,
// 7568 linear clear RGBA,
// 7600 HDR sample count/index, 7680 four local lights, 7904 tracked
// camera (node, yaw, pitch, distance, focal, near, far, error), 8000 shutter
// (next sample, count, width, height, CPU accumulator, start), 8048 last
// photo method, decision, active film, 8072 retained LOD/occlusion counts,
// 8088 photo bounce limit and tile count,
// 8112 unfinished still revision, aperture, focus and softness,
// 8144 saved visibility grid origin and cell size across effect toggles,
// 8192 occluders.
// 10240 native device state, 10880 pick, 10912 shadow slope, 10936 texel,
// 11008 shading, 11520 two 12-vertex clip buffers, 16128 display curve.
// 17168 ray preview, last non-camera revision, preview reason, device failed,
// 17200 retained samples, 17208 failed scene revision, failed byte budget,
// 17224 ray frame counters (outside the original 32-word frame packet).
// 17248 active Vulkan film, 17256 last film device (1 Vulkan, 2 WebGPU).
// 17264 ray preview pixel budget, 17272 interactive size set by engine_fit.
// 17280 WebGPU compute storage binding limit, zero disables the tracer.
// 17288 WebGPU lighting sample cap during motion, slow and fast streaks.
// 17312 interactive fit permitted on last WebGPU budget rejection.
// 17320 WebGPU motion frames through this serial have been accounted for.
// 17328 requested width and height before fitting the interactive sensor.
// 17344 optional first-person controller, 17352 borrowed game solids,
// 17360 solids valid, 17368 transform and bound counts from early queries.
// 17384 mesh staging buffer, 17392 byte capacity, 17400 programmable packet.
global en_header_bytes=17408;
global ENGINE_AUTO=0;
global ENGINE_SOFTWARE=1;
global ENGINE_GL=2;
global ENGINE_WEBGL2=3;
global ENGINE_WEBGPU=4;
global ENGINE_RDNA=5;

global ENGINE_HIDDEN=1;
global ENGINE_OVERLAY=2;
global ENGINE_SELECTED=4;
global ENGINE_NO_SHADOW=8;
global ENGINE_NO_CULL=16;
global ENGINE_NO_COLLISION=32;

global ENGINE_OCCLUSION=1;
global ENGINE_DEPTH=2;
global ENGINE_POST=4;
global ENGINE_SHADOW=8;
global ENGINE_FULL=2;
global ENGINE_BALANCED=1;
global ENGINE_FAST=0;
global ENGINE_ADAPTIVE= -1;
global ENGINE_CLAMP=0;
global ENGINE_REPEAT=1;
global ENGINE_MIRROR=2;
global en_node_bytes=600;

fn engine_scene(e) {return e;}
fn engine_width(e) {return load64(e+8);}
fn engine_height(e) {return load64(e+16);}
fn engine_backend(e) {return load64(e+24);}
fn engine_running(e) {return e && load64(e+56);}
fn engine_count(e) {return load64(e+104);}
fn engine_packet(e) {return e+768;}
fn engine_quality(e) {return load64(e+176);}
// Timing controls how many pixels to sample. Only an explicit profile
// or an allocation limit may change the scene, lights and display curve.
fn en_scene_quality(e) {
    if load64(e+184)!=ENGINE_ADAPTIVE {return engine_quality(e);}
    if load64(e+6856) {return load64(e+6856)-1;}
    return ENGINE_FULL;
}
fn engine_stats(e) {return e+512;}
fn engine_stat(e,field) {
    if !e || field<0 || field>=37 {return 0;}
    if field>=35 {
        // Read the submitted grid, not the next timing recommendation.
        let c=load64(e+17168);
        if !c || !load64(e+17200) || !load64(e+7528) || load64(e+8000) {return 0;}
        return (load64(c+704+232)>>(32+16*(field-35)))&65535;
    }
    if field>=32 {return load64(e+17224+(field-32)*8);}
    return load64(engine_stats(e)+field*8);
}
fn en_stat(e,field,n) {
    if field>=32 {store64(e+17224+(field-32)*8,n);}
    else {store64(engine_stats(e)+field*8,n);}
    return n;
}
fn en_inc(e,field,n) {return en_stat(e,field,engine_stat(e,field)+n);}
fn en_vec(p,x,y,z) {store64(p,x);store64(p+8,y);store64(p+16,z);return p;}
fn en_equal(a,b,n) {
    let i=0;
    while i+8<=n {if load64(a+i)!=load64(b+i) {return 0;}i=i+8;}
    while i<n {if load8(a+i)!=load8(b+i) {return 0;}i=i+1;}
    return 1;
}
fn en_copy(dst,src,bytes) {
    let i=0;
    while i+8<=bytes {store64(dst+i,load64(src+i));i=i+8;}
    while i<bytes {store8(dst+i,load8(src+i));i=i+1;}
    return dst;
}
fn en_min(a,b) {if a<b {return a;}return b;}
fn en_max(a,b) {if a>b {return a;}return b;}
fn en_coord(x) {return x>= -100000000 && x<=100000000;}
// 1 changes visibility and shadows, 2 visibility only, 4 uniforms and
// frame state, 8 instance payload only. Any change can affect reflections.
fn en_revision(e,mask) {
    store64(e+144,load64(e+144)+1);
    store64(e+152,load64(e+152)|mask);
    if mask&1 {store64(e+464,1);}
    return 1;
}
// Only a camera move permits reuse of lighting at reprojected points.
// In particular, offscreen and material edits can change visible light.
fn en_change(e,mask) {
    en_revision(e,mask);store64(e+17176,load64(e+144));return 1;
}
fn en_reproject(e,mask) {
    store64(e+6848,load64(e+6848)+1);return en_change(e,mask);
}
fn en_reset_budget(e) {
    if load64(e+6856) && load64(e+184)==ENGINE_ADAPTIVE {
        if !load64(e+216) {store64(e+504,3);}
        en_reproject(e,1);
    }
    if load64(e+6912)==3 {store64(e+6912,0);en_change(e,4);}
    store64(e+6856,0);return 1;
}
fn en_dimensions(w,h) {
    return w>=1 && h>=1 && w<=8192 && h<=8192 && w*h<=16777216 && w<=64*h && h<=64*w;
}

// Parent/child/sibling links are private pointers.
// Public node IDs include the slot generation so removed handles stay dead.
// 0 ID, parent, first child, next, prev, mesh, material, flags
// 64 translation, rotation XYZ, scale, dirty bits (1 pose, 2 subtree)
// 128 world translation, 152 rotation columns, 224 scale, 232 revision
// 240 own centre/radius, 272 subtree min/max, 320 subtree count
// 328 chosen mesh, 336 camera depth, 344 sort key, 352 pass, 360 visible
// 368 projected diameter, 376 subtree no-cull flag, 384 colour override, 392 free link.
// 400 projection rectangle, 464 signed projection epoch (negative if culled),
// 472 signed group epoch, 480 pre-occlusion mesh, key, pass, intersects view.
// 512 packed revision, 520 cached 80-byte instance independent of draw order.
fn en_node(e,id) {
    let index=id&65535;
    if !e || id<=0 || !index || index>load64(e) {return 0;}
    let n=load64(e+64)+index*en_node_bytes;
    if load64(n)!=id {return 0;}
    return n;
}
fn engine_alive(e,id) {return en_node(e,id)!=0;}
fn engine_parent(e,id) {
    let n=en_node(e,id);if !n {return -1;}
    return load64(load64(n+8));
}
fn en_mark(n,bits) {
    store64(n+120,load64(n+120)|bits);
    let p=load64(n+8);
    while p && !(load64(p+120)&2) {store64(p+120,load64(p+120)|2);p=load64(p+8);}
    return 1;
}
fn en_link(n,parent) {
    let next=load64(parent+16);
    store64(n+8,parent);store64(n+24,next);store64(n+32,0);
    if next {store64(next+32,n);}
    store64(parent+16,n);return en_mark(n,3);
}
fn en_unlink(n) {
    let parent=load64(n+8);let next=load64(n+24);let prev=load64(n+32);
    if prev {store64(prev+24,next);}else {store64(parent+16,next);}
    if next {store64(next+32,prev);}
    en_mark(parent,2);return 1;
}
fn engine_reparent(e,id,parent) {
    if !e {return 0;}
    let n=en_node(e,id);let p=load64(e+64);
    if parent {p=en_node(e,parent);}
    if !n || !p {return 0;}
    if p==load64(n+8) {return 1;}
    let a=p;
    while a {if a==n {return 0;}a=load64(a+8);}
    en_unlink(n);en_link(n,p);return en_change(e,1);
}
fn en_mesh(e,id) {
    if !e || id<=0 || id>load64(e+112) {return 0;}
    return load64(e+72)+id*128;
}
fn en_mat(e,id) {
    if !e || id<=0 || id>load64(e+120) {return 0;}
    return load64(e+80)+id*96;
}
fn en_tex(e,id) {
    if !e || id<=0 || id>load64(e+128) {return 0;}
    return load64(e+88)+id*128;
}
fn engine_add(e,parent,mesh,material) {
    if engine_pass_packet(e) && mesh {return engine_lit_mesh(e,parent,mesh,material,0);}
    return en_insert(e,parent,mesh,material);
}
fn en_insert(e,parent,mesh,material) {
    if !e || !load64(e+96) {return 0;}
    let p=load64(e+64);
    if parent {p=en_node(e,parent);if !p {return 0;}}
    if mesh || material {if !en_mesh(e,mesh) || !en_mat(e,material) {return 0;}}
    let n=load64(e+96);store64(e+96,load64(n+392));
    let id= -load64(n);render__view_zero(n,en_node_bytes);
    store64(n,id);store64(n+48,material);store64(n+40,mesh);
    store64(n+112,1000);store64(n+384,-1);
    en_link(n,p);store64(e+104,load64(e+104)+1);en_change(e,1);return id;
}
fn engine_group(e,parent) {return engine_add(e,parent,0,0);}
// Walk a subtree without allocating or using the call stack.
fn en_after(n,stop) {
    while n!=stop {
        if load64(n+24) {return load64(n+24);}
        n=load64(n+8);
    }
    return 0;
}
fn engine_remove(e,id) {
    let root=en_node(e,id);if !root {return 0;}
    let passes=engine_pass_packet(e);
    en_unlink(root);
    let n=root;
    while n {
        let next=load64(n+16);
        if !next {next=en_after(n,root);}
        if passes && load64(n+40) {ep_caster(passes,ep_object(passes,load64(n)),0);}
        if load64(e+7904)==load64(n) {store64(e+7904,0);store64(e+7960,0);}
        store64(n,-load64(n)-65536);
        store64(n+392,load64(e+96));store64(e+96,n);
        store64(e+104,load64(e+104)-1);n=next;
    }
    return en_change(e,1);
}
fn en_pose_edit(e,n) {
    en_mark(n,1);
    // A player's empty transform rig moves the eye without moving any
    // surfaces. Retain the lighting history, shadow map and collision set.
    // Adding or revealing geometry already schedules a full scene edit.
    if !load64(n+40) && !load64(n+320) {return en_revision(e,2);}
    return en_change(e,1);
}
fn engine_position(e,id,x,y,z) {
    let n=en_node(e,id);if !n || !en_coord(x) || !en_coord(y) || !en_coord(z) {return 0;}
    if load64(n+64)==x && load64(n+72)==y && load64(n+80)==z {return 1;}
    en_vec(n+64,x,y,z);return en_pose_edit(e,n);
}
fn engine_rotation(e,id,x,y,z) {
    let n=en_node(e,id);if !n {return 0;}
    x=x%360000;y=y%360000;z=z%360000;
    if load64(n+88)==x && load64(n+96)==y && load64(n+104)==z {return 1;}
    en_vec(n+88,x,y,z);return en_pose_edit(e,n);
}
fn engine_scale(e,id,scale) {
    let n=en_node(e,id);if !n || scale<1 || scale>1000000 {return 0;}
    if load64(n+112)==scale {return 1;}
    store64(n+112,scale);return en_pose_edit(e,n);
}
fn engine_flags(e,id,flags) {
    let n=en_node(e,id);if !n || flags<0 || flags>63 {return 0;}
    let diff=load64(n+56)^flags;if !diff {return 1;}
    store64(n+56,flags);
    if diff&(ENGINE_NO_COLLISION|ENGINE_OVERLAY) {store64(e+17360,0);}
    if diff==ENGINE_NO_COLLISION {return 1;}
    if diff&(ENGINE_NO_CULL|ENGINE_SELECTED|ENGINE_OVERLAY) {store64(n+464,0);}
    if diff&(ENGINE_HIDDEN|ENGINE_NO_CULL) {en_mark(n,2);}
    if diff&(ENGINE_HIDDEN|ENGINE_NO_SHADOW|ENGINE_OVERLAY) {store64(e+7144,1);return en_change(e,1);}
    return en_change(e,2);
}
fn engine_set_material(e,id,material) {
    let n=en_node(e,id);if !n || !load64(n+40) || !en_mat(e,material) {return 0;}
    let old=en_mat(e,load64(n+48));if old==en_mat(e,material) {return 1;}
    let m=en_mat(e,material);
    let passes=engine_pass_packet(e);
    if passes && load64(ep_object(passes,id)+120) &&
       !ep_solid(m,load64(ep_geometry(passes,load64(n+40))+40)) {return 0;}
    let mask=8;
    if load64(m+48)!=load64(old+48) || en_alpha(old)!=en_alpha(m) ||
       (load64(old+8)==0)!=(load64(m+8)==0) || load64(old+80)!=load64(m+80) {
        mask=2;store64(n+464,0);
    }
    if mask==2 {en_reset_budget(e);}
    store64(n+48,material);ep_repaint(e,id);en_change(e,mask);store64(n+232,load64(e+144));
    if en_alpha(old)!=en_alpha(m) || load64(old+80)>0 || load64(m+80)>0 {
        store64(e+464,1);store64(e+7144,1);
    }
    return 1;
}
fn engine_tint(e,id,rgb) {
    let n=en_node(e,id);if !n || !load64(n+40) || rgb< -1 || rgb>0xffffff {return 0;}
    if load64(n+384)==rgb {return 1;}
    store64(n+384,rgb);ep_repaint(e,id);en_change(e,8);store64(n+232,load64(e+144));return 1;
}
fn en_colour(n,m) {if load64(n+384)>=0 {return load64(n+384);}return load64(m);}
fn engine_set_mesh(e,id,mesh) {
    let n=en_node(e,id);if !n || !load64(n+40) || !en_mesh(e,mesh) {return 0;}
    if load64(e+17400) && !ep_compatible(e,id,mesh) {return 0;}
    if load64(n+40)==mesh {return 1;}
    store64(n+40,mesh);en_mark(n,1);en_reset_budget(e);return en_change(e,1);
}

// Asset descriptors. 0 source data, 8 bytes, 16 vertex count
// (or zero for textures), 24/32 texture dimensions. Meshes use 24 for
// three 20-bit box half extents and a common shift, 32 for
// automatic LOD (0 disabled, 1 candidate, 2 generated), dynamic mesh
// (3 resident, 4 pending upload), or 5 programmable geometry. 40 bounding sphere
// (textures use 40/48 for the mip count and total device bytes and
// 56/64 for lazy software colour levels and their allocation size),
// 72 coarse mesh ID, 80 LOD threshold or dynamic revision, 88 use stamp,
// 96 resident and tentative pin bits,
// 104/112 backend handles, 120 inscribed box radius for occlusion.
fn en_asset(e,src,bytes,count,w,h,mips) {
    let offset=112;let base=load64(e+72);let levels=1;let size=bytes;
    if !count {
        offset=128;base=load64(e+88);
        let x=w;let y=h;
        while mips && (x>1 || y>1) {
            x=en_max(1,x/2);y=en_max(1,y/2);
            size=size+x*y*4;levels=levels+1;
        }
    }
    let i=1;let total=load64(e+offset);
    // Two independently deforming patches must never alias, even when
    // both start perfectly flat. Immutable meshes still deduplicate.
    if count && w {i=total+1;}
    while i<=total {
        let a=base+i*128;
        if load64(a+8)==bytes && ((count && load64(a+32)<3) || (!count && load64(a+24)==w && load64(a+40)==levels)) &&
           en_equal(src,load64(a),bytes) {return i;}
        i=i+1;
    }
    let limit=load64(e+136);if count {limit=limit+2*load64(e);}
    let passes=engine_pass_packet(e);
    if i>limit || (passes && count && i>65535) {return 0;}
    let data=en_alloc(bytes);if !data {return 0;}
    en_copy(data,src,bytes);let a=base+i*128;
    en_vec(a,data,bytes,count);store64(a+24,w);store64(a+32,h);
    if !count {store64(a+40,levels);store64(a+48,size);}
    store64(e+offset,i);
    if passes && count {ep_mesh(e,passes,i,data,count,0,0,0,ENGINE_XYZ_NORMAL_UV);}
    return i;
}
fn engine_texture(e,rgba,w,h) {
    if !e || !rgba || w<1 || h<1 || w>4096 || h>4096 {return 0;}
    return en_asset(e,rgba,w*h*4,0,w,h,1);
}
// 96-byte material. +24 is emission or negative diffuse transmission.
// The first six words are scalar properties. +48 points
// to an interned triple of texture descriptors (base, normal, ORM) at +56.
// +80 is a cutout threshold, -1 for blended texture alpha or 0 to ignore.
// +88 encodes the U/V wrap modes. UVs are shared by all three samplers.
fn en_wrap_uv(x,mode) {
    if mode==ENGINE_REPEAT {return (x%1000000+1000000)%1000000;}
    if mode==ENGINE_MIRROR {return 1000000-render__abs(render__abs(x%2000000)-1000000);}
    return render__limit(x,0,1000000);
}
fn en_texel(tex,m,u,v) {
    let mode=load64(m+88);let w=load64(tex+24);let h=load64(tex+32);
    let x=en_min(w-1,en_wrap_uv(u,mode&3)*w/1000000);
    let y=en_min(h-1,en_wrap_uv(v,mode>>2)*h/1000000);
    return load64(tex)+(y*w+x)*4;
}
fn en_alpha(m) {return load64(m+8)<255 || load64(m+80)<0;}
fn en_finish(e,rgb,opacity,texture,emission,gloss,finish,normal,orm,mode,wrap) {
    if !e || rgb<0 || rgb>0xffffff || opacity<0 || opacity>255 ||
       emission< -1000 || emission>16000 || gloss<0 || gloss>1000 ||
       (texture && !en_tex(e,texture)) || (normal && !en_tex(e,normal)) ||
       (orm && !en_tex(e,orm)) {return 0;}
    let i=1;let binding=0;let a=en_tex(e,texture);let b=en_tex(e,normal);let c=en_tex(e,orm);
    while i<=load64(e+120) {
        let m=en_mat(e,i);
        if load64(m+56)==a && load64(m+64)==b && load64(m+72)==c {
            binding=load64(m+48);
            if load64(m)==rgb && load64(m+8)==opacity && load64(m+24)==emission &&
               load64(m+32)==gloss && load64(m+40)==finish && load64(m+80)==mode &&
               load64(m+88)==wrap {return i;}
        }
        i=i+1;
    }
    if i>load64(e+136) {return 0;}
    store64(e+120,i);let m=en_mat(e,i);en_vec(m,rgb,opacity,texture);
    if !binding && (a || b || c) {binding=m+56;}
    en_vec(m+24,emission,gloss,finish);store64(m+48,binding);en_vec(m+56,a,b,c);
    store64(m+80,mode);store64(m+88,wrap);return i;
}
// Opacity is 0..255. Emission blends toward unlit colour at 1000.
// Gloss is one minus perceptual roughness, in thousandths.
fn en_surface(e,rgb,opacity,texture,emission,gloss,finish) {
    if emission<0 {return 0;}
    return en_finish(e,rgb,opacity,texture,emission,gloss,finish,0,0,0,0);
}
fn en_tex_id(e,t) {if !t {return 0;}return (t-load64(e+88))/128;}
fn en_variant(e,m,normal,orm,mode,wrap) {
    return en_finish(e,load64(m),load64(m+8),load64(m+16),load64(m+24),load64(m+32),
                     load64(m+40),normal,orm,mode,wrap);
}
// Create an immutable variant. Normal data is tangent-space +Y. ORM bytes
// multiply ambient occlusion, perceptual roughness and metallic respectively.
fn engine_maps(e,material,normal,orm) {
    let m=en_mat(e,material);if !m || load64(m+40)<0 {return 0;}
    return en_variant(e,m,normal,orm,load64(m+80),load64(m+88));
}
fn engine_cutout(e,material,cutoff) {
    let m=en_mat(e,material);
    if !m || !load64(m+16) || cutoff< -1 || cutoff>255 || (cutoff>0 && load64(m+8)!=255) {return 0;}
    return en_variant(e,m,en_tex_id(e,load64(m+64)),en_tex_id(e,load64(m+72)),cutoff,load64(m+88));
}
fn engine_wrap(e,material,u,v) {
    let m=en_mat(e,material);if !m || u<0 || u>2 || v<0 || v>2 {return 0;}
    return en_variant(e,m,en_tex_id(e,load64(m+64)),en_tex_id(e,load64(m+72)),load64(m+80),u+v*4);
}
fn engine_surface(e,rgb,opacity,texture,emission,gloss) {
    return en_surface(e,rgb,opacity,texture,emission,gloss,0);
}
// Perceptual roughness, metallic and clear coat are in thousandths.
// An emissive value above 1000 supplies HDR radiance.
fn engine_pbr(e,rgb,metal,roughness,coat,emission,texture) {
    if metal<0 || metal>1000 || coat<0 || coat>1000 || roughness<0 || roughness>1000 {return 0;}
    return en_surface(e,rgb,255,texture,emission,1000-roughness,metal+(coat<<16));
}
// Thin diffuse sheets (linen, paper, foliage) scatter some of the sun
// through the reverse side. They still block the direct beam and retain
// their cutout masks. Emission and transmission share one instance lane.
fn engine_translucency(e,material,amount) {
    let m=en_mat(e,material);
    if !m || amount<0 || amount>1000 || load64(m+24)>0 || load64(m+40)<0 {return 0;}
    return en_finish(e,load64(m),load64(m+8),load64(m+16),-amount,load64(m+32),load64(m+40),
        en_tex_id(e,load64(m+64)),en_tex_id(e,load64(m+72)),load64(m+80),load64(m+88));
}
// Stretch the specular lobe along U (positive) or V (negative) in
// thousandths. Keep the principal roughness product constant. A zero
// stretch recovers the original isotropic material, including its maps.
fn engine_brush(e,material,stretch) {
    let m=en_mat(e,material);
    if !m || load64(m+40)<0 || stretch< -1000 || stretch>1000 {return 0;}
    let code=stretch;if stretch<0 {code=1000-stretch;}
    let finish=(load64(m+40)&0xffffffff)+(code<<32);
    return en_finish(e,load64(m),load64(m+8),load64(m+16),load64(m+24),load64(m+32),finish,
                     en_tex_id(e,load64(m+64)),en_tex_id(e,load64(m+72)),load64(m+80),load64(m+88));
}
// A negative finish marks a transmissive dielectric. Thickness in mm
// sets the optical path at normal incidence. IOR is in thousandths.
fn engine_glass(e,rgb,ior,roughness,thickness) {
    if ior<1000 || ior>3000 || roughness<0 || roughness>1000 || thickness<1 || thickness>65535 {return 0;}
    return en_surface(e,rgb,92,0,0,1000-roughness,-(thickness+(ior<<16)));
}
fn engine_material(e,rgb) {return engine_surface(e,rgb,255,0,0,180);}
// 32 byte triangle-list vertices. Matches the first eight binary32 values of
// render_packed_vertex. Positions are metres on the wire, all inputs below
// are in thousandths, including normals and UVs.
fn engine_vertex(buf,i,x,y,z,nx,ny,nz,u,v) {
    let p=buf+i*32;
    render_float(p,x,1000);render_float(p+4,y,1000);render_float(p+8,z,1000);
    render_float(p+12,nx,1000);render_float(p+16,ny,1000);render_float(p+20,nz,1000);
    render_float(p+24,u,1000);render_float(p+28,v,1000);return i+1;
}
fn en_measure_mesh(e,vertices,count) {
    if !e || !vertices || count<3 || count>3145728 || count%3 {return 0;}
    let box=e+7168;let k=0;
    while k<24 {store64(box+k,100000000);store64(box+k+24,-100000000);k=k+8;}
    let i=0;
    while i<count {
        let p=vertices+i*32;k=0;
        while k<32 {
            // Reject nonfinite or extreme components before fixed conversion.
            let exp=(load8(p+k+3)&127)*2+(load8(p+k+2)>>7);
            if exp>143 || (k>=12 && exp>137) {return 0;}
            if k<12 {
                let x=render_load_f32(p+k,1000);if !en_coord(x) {return 0;}
                store64(box+k*2,en_min(x,load64(box+k*2)));
                store64(box+k*2+24,en_max(x,load64(box+k*2+24)));
            }
            k=k+4;
        }
        i=i+1;
    }
    return box;
}
fn en_bound_mesh(m,box) {
    let sum=0;let k=0;
    while k<24 {
        let centre=(load64(box+k)+load64(box+k+24))/2;
        store64(m+40+k,centre);
        let r=load64(box+k+24)-centre+2;sum=sum+r*r;k=k+8;
    }
    store64(m+64,fixed3_root(sum)+2);
    // Keep tight bounds for long, flat surfaces. Their bounding spheres
    // would needlessly extend a room's light volume through its walls.
    let shift=0;
    while load64(m+64)>(1048575<<shift) {shift=shift+1;}
    let extents=shift<<60;k=0;
    while k<3 {
        let half=load64(box+24+k*8)-load64(m+40+k*8)+2;
        extents=extents|(((half+(1<<shift)-1)>>shift)<<(20*k));k=k+1;
    }
    store64(m+24,extents);return 1;
}
fn en_new_mesh(e,vertices,count,dynamic) {
    let box=en_measure_mesh(e,vertices,count);if !box {return 0;}
    let old=load64(e+112);let id=en_asset(e,vertices,count*32,count,dynamic,0,0);
    if id<=old {return id;}
    let m=en_mesh(e,id);en_bound_mesh(m,box);
    if dynamic {store64(m+32,3);}
    else if count>=12288 && count<=786432 {store64(m+32,1);}
    return id;
}
fn engine_mesh(e,vertices,count) {return en_new_mesh(e,vertices,count,0);}
fn engine_dynamic_mesh(e,vertices,count) {return en_new_mesh(e,vertices,count,1);}
// Fixed topology. Validate before mutating, skip identical uploads, and
// refit every instance (including hidden ones) on the next scene update.
fn engine_update_mesh(e,id,vertices,count) {
    let m=en_mesh(e,id);
    if !m || (load64(m+32)!=3 && load64(m+32)!=4) || count!=load64(m+16) || !vertices {return 0;}
    if en_equal(load64(m),vertices,count*32) {return 1;}
    let box=en_measure_mesh(e,vertices,count);if !box {return 0;}
    if load64(e+7136) {en_vol_before_mesh_edit(e,m);}
    en_copy(load64(m),vertices,count*32);en_bound_mesh(m,box);store64(m+32,4);
    // Dynamic meshes have no LOD link. Use its threshold word for a
    // geometry revision independent of the raster upload flag.
    store64(m+80,load64(m+80)+1);
    let passes=engine_pass_packet(e);if passes {store64(ep_geometry(passes,id)+48,1);}
    let i=1;let root=load64(e+64);
    while i<=load64(e) {
        let n=root+i*en_node_bytes;
        if load64(n)>0 && load64(n+40)==id {en_mark(n,1);}
        i=i+1;
    }
    return en_change(e,1);
}
fn engine_packed_mesh(e,data,count) {
    if !e || !data || count<3 || count%3 || count>3145728 {return 0;}
    let v=en_alloc(count*32);if !v {return 0;}
    let i=0;while i<count {en_copy(v+i*32,data+i*36,32);i=i+1;}
    let id=engine_mesh(e,v,count);en_release(v,count*32);return id;
}
fn engine_lod(e,mesh,coarse,under_pixels) {
    let m=en_mesh(e,mesh);let c=en_mesh(e,coarse);
    if !m || load64(m+32)>=3 || (coarse && (!c || load64(c+32)>=3 || load64(c+16)>=load64(m+16) ||
       under_pixels<1 || under_pixels>16384)) {return 0;}
    if coarse {
        // Bounds used before LOD selection must also contain the proxy.
        let dx=load64(m+40)-load64(c+40);let dy=load64(m+48)-load64(c+48);
        let dz=load64(m+56)-load64(c+56);
        if fixed3_root(dx*dx+dy*dy+dz*dz)+load64(c+64)>load64(m+64) {return 0;}
    }
    // An existing light grid also selects primitive LOD. Without a pose
    // change en_world can return before scheduling a grid update.
    if load64(e+7136) && load64(m+120) {store64(e+7144,1);}
    // An explicit choice (including unlinking) overrides generation.
    store64(m+32,0);store64(m+72,coarse);store64(m+80,under_pixels);return en_reproject(e,1);
}
