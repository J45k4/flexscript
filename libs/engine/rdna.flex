// The HSA path is optional. Only probe a kernel bundle explicitly supplied
// by the host. Never search the current working directory for device code.
import "../render/rdna.flex";
import "../../lib/platform/desktop.flex";
import "software.flex";

global en_hsa_users=0;
global en_hsa_owned=0;

// A preview and several cancellable stills can share the same HSA
// runtime. Leave a runtime opened by the application in its ownership.
fn en_hsa_acquire() {
    if !platform_hsa(platform_os()) {return 0;}
    let fresh=!hsa_is_open;
    if !hsa_open() {return 0;}
    if fresh {en_hsa_owned=1;}
    en_hsa_users=en_hsa_users+1;return 1;
}
fn en_hsa_release() {
    en_hsa_users=en_hsa_users-1;
    if !en_hsa_users && en_hsa_owned {hsa_close();en_hsa_owned=0;}
    return 0;
}
fn en_rdna_open(e,dir) {
    if !dir || !load8(dir) {return 0;}
    if !en_hsa_acquire() {return 0;}
    let d=rdna_create(dir,RDNA_PREVIEW);let world=0;
    if d {world=scene_new(load64(e),load64(e),5);}
    if !d || !world {
        if d {rdna_destroy(d);}return en_hsa_release();
    }
    store64(e+40,d);store64(e+10400,world);store64(e+24,ENGINE_RDNA);return 1;
}
fn en_rdna_drop(a) {
    if load64(a+104) {
        if load64(a+16) {
            let mesh=load64(a+104);
            hsa_free(load64(mesh+8));hsa_free(load64(mesh+16));en_release(mesh,96);
        }else {hsa_free(load64(a+104));}
        store64(a+104,0);store64(a+112,0);
    }
    return 1;
}
fn en_rdna_close(e) {
    let table=0;
    while table<2 {
        let i=1;
        while i<=load64(e+112+table*16) {
            en_rdna_drop(load64(e+72+table*16)+i*128);i=i+1;
        }
        table=table+1;
    }
    scene_drop(load64(e+10400));rdna_destroy(load64(e+40));store64(e+40,0);store64(e+10400,0);
    en_hsa_release();
    return 1;
}
fn en_hsa_data(p,bytes) {
    let d=hsa_alloc_gpu(bytes);if !d {return 0;}
    if hsa_upload(d,p,bytes) {hsa_free(d);return 0;}return d;
}
// A raster instance consumes the original triangle order, independent of
// the optional path-tracing BVH. Both arrays are shared across instances.
fn en_rdna_triangles(a,tri,attrs) {
    let i=0;
    while i<load64(a+16) {
        let vertex=load64(a)+i*32;let face=i/3;let corner=i%3;let k=0;
        while k<3 {
            let x=render_load_f32(vertex+k*4,65536);
            if x< -268435456 || x>=268435456 {return 0;}
            store64(tri+face*80+corner*24+k*8,x);
            store64(attrs+face*128+corner*24+k*8,render_load_f32(vertex+12+k*4,65536));k=k+1;
        }
        let uv=attrs+face*128+72+corner*16;
        store64(uv,render_load_f32(vertex+24,65536));store64(uv+8,render_load_f32(vertex+28,65536));
        i=i+1;
    }
    return 1;
}
fn en_rdna_mesh(a) {
    let count=load64(a+16)/3;if count>65535 {return 0;}
    let mem=en_alloc(count*208);if !mem {return 0;}
    let attr=mem+count*80;let ok=en_rdna_triangles(a,mem,attr);
    let leaves=0;if ok {leaves=mesh_leaves(mem,count);}
    if leaves {
        let m=en_alloc(96);
        if m {
            store64(a+104,m);store64(a+112,en_rdna_storage(a,0));
            store64(m+80,count);store64(m+8,en_hsa_data(leaves,count*64));
            store64(m+16,en_hsa_data(attr,count*128));
            if !load64(m+8) || !load64(m+16) {en_rdna_drop(a);}
        }
        en_release(leaves,count*64);
    }
    en_release(mem,count*208);return load64(a+104);
}
fn en_rdna_rgb(rgb) {
    return sc_rgb(comp_srgb8_linear(rgb>>16),comp_srgb8_linear((rgb>>8)&255),comp_srgb8_linear(rgb&255));
}
fn en_rdna_texture(t,environment) {
    let count=load64(t+8)/4;if environment {count=512*256;}
    let data=en_alloc(count*8);if !data {return 0;}
    let i=0;
    while i<count {
        let p=load64(t)+i*4;let c=0;let k=0;
        while k<3 {
            let v=load8(p+k);let linear=0;
            if environment {linear=en_min(65535,v*v*131072/65025);}
            else {linear=comp_srgb8_linear(v);}
            c=c|(linear<<(16*k));k=k+1;
        }
        store64(data+i*8,c);i=i+1;
    }
    store64(t+104,en_hsa_data(data,count*8));
    if load64(t+104) {store64(t+112,en_rdna_storage(t,environment));}
    en_release(data,count*8);return load64(t+104);
}
fn en_rdna_camera(w,v) {
    if render_view_proj(v)!=0 {return 0;}
    let k=0;
    while k<24 {
        let mm=en_eye(v,k);if render__abs(mm)>4000000 {return 0;}
        store64(w+k,mm*65536/1000);k=k+8;
    }
    k=0;
    while k<72 {store64(w+24+k,load64(v+136+k)*65536/1000000);k=k+8;}
    en_vec(w+96,render_view_focal(v)*65536/2000000,render_view_distance(v)*65536/1000,0);
    return 1;
}
// The preview kernel has one perspective view, a fixed near plane and
// repeat-only base colour textures. Request another device when the shared
// scene needs features the preview cannot preserve.
fn en_rdna_capable(e) {
    if load64(e+6936) || load64(e+7040) || load64(e+7080) {return 0;}
    let packet=engine_packet(e);let count=load64(packet+144);let i=0;
    let v=e+1024;
    if render_view_proj(v)!=0 || (!load64(e+6904) && (load64(e+168)&(ENGINE_SHADOW|ENGINE_POST|ENGINE_DEPTH))) ||
       load64(e+232)!=1000 || load64(packet+232) || load64(e+6896)>0 ||
       (load64(packet+168) && (load64(e+6864) || en_sky(e))) {return 0;}
    while i<count {
        let n=load64(load64(e+416)+i*8);let m=en_mat(e,load64(n+48));
        if (load64(n+56)&(ENGINE_OVERLAY|ENGINE_SELECTED)) || load64(m+64) || load64(m+72) ||
           load64(m+80) || load64(m+24)<0 || load64(m+40)>=65536 || (load64(m+8)!=255 && load64(m+40)>=0) ||
           (load64(m+56) && (load64(m+88)!=5 || load64(m+56)==load64(packet+168))) {return 0;}
        let a=en_mesh(e,load64(n+328));let r=load64(n+264);let depth=load64(n+336);
        if load64(a+16)>196605 || r>4000000 || depth-r<en_near(v) || depth+r>en_far(v) {return 0;}
        let k=0;while k<24 {if render__abs(load64(n+128+k))>4000000 {return 0;}k=k+8;}
        i=i+1;
    }
    return engine_stat(e,ENGINE_TRIANGLES)<=16777216;
}
fn en_rdna_energy(rgb) {
    return sc_rgb((rgb>>16)*4096/255,((rgb>>8)&255)*4096/255,(rgb&255)*4096/255);
}
fn en_rdna_lights(e,w) {
    if load64(e+288) && !scene_sun(w,load64(e+256),load64(e+264),load64(e+272),
        en_rdna_energy(load64(e+304)),load64(e+288)*4096/1000,800) {return 0;}
    let mask=load64(e+296);let i=0;
    while i<4 {
        if mask&(1<<i) {
            let p=e+7680+i*56;let x=load64(p);let y=load64(p+8);let z=load64(p+16);
            let range=load64(p+24);let radius=load64(p+40);
            if sc_abs(x)>4000000 || sc_abs(y)>4000000 || sc_abs(z)>4000000 || range>4000000 {return 0;}
            // The preview uses inverse square attenuation. Match the shared
            // finite-range light at half range (t = 1/4).
            let power=load64(p+48)*4096*225/1000*range/1000*range/496000;
            if power>2147483647 {return 0;}
            if !scene_bulb(w,x*65536/1000,y*65536/1000,z*65536/1000,en_rdna_energy(load64(p+32)),
                           power,radius*65536/1000) {return 0;}
        }
        i=i+1;
    }
    return 1;
}
// Mesh leaves and attributes are independent page-aligned HSA allocations.
// Only the unfiltered 512 x 256 base of the environment atlas is uploaded.
fn en_rdna_storage(a,environment) {
    let n=load64(a+16)/3;
    if n {return ((n*64+4095)& -4096)+((n*128+4095)& -4096);}
    if environment {return 512*256*8;}
    return (load64(a+8)*2+4095)& -4096;
}
fn en_rdna_growth(slot,bytes) {
    if bytes<=load64(slot+8) {return 0;}
    return raster__capacity(bytes)-load64(slot+8);
}
fn en_rdna_budget(e,c,w) {
    let p=engine_packet(e);let n=engine_stat(e,ENGINE_TRIANGLES);let count=load64(p+144);
    let area=engine_width(e)*engine_height(e);let bins=raster_bins(engine_width(e),engine_height(e));
    let frame=688+96+count*352+load64(w+256)*80+((n+31)>>5)*8;
    let fixed=raster_device_bytes(c)+en_rdna_growth(c+16,frame)+en_rdna_growth(c+32,(n+64)*96)+
        en_rdna_growth(c+48,(bins+1)*16)+en_rdna_growth(c+64,4)+en_rdna_growth(c+80,area*8);
    if load64(p+176) {fixed=fixed+en_rdna_growth(c+512,area*24);}
    let serial=load64(e+160);let table=0;let assets=0;let cold=0;
    while table<2 {
        let i=1;
        while i<=load64(e+112+table*16) {
            let a=load64(e+72+table*16)+i*128;
            if load64(a+88)==serial {
                // Converted triangle leaves encode vertex positions. Rebuild
                // only the edited mesh, once it becomes visible again.
                if !table && load64(a+32)==4 {en_rdna_drop(a);store64(a+32,3);}
                assets=assets+en_rdna_storage(a,a==load64(p+168));
                if load64(a+104) {en_inc(e,ENGINE_CACHE_HITS,1);}
            }else {cold=cold+load64(a+112);}
            i=i+1;
        }
        table=table+1;
    }
    let limit=load64(e+344);
    if limit && fixed+assets>limit {return 0;}
    table=0;
    while table<2 {
        let i=1;
        while i<=load64(e+112+table*16) {
            let a=load64(e+72+table*16)+i*128;let age=serial-load64(a+88);
            if age && load64(a+104) && (age>load64(e+352) || (limit && fixed+assets+cold>limit)) {
                cold=cold-load64(a+112);en_rdna_drop(a);en_inc(e,ENGINE_RETIRED,1);
            }
            i=i+1;
        }
        table=table+1;
    }
    // Clipped triangles and bin references can grow after the first GPU
    // dispatch. Enforce the remaining budget there as well as at preflight.
    if limit {limit=limit-assets-cold;}
    en_stat(e,ENGINE_RESIDENT_BYTES,assets+cold);
    return raster_device_limit(c,limit);
}
fn en_rdna_upload(e,t,environment) {
    if !load64(t+104) {
        if !en_rdna_texture(t,environment) {return 0;}
        let bytes=load64(t+8)*2;if environment {bytes=512*256*8;}
        en_inc(e,ENGINE_TEXTURE_BYTES,bytes);
    }
    return load64(t+104);
}
fn en_rdna_draw(e) {
    if !en_rdna_capable(e) || !en_pixels(e) {return 0;}
    let w=scene_reset(load64(e+10400));let packet=engine_packet(e);
    let c=load64(load64(e+40)+8);
    if !en_rdna_camera(w,e+1024) || !en_rdna_lights(e,w) || !en_rdna_budget(e,c,w) {return 0;}
    if load64(e+6888)==load64(e+144) {
        let resident=engine_stat(e,ENGINE_RESIDENT_BYTES)+raster_device_bytes(c);
        en_stat(e,ENGINE_RESIDENT_BYTES,resident);en_stat(e,ENGINE_GPU_BYTES,resident);
        return en_reuse_image(e);
    }
    let env=load64(packet+168);
    scene_environment(w,0,en_rdna_rgb(load64(e+224)));
    if env && load64(packet+144) {
        if !en_rdna_upload(e,env,1) {return 0;}
        en_vec(w+336,load64(env+104),512,256);scene_environment(w,0,sc_rgb(4096,4096,4096));
    }
    let i=0;
    while i<load64(packet+144) {
        let n=load64(load64(e+416)+i*8);let a=en_mesh(e,load64(n+328));let m=en_mat(e,load64(n+48));
        if !load64(a+104) {
            if !en_rdna_mesh(a) {return 0;}
            en_inc(e,ENGINE_GEOMETRY_BYTES,load64(a+16)*64);
        }
        let metal=load64(m+40)&65535;if load64(m+40)<0 {metal=0;}
        let id=scene_material(w,en_rdna_rgb(en_colour(n,m)),metal*4096/1000,(1000-load64(m+32))*4096/1000,load64(m+24)*4096/1000);
        if !id {return 0;}
        if load64(m+40)<0 {scene_glass(w,id,4096,((-load64(m+40))>>16)*4096/1000);}
        let tex=en_tex(e,load64(m+16));
        if tex && (!en_rdna_upload(e,tex,0) || !scene_texture(w,id,load64(tex+104),load64(tex+24),load64(tex+32))) {return 0;}
        let o=scene_instance(w,load64(a+104),id,load64(n+128)*65536/1000,load64(n+136)*65536/1000,
                             load64(n+144)*65536/1000,load64(n+224)*65536/1000);
        if !o || !scene_id(o,load64(n)&65535) {return 0;}
        let k=0;while k<72 {store64(o+64+k,load64(n+152+k)*65536/1000000);k=k+8;}
        i=i+1;
    }
    if !rdna_draw(load64(e+40),w,engine_width(e),engine_height(e),load64(e+368),0) {return 0;}
    let size=raster_upload_bytes(c);let bytes=engine_stat(e,ENGINE_RESIDENT_BYTES)+raster_device_bytes(c);
    en_stat(e,ENGINE_RESIDENT_BYTES,bytes);en_stat(e,ENGINE_GPU_BYTES,bytes);
    en_stat(e,ENGINE_INSTANCE_BYTES,size);
    en_stat(e,ENGINE_UPLOAD_BYTES,engine_stat(e,ENGINE_GEOMETRY_BYTES)+engine_stat(e,ENGINE_TEXTURE_BYTES)+size);
    store64(e+6888,load64(e+144));
    en_stat(e,ENGINE_BATCHES,1);en_stat(e,ENGINE_DRAW_CALLS,1);return 1;
}
