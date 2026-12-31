// Prefer hardware ray traversal for compatible stills. The HSA renderer
// also handles transmissive materials and works independently of Vulkan.
// Both keep the interactive device alive and ship their own device code.
import "ray-common.flex";
import "rdna.flex";
import "film-compiled.flex";
import "../image/png-inflate.flex";

// The first 1024 bytes are a path context. One HSA allocation contains
// all scene bindings and a bounded tile, and is released after resolving.
// 1024 raw kernel data, 1032 arena, 1040 byte limit, 1048 allocation cursor,
// 1056 world, 1064 mesh table, 1072 texture table, 1080 descriptors,
// 1088 device descriptors, 1096 active node count, 1104 tile width/height,
// 1120 CPU staging bytes, 1128 allocated bytes, 1136 prior device bytes,
// 1144 bytes of geometry, textures, triangles, 1168 CPU tile, 1176 size,
// 1184 staged exposure, size, start, setup time, transforms, bounds,
// 1232 tile count, completed tile samples, bounces, samples, dx, dy,
// 1312 transferred bytes (geometry, textures, uniforms),
// 1336 end of loaded module records.
// 1536 three 256-entry colour tables, 7680 mesh, texture and material data.
fn en_program_unpack(data,n,packed,bytes) {
    let table=data+n;
    let alphabet="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let i=0;while i<64 {store8(table+load8(alphabet+i),i);i=i+1;}
    let raw=en_alloc(bytes);
    if raw {
        i=0;let j=0;
        while i<n {
            let v=(load8(table+load8(data+i))<<18)|(load8(table+load8(data+i+1))<<12)|
                  (load8(table+load8(data+i+2))<<6)|load8(table+load8(data+i+3));
            store8(data+j,v>>16);store8(data+j+1,v>>8);store8(data+j+2,v);
            i=i+4;j=j+3;
        }
        if !im_png_inflate(0,data,packed,raw,bytes) {
            en_release(raw,bytes);raw=0;
        }
    }
    en_release(data,n+256);return raw;
}
fn en_film_unpack() {
    let n=(en_film_packed_bytes+2)/3*4;let data=en_alloc(n+256);
    if !data {return 0;}
    if en_film_encoded(data)!=n {en_release(data,n+256);return 0;}
    return en_program_unpack(data,n,en_film_packed_bytes,en_film_raw_bytes);
}
fn en_film_load(c) {
    let raw=en_film_unpack();if !raw {return 0;}
    store64(c+1024,raw);let p=raw;let end=p+en_film_raw_bytes;
    let count=0;
    while p+16<=end {
        let slot=load64(p);let length=load64(p+8);p=p+16;
        if !en_film_module_name(slot) || load64(c+slot) || length<64 || length>end-p {return 0;}
        let mod=hsa_load_hsaco(p,length);if !mod {return 0;}
        store64(c+slot,mod);p=p+((length+7)& -8);
        store64(c+1336,p);count=count+1;
    }
    return p==end && count==en_film_module_count;
}
fn en_film_close(c) {
    if !c {return 0;}
    hsa_wait();
    let raw=load64(c+1024);
    if raw {
        let p=raw;let end=load64(c+1336);
        while p+16<=end {
            let slot=load64(p);let length=load64(p+8);p=p+16;
            hsa_unload_module(load64(c+slot));p=p+((length+7)& -8);
        }
        en_release(raw,en_film_raw_bytes);
    }
    hsa_free(load64(c+1032));
    if load64(c+1056) {scene_drop(load64(c+1056));}
    en_release(load64(c+1168),load64(c+1176));
    en_release(load64(c+1184),load64(c+1192));
    en_release(c,load64(c+1120));return en_hsa_release();
}
fn en_film_cancel(e) {
    let c=load64(e+8064);store64(e+8064,0);
    if load64(e+17248) {store64(e+17248,0);return en_ray_film_close(c);}
    return en_film_close(c);
}
fn en_film_take(c,bytes) {
    let pos=load64(c+1048);let next=pos+((bytes+63)& -64);
    if bytes<=0 || next>load64(c+1040) {return 0;}
    store64(c+1048,next);return load64(c+1032)+pos;
}
fn en_film_data(c,src,bytes) {
    let p=en_film_take(c,bytes);
    if !p || hsa_upload(p,src,bytes) {return 0;}return p;
}
fn en_film_tex_slot(e,c,t,linear) {return load64(c+1072)+en_tex_id(e,t)*24+linear*8;}
fn en_film_sky_level(e) {
    if !en_sky(e) {return 0;}
    return (load64(e+6872)*7+500)/1000;
}
fn en_film_sky_pixels(e) {return 512*256*(1+(en_film_sky_level(e)>0));}
fn en_film_mark(e,c,t,linear) {
    if !t {return 0;}
    let slot=en_film_tex_slot(e,c,t,linear);
    if !load64(slot) {
        let bytes=load64(t+8)*2;if linear==2 {bytes=en_film_sky_pixels(e)*8;}
        store64(c+1152,load64(c+1152)+((bytes+63)& -64));store64(slot,-1);
    }
    return 1;
}
fn en_film_staging(e,descriptors) {
    let bytes=7680+(load64(e+112)+1)*128+(load64(e+128)+1)*24+descriptors*640;
    let c=en_alloc(bytes);if !c {return 0;}
    let meshes=c+7680;let textures=meshes+(load64(e+112)+1)*128;
    en_vec(c+1064,meshes,textures,textures+(load64(e+128)+1)*24);
    store64(c+1120,bytes);store64(c+1136,engine_stat(e,ENGINE_RESIDENT_BYTES));
    return c;
}
fn en_film_scan(e,c) {
    let root=load64(e+64);let n=load64(root+16);let count=0;
    // Sample recommendations are read-only, even before the first
    // render. Read live flags and defer stale bounds to the actual shot.
    let ready=!load64(root+120);let studio=0;
    while n {
        let active=!(load64(n+56)&ENGINE_HIDDEN);
        if active && load64(n+40) {
            if load64(n+56)&(ENGINE_OVERLAY|ENGINE_SELECTED) {return 0;}
            let m=en_mat(e,load64(n+48));let a=en_mesh(e,load64(n+40));
            let slot=load64(c+1064)+load64(n+40)*128;let faces=load64(a+16)/3;
            if faces>65535 {return 0;}
            if ready {
                if load64(n+264)>4000000 {return 0;}
                let k=0;
                while k<24 {
                    if render__abs(load64(n+128+k))>4000000 {return 0;}
                    k=k+8;
                }
            }
            if en_studio_surface(m) {studio=1;}
            if !load64(slot+80) {
                store64(slot+80,faces);store64(c+1144,load64(c+1144)+faces*256);
            }
            if !load64(slot+96) && (load64(m+64) || load64(m+40)>0xffffffff) {
                store64(slot+96,1);store64(c+1144,load64(c+1144)+((faces*144+63)& -64));
            }
            en_film_mark(e,c,load64(m+56),0);en_film_mark(e,c,load64(m+64),1);
            en_film_mark(e,c,load64(m+72),1);
            store64(c+1160,load64(c+1160)+faces);count=count+1;
        }
        if active && load64(n+16) {n=load64(n+16);}else {n=en_after(n,root);}
    }
    if studio && load64(e+6904) && !load64(e+6912) {store64(c+1152,load64(c+1152)+1048576);}
    en_film_mark(e,c,load64(engine_packet(e)+168),2);
    store64(c+1096,count);return count>0;
}
fn en_film_extra(e,src,attr,extra) {
    if !en_sw_tangent(e,src) || !load64(e+11248) {return 0;}
    let t=e+11200;let b=t+24;let cross=b+56;
    fixed3_cross(cross,t,b);
    let hand=65536;
    if en_dot(cross,load64(attr),load64(attr+8),load64(attr+16))<0 {hand= -hand;}
    let i=0;
    while i<3 {
        let p=extra+48+i*32;
        en_vec(p,load64(t)*65536/1000000,load64(t+8)*65536/1000000,load64(t+16)*65536/1000000);
        store64(p+24,hand);i=i+1;
    }
    return 1;
}
fn en_film_mesh(e,c,a,slot) {
    let n=load64(slot+80);let extra=load64(slot+96)*144;
    let bytes=n*(208+extra);let src=en_alloc(bytes);if !src {return 0;}
    let attr=src+n*80;let ok=en_rdna_triangles(a,src,attr);let i=0;
    while ok && i<n {
        store64(src+80*i+72,1);let word=1;
        if extra {
            en_film_extra(e,load64(a)+i*96,attr+i*128,attr+n*128+i*144);
            word=word|((128*n+i*16)<<16);
        }
        store64(attr+128*i+120,word);i=i+1;
    }
    let tree=0;if ok {tree=mesh_build(src,n);}
    if tree {
        let packed=path_pack_mesh(tree);let leaves=mesh_leaves(src,n);
        if packed && leaves {
            store64(slot,en_film_data(c,packed,load64(packed)));
            store64(slot+8,en_film_data(c,leaves,n*64));
            store64(slot+16,en_film_data(c,attr,n*(128+extra)));
            store64(c+1312,load64(c+1312)+load64(packed)+n*(192+extra));
        }
        if packed {en_release(packed,load64(packed));}
        en_release(leaves,n*64);en_release(tree,mesh_bytes(tree)+16*n);
    }
    en_release(src,bytes);
    if !load64(slot) || !load64(slot+8) || !load64(slot+16) {return 0;}
    let packed=load64(a+24);let k=0;
    while k<3 {
        let extent=((packed>>(20*k))&1048575)<<(packed>>60&15);
        store64(slot+24+k*8,load64(a+40+k*8)*65536/1000);
        store64(slot+48+k*8,extent*65536/1000+2);k=k+1;
    }
    store64(slot+72,1);return 1;
}
fn en_film_texture(e,c,t,mode) {
    let slot=en_film_tex_slot(e,c,t,mode);if load64(slot)>0 {return load64(slot);}
    let n=load64(t+8)/4;if mode==2 {n=en_film_sky_pixels(e);}
    let data=en_alloc(n*8);if !data {return 0;}
    let i=0;let table=c+1536+mode*2048;
    while i<n {
        let p=load64(t)+i*4;
        let r=load64(table+8*load8(p));let g=load64(table+8*load8(p+1));let b=load64(table+8*load8(p+2));
        let alpha=(load8(p+3)*4096+127)/255;if mode==2 {alpha=0;}
        store64(data+i*8,r|(g<<16)|(b<<32)|(alpha<<48));i=i+1;
    }
    let gpu=en_film_data(c,data,n*8);en_release(data,n*8);
    store64(c+1320,load64(c+1320)+n*8);
    store64(slot,gpu);return gpu;
}
fn en_film_wrap(mode) {
    if mode==ENGINE_REPEAT {return 10497;}
    if mode==ENGINE_MIRROR {return 33648;}
    return 33071;
}
fn en_film_map(e,c,d,t,wrap,linear) {
    if !t {return 1;}
    let gpu=en_film_texture(e,c,t,linear);if !gpu {return 0;}
    en_vec(d,gpu,load64(t+24),load64(t+32));
    store64(d+24,en_film_wrap(wrap&3)|(en_film_wrap(wrap>>2)<<16)|(9729<<32));
    store64(d+32,4096);store64(d+48,65536);store64(d+80,65536);
    return 1;
}
fn en_film_material(e,c,w,n) {
    let m=en_mat(e,load64(n+48));let finish=load64(m+40);let metal=finish&65535;
    if finish<0 {metal=0;}
    let emit=load64(m+24);
    let id=scene_material(w,en_rdna_rgb(en_colour(n,m)),metal*4096/1000,
        (1000-load64(m+32))*4096/1000,en_max(0,emit)*4096/1000);
    if !id {return 0;}
    let mat=load64(w+568)+id*96;
    if finish<0 {scene_glass(w,id,4096,((-finish)>>16)*4096/1000);finish=0;}
    // Retained materials always use the general map descriptor. Its
    // pattern words are free for thin transmission, coat and brush.
    store64(mat+48,en_max(0,-emit)*4096/1000);
    store64(mat+56,(((finish>>16)&65535)*4096/1000)|((finish>>32)<<16));
    let offset=(id-1)*640;let d=load64(c+1080)+offset;let mode=load64(m+80);
    let flags=0;
    if mode>0 {flags=1;}else if mode<0 {flags=2;}else if load64(m+8)<255 {flags=2|8;}
    if load64(m+40)<0 {flags=0;}
    let packet=engine_packet(e);
    if load64(n)==load64(packet+240) && !en_alpha(m) && load64(n+184)>999990 {
        let y=load64(n+136)+load64(n+224)*load64(packet+248)/1000;
        if en_coord(y) && en_eye(e+1024,8)>y {
            flags=flags|((load64(packet+232)*4096/1000)<<16);
            store64(d+56,y*65536/1000);
        }
    }
    en_vec(mat+64,load64(c+1088)+offset,-1,flags);
    store64(d+32,(load64(m+8)*4096+127)/255);store64(d+40,(mode*4096+127)/255);
    let wrap=load64(m+88);
    if !en_film_map(e,c,d+64,load64(m+56),wrap,0) ||
       !en_film_map(e,c,d+160,load64(m+72),wrap,1) ||
       !en_film_map(e,c,d+256,load64(m+64),wrap,1) {return 0;}
    en_copy(d+352,d+160,96);return id;
}
fn en_film_lights(e,c,w,softness) {
    let sun=load64(e+288);
    if sun {
        if !softness {softness=en_sun_radius(e);}
        if !scene_sun(w,load64(e+256),load64(e+264),load64(e+272),en_rdna_energy(load64(e+304)),
                      sun*4096/1000,softness*65536/1000) {return 0;}
        if load64(e+7040) {
            store64(c+848,1);store64(w+952,load64(e+7040)*65536/1000);
            store64(w+960,load64(e+7048)*65536/1000);
        }
    }
    let i=0;
    while i<4 {
        if load64(e+296)&(1<<i) {
            let slot=e+7680+56*i;let range=load64(slot+24);
            let light=scene_bulb(w,load64(slot)*65536/1000,load64(slot+8)*65536/1000,
                load64(slot+16)*65536/1000,en_rdna_energy(load64(slot+32)),
                load64(slot+48)*4096/1000,load64(slot+40)*65536/1000);
            if !light || range>4000000 {return 0;}
            store64(light+64,range*65536/1000);
            if load64(e+6936)&(1<<i) {
                let b=e+5248+32*i;let tmp=e+7168;let k=0;
                while k<2 {
                    let axis=b+k*16;let half=render_load_f32(axis+12,65536);let j=0;
                    while j<3 {
                        store64(tmp+k*24+j*8,render_load_f32(axis+j*4,65536)*half/65536);j=j+1;
                    }
                    k=k+1;
                }
                k=0;
                while k<24 {
                    store64(tmp+48+k,load64(e+6944+i*24+k)*65536/1000000);k=k+8;
                }
                store64(light,2);store64(light+56,en_film_data(c,tmp,72));
                if !load64(light+56) {return 0;}
                store64(c+1328,load64(c+1328)+72);
            }
        }
        i=i+1;
    }
    return 1;
}
fn en_film_world(e,c,aperture,focus,softness) {
    let count=load64(c+1096);let w=scene_new(count,count,5);if !w {return 0;}
    store64(c+1056,w);
    if !en_rdna_camera(w,e+1024) || !en_film_lights(e,c,w,softness) {return 0;}
    if !focus {focus=render_view_distance(e+1024);}
    store64(w+104,focus*65536/1000);store64(w+112,aperture*65536/1000);
    en_copy(w+128,w,120);
    store64(w+880,engine_width(e));store64(w+888,engine_height(e));
    store64(w+912,en_near(e+1024)*65536/1000);
    store64(w+920,en_min(8191000,en_far(e+1024))*65536/1000);
    store64(w+928,en_rdna_rgb(load64(e+224)));
    let ambient=load64(e+280)*4096/1000;
    let env=load64(engine_packet(e)+168);
    if env {
        let map=en_film_texture(e,c,env,2);if !map {return 0;}
        en_vec(w+336,map,512,256);
        store64(w+944,load64(e+6864)*65536/360000);
        if en_sky(e) {
            store64(w+928,-1);store64(w+936,load64(e+6880)*4096/1000);
            store64(w+968,en_film_sky_level(e));
        }
    }
    scene_environment(w,0,sc_rgb(ambient,ambient,ambient));
    store64(c+1088,en_film_take(c,count*640));if !load64(c+1088) {return 0;}
    let root=load64(e+64);let n=load64(root+16);
    while n {
        if load64(n+320) && load64(n+40) {
            let a=en_mesh(e,load64(n+40));let slot=load64(c+1064)+load64(n+40)*128;
            if !load64(slot) && !en_film_mesh(e,c,a,slot) {return 0;}
            let id=en_film_material(e,c,w,n);if !id {return 0;}
            let o=scene_instance(w,slot,id,load64(n+128)*65536/1000,load64(n+136)*65536/1000,
                                 load64(n+144)*65536/1000,load64(n+224)*65536/1000);
            if !o || !scene_id(o,load64(n)&65535) {return 0;}
            let k=0;
            while k<72 {store64(o+64+k,load64(n+152+k)*65536/1000000);k=k+8;}
            // Every instance has a material override, leaving the palette
            // offset available for the shadow-ray exclusion flag.
            store64(o+248,(load64(n+56)&ENGINE_NO_SHADOW)!=0);
        }
        if load64(n+320) && load64(n+16) {n=load64(n+16);}else {n=en_after(n,root);}
    }
    if hsa_upload(load64(c+1088),load64(c+1080),count*640) {return 0;}
    store64(w+400,load64(c+96));
    let bytes=2048+count*416;let world=en_film_take(c,bytes);if !world {return 0;}
    store64(c,world);store64(c+8,bytes);
    if !path_try_upload(c,w,1) {return 0;}
    store64(c+1328,load64(c+1328)+133120+768+96+load64(w+256)*80);
    store64(c+272,world);store64(c+304,load64(c+32));
    store64(c+112,load64(w+256));store64(c+728,1);store64(c+736,1);store64(c+824,128);
    en_vec(c+856,load64(c+104),load64(e+232)*4096/1000,world);
    return 1;
}
fn en_film_tables(c) {
    let lut=en_alloc(67584);if !lut {return 0;}
    let i=0;
    while i<4096 {
        let t=i*6283185/4096;store64(lut+i*16,sc_cos(t));store64(lut+i*16+8,sc_sin(t));i=i+1;
    }
    // Two Sobol dimensions for the first 256 samples. The light pass
    // scrambles both coordinates independently per pixel and emitter.
    i=0;
    while i<256 {
        let bits=i;let a=32768;let b=32768;let x=0;let y=0;
        while bits {
            if bits&1 {x=x^a;y=y^b;}
            bits=bits>>1;a=a>>1;b=b^(b>>1);
        }
        store64(lut+65536+i*8,x|(y<<16));i=i+1;
    }
    store64(c+96,en_film_data(c,lut,67584));
    i=0;
    while i<65536 {
        let a=i*(251*i+3*4096);let b=i*(243*i+59*4096)+14*4096*4096;
        let v=fixed3_root(65025*a/b);
        store8(lut+i,en_min(255,v+v*(255-v)/1700));i=i+1;
    }
    store64(c+104,en_film_data(c,lut,65536));en_release(lut,67584);
    i=0;
    while i<256 {
        let p=c+1536+i*8;
        store64(p,comp_srgb8_linear(i));store64(p+2048,(i*4096+127)/255);
        store64(p+4096,en_min(65535,i*i*131072/65025));i=i+1;
    }
    return load64(c+96) && load64(c+104);
}
fn en_film_base(c) {
    return load64(c+1144)+load64(c+1152)+load64(c+1096)*1056+139264;
}
fn en_film_capacity(e,c) {
    let avail=hsa_vram_total()/2;let limit=load64(e+344);
    if limit {avail=en_min(avail,limit);}
    let bytes=(avail-load64(c+1136))& -4096;
    return en_min(524288,(bytes-en_film_base(c))/380);
}
fn en_film_reserve(e,c) {
    let pixels=en_film_capacity(e,c);let arena=0;let n=0;let bytes=0;
    while !arena {
        n=en_film_layout(c,engine_width(e),engine_height(e),pixels);
        if !n {return 0;}
        bytes=(en_film_base(c)+380*n+4095)& -4096;
        arena=hsa_alloc_gpu(bytes);
        // A busy GPU may have less free memory than its reported size.
        // Try smaller tiles before giving up the higher-quality method.
        pixels=n/2;
    }
    store64(c+1032,arena);store64(c+1040,bytes);store64(c+1128,bytes);
    store64(c+16,en_film_take(c,n*160));store64(c+24,en_film_take(c,n*64));
    store64(c+32,en_film_take(c,n*112));store64(c+40,en_film_take(c,n*32));
    store64(c+48,en_film_take(c,n*8));store64(c+72,en_film_take(c,n*4));
    store64(c+1168,en_alloc(n*4));store64(c+1176,n*4);
    return load64(c+72) && load64(c+1168);
}
// Film keeps a smaller surface than the full display when necessary.
// Advance in tile-sample order so all bounces of one pixel retain the
// same scene, regardless of how often the host runs its event loop.
fn en_film_advance(c,out,steps) {
    let w=load64(c+1056);let width=load64(w+880);let height=load64(w+888);
    let dx=load64(c+1264);let dy=load64(c+1272);let across=(width+dx-1)/dx;
    let samples=load64(c+1256);let done=load64(c+1240);
    while steps {
        let tile=done/samples;let x=(tile%across)*dx;let y=(tile/across)*dy;
        let x0=en_max(0,x-en_film_guard);let y0=en_max(0,y-en_film_guard);
        let tw=en_min(width,x+dx+en_film_guard)-x0;let th=en_min(height,y+dy+en_film_guard)-y0;
        let j=done%samples;
        if !j {
            store64(w+896,x0);store64(w+904,y0);
            if hsa_upload(load64(c)+640,w+896,16) {return 0;}
            store64(c+1328,load64(c+1328)+16);
            store64(c+80,tw);store64(c+88,th);store64(c+256,tw);store64(c+264,th);
        }
        let count=en_min(steps,samples-j);let end=j+count;
        while j<end {
            if path_try_sample(c,j,load64(c+1248),j+1==samples) {return 0;}
            j=j+1;
        }
        if j==samples {
            let n=tw*th;
            // Reuse the shadow queue after denoising. Both sensor passes
            // run in linear light before the final display transform.
            en_vec(c+880,tw,th,0);
            if path_try_variance(c)!=1 ||
               path_try_queue(load64(c+840),n,load64(c+48),load64(c+24),c+856,0,0) {return 0;}
            store64(c+896,load64(c+24));
            if path_try_queue(load64(c+840),n,load64(c+48),load64(c+72),c+856,0,1) ||
               hsa_download(load64(c+1168),load64(c+72),n*4) {return 0;}
            let row=y;
            while row<en_min(height,y+dy) {
                en_copy(out+(row*width+x)*4,load64(c+1168)+((row-y0)*tw+x-x0)*4,
                        en_min(dx,width-x)*4);row=row+1;
            }
        }
        done=done+count;steps=steps-count;
    }
    store64(c+1240,done);return 1;
}
fn en_film_compatible(e) {
    if !(load64(e+168)&ENGINE_SHADOW) || !(load64(e+168)&ENGINE_POST) {return 0;}
    let v=e+1024;
    // A pending tracking update replaces the previous camera. Validate
    // that pose in en_rdna_camera after resolving its target.
    if !engine_subject(e) {
        if render_view_proj(v) || en_near(v)>=8191000 {return 0;}
        let k=0;
        while k<24 {if render__abs(en_eye(v,k))>4000000 {return 0;}k=k+8;}
    }else if load64(e+7944)>=8191000 {return 0;}
    let i=0;
    while i<4 {
        if load64(e+296)&(1<<i) {
            let light=e+7680+56*i;let k=0;
            while k<32 {if render__abs(load64(light+k))>4000000 {return 0;}k=k+8;}
        }
        i=i+1;
    }
    return 1;
}
fn en_film_device() {
    if !en_hsa_acquire() {return 0;}
    if hsa_pending_sync || !h_equal(hsa_device_name(),"gfx1201") {return en_hsa_release();}
    return 1;
}
fn en_film_recommended(e) {
    let samples=en_ray_film_recommended(e);if samples {return samples;}
    return en_rdna_recommended(e);
}
fn en_rdna_recommended(e) {
    let requested=load64(e+32);
    if (requested && requested!=ENGINE_RDNA) || !en_film_compatible(e) || !engine_count(e) {return 0;}
    let c=en_film_staging(e,0);if !c {return 0;}
    let samples=0;
    if en_film_scan(e,c) && en_film_device() {
        if en_film_layout(c,engine_width(e),engine_height(e),en_film_capacity(e,c)) {samples=en_film_samples;}
        en_hsa_release();
    }
    en_release(c,load64(c+1120));return samples;
}
fn en_film_begin(e,staged,samples,aperture,focus,softness) {
    if load64(e+32) && load64(e+32)!=ENGINE_RDNA {store64(e+8056,ENGINE_PHOTO_PINNED);return 0;}
    if samples<8 {return 0;}
    store64(e+8056,ENGINE_PHOTO_FEATURES);
    if !en_film_compatible(e) || !engine_count(e) {return 0;}
    let start=en_clock(e);
    store64(e+8056,ENGINE_PHOTO_NO_DEVICE);
    if !en_film_device() {return 0;}
    let t=engine_stat(e,ENGINE_TRANSFORMS);let b=engine_stat(e,ENGINE_BOUNDS);
    store64(e+8056,ENGINE_PHOTO_FEATURES);
    if !en_world(e) || !en_follow(e) {return en_hsa_release();}
    en_film_defaults(e);
    store64(e+8056,ENGINE_PHOTO_MEMORY);
    let c=en_film_staging(e,engine_count(e));if !c {return en_hsa_release();}
    store64(c+1200,start);store64(c+1216,engine_stat(e,ENGINE_TRANSFORMS)-t);
    store64(c+1224,engine_stat(e,ENGINE_BOUNDS)-b);
    store64(e+8056,ENGINE_PHOTO_FEATURES);
    if !en_film_scan(e,c) {return en_film_close(c);}
    store64(e+8056,ENGINE_PHOTO_MEMORY);
    if !en_film_reserve(e,c) {return en_film_close(c);}
    let width=engine_width(e);let height=engine_height(e);
    store64(c+1248,3+2*(samples>=32));store64(c+1256,samples);
    if staged && load64(c+1232)>1 {
        let frame=en_alloc(width*height*4);if !frame {return en_film_close(c);}
        store64(c+1184,frame);store64(c+1192,width*height*4);
    }
    store64(e+8056,ENGINE_PHOTO_FAILED);
    if !en_film_load(c) || !en_film_tables(c) || !en_film_world(e,c,aperture,focus,softness) {
        return en_film_close(c);
    }
    store64(c+1208,en_clock(e)-start);store64(e+8064,c);return c;
}
fn en_film_stats(e,c) {
    let count=load64(c+1096);let samples=load64(c+1256);
    let geometry=load64(c+1312);let textures=load64(c+1320);let uniforms=load64(c+1328);
    let instances=count*1056-32;
    render__view_zero(engine_stats(e),256);en_vec(e+17224,0,0,0);
    en_stat(e,ENGINE_TRANSFORMS,load64(c+1216));en_stat(e,ENGINE_BOUNDS,load64(c+1224));
    en_stat(e,ENGINE_GPU_BYTES,load64(c+1136)+load64(c+1128));
    en_stat(e,ENGINE_RESIDENT_BYTES,load64(c+1136));
    en_stat(e,ENGINE_GEOMETRY_BYTES,geometry);en_stat(e,ENGINE_TEXTURE_BYTES,textures);
    en_stat(e,ENGINE_INSTANCE_BYTES,instances);en_stat(e,ENGINE_UNIFORM_BYTES,uniforms);
    en_stat(e,ENGINE_INSTANCES,count);en_stat(e,ENGINE_TRIANGLES,load64(c+1160));
    en_stat(e,ENGINE_UPLOAD_BYTES,geometry+textures+instances+uniforms);
    en_stat(e,ENGINE_PLAN_US,load64(c+1208));en_stat(e,ENGINE_LINEAR_SAMPLES,samples);
    en_stat(e,ENGINE_SAMPLES,samples);store64(e+8048,ENGINE_PATH_TRACED);store64(e+8056,0);
    store64(e+8088,load64(c+1248));store64(e+8096,load64(c+1232));
    return 1;
}
// Negative index completes a synchronous still. Positive indices must
// continue the same scene and lens. A cancelled edit never publishes an
// old tile, even if the change is outside the camera frustum.
fn en_film_step(e,out,i,samples,aperture,focus,softness) {
    if load64(e+17248) {return en_ray_film_step(e,out,i,samples,aperture,focus,softness);}
    let c=load64(e+8064);
    if i<=0 {
        let reason=0;
        if samples>=8 && !load64(e+32) {
            let result=en_ray_film_step(e,out,i,samples,aperture,focus,softness);
            if result {return result;}
            reason=engine_photo_reason(e);
        }
        c=en_film_begin(e,i==0,samples,aperture,focus,softness);
        if !c {
            if engine_photo_reason(e)==ENGINE_PHOTO_NO_DEVICE && reason>ENGINE_PHOTO_NO_DEVICE {
                store64(e+8056,reason);
            }
            return 0;
        }
    }else if !c || load64(e+8000)!=i || load64(c+1256)!=samples {
        engine_shutter_cancel(e);return -1;
    }
    if load64(e+344) && load64(c+1128)+load64(c+1136)>load64(e+344) {
        store64(e+8056,ENGINE_PHOTO_MEMORY);engine_shutter_cancel(e);return 0;
    }
    let steps=load64(c+1232);if i<0 {steps=steps*samples;}
    let dst=load64(c+1184);if !dst {dst=out;}
    if !en_film_advance(c,dst,steps) {engine_shutter_cancel(e);return 0;}
    if i>=0 && i+1<samples {store64(e+8000,i+1);return 1;}
    if dst!=out {en_copy(out,dst,load64(c+1192));}
    let start=load64(c+1200);
    en_film_stats(e,c);engine_shutter_cancel(e);
    en_stat(e,ENGINE_FRAME_US,en_max(0,en_clock(e)-start));
    en_stat(e,ENGINE_EXPOSURE_US,engine_stat(e,ENGINE_FRAME_US));
    return 1;
}
