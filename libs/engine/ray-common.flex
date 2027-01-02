// Shared by Vulkan ray queries and the WebGPU compute tracer. Camera,
// material, light, texture and history records are the same on both devices.
// Context offsets 424..544 and 640..1215 have the same meaning on both.
import "schedule.flex";
import "lens.flex";

// Eight pixels cover the variance filter, another eight the sensor glow.
global en_film_guard=16;
// Asset offset, three backend-specific words, glass depth, mesh revision.
global en_ray_mesh_bytes=48;

fn en_ray_dynamic(m) {return load64(m+32)==3 || load64(m+32)==4;}
fn en_ray_stale(slot,m) {return load64(slot) && en_ray_dynamic(m) && load64(slot+40)!=load64(m+80);}
fn en_ray_synced(slot,m) {
    store64(slot+32,0);store64(slot+40,load64(m+80));return 1;
}

fn en_ray_compatible(e) {
    if render_view_proj(e+1024) || !load64(load64(e+64)+320) ||
       (load64(e+168)&(ENGINE_SHADOW|ENGINE_POST))!=(ENGINE_SHADOW|ENGINE_POST) ||
       load64(e+184)==ENGINE_FAST || load64(e+184)==ENGINE_BALANCED {return 0;}
    let c=load64(e+17168);
    if c && load64(c+512)==load64(e+17176) {return 1;}
    return en_ray_surfaces(e);
}
// Recommendations can be queried before the first world update.
fn en_ray_surfaces(e) {
    if engine_pass_packet(e) {return 0;}
    let root=load64(e+64);let n=load64(root+16);let any=0;
    while n {
        let active=!(load64(n+56)&ENGINE_HIDDEN);
        if active && load64(n+40) {
            if load64(en_mesh(e,load64(n+40))+32)>4 {return 0;}
            if load64(n+56)&(ENGINE_OVERLAY|ENGINE_SELECTED) {return 0;}
            any=1;
        }
        if active && load64(n+16) {n=load64(n+16);}else {n=en_after(n,root);}
    }
    return any;
}
fn en_ray_camera(e,a) {
    let v=e+1024;let k=0;
    while k<3 {
        render_float(a+k*4,en_eye(v,k*8),1000);
        let b=v+136+24*k;
        en_f4(a+16+16*k,load64(b),load64(b+8),load64(b+16),0,1000000);k=k+1;
    }
    render_float(a+12,render_view_focal(v),1000000);
    render_float(a+28,en_near(v),1000);render_float(a+44,en_far(v),1000);
    render_float(a+60,load64(e+232),1000);return 1;
}
// Vary the number of paths, keeping the camera, history and display
// at the same resolution. Both dimensions are in [1,8192].
fn en_ray_grid(e,c) {
    let w=engine_width(e);let h=engine_height(e);let scale=1000000;
    let active=load64(e+216);
    if load64(e+17272) && load64(e+184)==ENGINE_ADAPTIVE && (active || load64(e+152)) {
        // A button press, held drag or late timing callback alone must
        // never replace a good image. Apply new density on the next edit.
        if active && load64(c+504) && load64(c+504)==load64(e+144) {
            return load64(c+704+232)>>32;
        }
        if active && load64(e+17280) {
            let cap=load64(e+17288);if !cap {cap=230400;}
            if w*h>cap {scale=fixed3_root(cap*1000000000000/(w*h));}
        }else if w*h>230400 && engine_quality(e)<2 {
            scale=850000;if !engine_quality(e) {scale=666666;}
        }
    }
    return en_max(1,(w*scale+500000)/1000000)|(en_max(1,(h*scale+500000)/1000000)<<16);
}
fn en_ray_mode(e,c,grid) {
    if !load64(c+504) || load64(c+512)!=load64(e+17176) {return 0;}
    if load64(c+504)!=load64(e+144) || grid!=(load64(c+704+232)>>32) {return 1;}
    return 2;
}
fn en_ray_header(e,c,samples,mode,grid) {
    let a=c+704;let sequence=load64(c+520);
    if !mode {sequence=0;}
    en_ray_camera(e,a);en_copy(a+64,c+640,64);en_copy(c+640,a,64);
    en_f4(a+128,load64(e+256),load64(e+264),load64(e+272),en_sun_radius(e)*1000,1000000);
    let rgb=load64(e+304);let power=load64(e+288);
    en_f4(a+144,(rgb>>16)*power,((rgb>>8)&255)*power,(rgb&255)*power,load64(e+280)*255,255000);
    en_f4(a+160,0,load64(e+6872)*7,load64(e+6880),load64(e+7088),1000);
    render_float(a+160,load64(e+6864),360000);
    let i=0;
    while i<3 {
        let byte=(load64(e+224)>>(16-i*8))&255;
        render_float(a+176+i*4,en_clear_linear(byte),load64(e+232)*10);i=i+1;
    }
    en_f4(a+192,load64(e+7040),load64(e+7048),load64(e+7080),load64(e+7096),1000);
    gui__put32(a+208,engine_width(e));gui__put32(a+212,engine_height(e));
    gui__put32(a+216,sequence);gui__put32(a+220,samples);
    gui__put32(a+224,load64(en_ray_map(e,c,load64(engine_packet(e)+168))));
    gui__put32(a+228,mode);gui__put32(a+232,load64(e+296));gui__put32(a+236,grid);
    // Keep silhouettes at pixel centres while moving. A reduced lighting
    // grid has independent jitter. Full-density jitter begins only when
    // accumulating samples at the same pose. Film has its own sequence.
    let x=0;let y=0;
    if sequence && (samples>1 || grid!=(engine_width(e)|(engine_height(e)<<16))) {
        x=en_radical(sequence,2)-500000;y=en_radical(sequence,3)-500000;
    }
    render_float(a+240,x,1000000);render_float(a+244,y,1000000);en_copy(a+256,e+5120,256);
    store64(c+520,sequence+1);return a;
}
fn en_ray_reset_raster(e) {
    store64(e+17200,0);store64(e+7528,0);
    store64(e+360,0);store64(e+6888,0);store64(e+7536,0);
    store64(engine_packet(e)+152,0);store64(e+464,1);store64(e+152,load64(e+152)|1);
    return 1;
}
fn en_ray_visible(e) {
    let p=engine_packet(e);
    if load64(e+152)&3 {
        en_visibility(e);
        store64(e+8072,engine_stat(e,ENGINE_COARSE));store64(e+8080,engine_stat(e,ENGINE_OCCLUDED));
    }else {
        en_stat(e,ENGINE_VISIBLE,load64(p+144));en_stat(e,ENGINE_CULLED,load64(load64(e+64)+320)-load64(p+144));
        en_stat(e,ENGINE_COARSE,load64(e+8072));en_stat(e,ENGINE_OCCLUDED,load64(e+8080));
    }
    return en_defaults(e,load64(p+144));
}
// Word 32 caches the reference thickness of a glass mesh
// in micrometres. Zero means unmeasured, -1 means a single flat sheet.
fn en_ray_mesh(c,id) {return load64(c+424)+id*en_ray_mesh_bytes;}
fn en_ray_map(e,c,t) {return load64(c+432)+en_tex_id(e,t)*8;}
// Measure once per mesh, even when many instances share it. Include the
// first face's normal so a pane baked at an angle is still a sheet. Work
// in local coordinates so rotating an instance never changes its density.
fn en_ray_glass_depth(m,scratch) {
    let start=load64(m);let end=start+load64(m+8);let p=start;
    let a=scratch;let b=a+24;let normal=b+24;let found=0;
    while p<end && !found {
        let k=0;
        while k<3 {
            let v=p+k*4;let x=render_load_f32(v,1000000);
            store64(a+k*8,render_load_f32(v+32,1000000)-x);
            store64(b+k*8,render_load_f32(v+64,1000000)-x);k=k+1;
        }
        fixed3_normalize(a);fixed3_normalize(b);fixed3_cross(normal,a,b);
        found=fixed3_normalize(normal);p=p+96;
    }
    if !found {return -1;}
    let nx=load64(normal);let ny=load64(normal+8);let nz=load64(normal+16);
    let lo=0;let hi=0;p=start;
    while p<end {
        let x=render_load_f32(p,1000000);let y=render_load_f32(p+4,1000000);let z=render_load_f32(p+8,1000000);
        let t=(x*nx+y*ny+z*nz)/1000000;
        if p==start {lo=t;hi=t;en_vec(a,x,y,z);en_vec(b,x,y,z);}
        else {
            lo=en_min(lo,t);hi=en_max(hi,t);
            en_vec(a,en_min(load64(a),x),en_min(load64(a+8),y),en_min(load64(a+16),z));
            en_vec(b,en_max(load64(b),x),en_max(load64(b+8),y),en_max(load64(b+16),z));
        }
        p=p+32;
    }
    let depth=en_min(load64(b)-load64(a),en_min(load64(b+8)-load64(a+8),load64(b+16)-load64(a+16)));
    if !depth || hi-lo<=8+load64(m+64)/100 {return -1;}
    return depth;
}
fn en_ray_material(e,c,n,out,mesh) {
    let m=en_mat(e,load64(n+48));let finish=load64(m+40);
    let ior=0;let thickness=0;
    if finish<0 {ior=(-finish)>>16;thickness=(-finish)&65535;finish=0;}
    // AARRGGBB keeps straight opacity independent of per-instance tint.
    // Word 3 is the texture alpha mode (0 ignore, -1 blend, 1..255 test).
    gui__put32(out,load64(en_ray_mesh(c,mesh)));gui__put32(out+4,en_colour(n,m)|(load64(m+8)<<24));
    gui__put32(out+8,load64(m+88));gui__put32(out+12,load64(m+80));
    let k=0;
    while k<3 {
        gui__put32(out+16+k*4,load64(en_ray_map(e,c,load64(m+56+k*8))));k=k+1;
    }
    gui__put32(out+28,finish>>32);
    en_f4(out+32,load64(m+24),1000-load64(m+32),finish&65535,(finish>>16)&65535,1000);
    let p=engine_packet(e);let y=0;let mirror=0;
    if load64(p+240)==load64(n) && !en_alpha(m) && load64(n+184)>999990 {
        y=load64(n+136)+load64(n+224)*load64(p+248)/1000;
        if en_coord(y) && en_eye(e+1024,8)>y {mirror=load64(p+232);}
    }
    // Glass cannot be a planar mirror. Reuse its height word for the
    // optical path per world metre. Sheets use the declared slab directly.
    en_f4(out+48,y,mirror,ior,thickness,1000);
    if ior {
        // A change of display LOD must not change the absorption coefficient.
        let shape=load64(n+40);let slot=en_ray_mesh(c,shape)+32;let depth=load64(slot);
        if !depth {depth=en_ray_glass_depth(en_mesh(e,shape),e+5376);store64(slot,depth);}
        if depth>0 {render_float(out+48,thickness*1000000,depth*load64(n+224));}
    }
    return 1;
}
// Both backends assign stable word offsets to assets. On Vulkan
// the material table precedes them. WebGPU binds it with the transforms.
fn en_ray_index(e,c,bytes) {
    let root=load64(e+64);let n=load64(root+16);
    let film=load64(c+272);
    while n {
        let id=load64(n+40);
        let include=!film || load64(n+320);
        if id && include {
            while id && !load64(en_ray_mesh(c,id)) {
                let mesh=en_mesh(e,id);let slot=en_ray_mesh(c,id);store64(slot,bytes/4);
                if en_ray_dynamic(mesh) {en_ray_synced(slot,mesh);}
                bytes=bytes+load64(mesh+8);id=load64(mesh+72);
                if film {id=0;}
            }
            let m=en_mat(e,load64(n+48));let k=0;
            while k<24 {
                let t=load64(m+56+k);if t {store64(en_ray_map(e,c,t),-1);}k=k+8;
            }
        }
        if include && load64(n+16) {n=load64(n+16);}else {n=en_after(n,root);}
    }
    let sky=load64(engine_packet(e)+168);if sky {store64(en_ray_map(e,c,sky),-1);}
    let i=1;
    while i<=load64(c+472) {
        let t=en_tex(e,i);let slot=en_ray_map(e,c,t);
        if load64(slot) {store64(slot,bytes/4);bytes=bytes+8+load64(t+8);}
        i=i+1;
    }
    return bytes;
}
// Check before indexing the retained tables. A material swap can refer
// to an old, previously unused texture even if no asset count changed.
fn en_ray_known(e,c) {
    if !load64(c+384) {return 0;}
    if !load64(e+152) {return 1;}
    let root=load64(e+64);let n=load64(root+16);
    let sky=load64(engine_packet(e)+168);
    if sky && (en_tex_id(e,sky)>load64(c+472) || !load64(en_ray_map(e,c,sky))) {return 0;}
    while n {
        if load64(n+320) && load64(n+40) {
            let id=load64(n+40);
            if id>load64(c+464) || !load64(en_ray_mesh(c,id)) {return 0;}
            if engine_visible(e,load64(n)) {id=load64(n+328);}
            if id>load64(c+464) || !load64(en_ray_mesh(c,id)) {return 0;}
            let m=en_mat(e,load64(n+48));let k=0;
            while k<24 {
                let t=load64(m+56+k);
                if t && (en_tex_id(e,t)>load64(c+472) || !load64(en_ray_map(e,c,t))) {return 0;}
                k=k+8;
            }
        }
        if load64(n+320) && load64(n+16) {n=load64(n+16);}else {n=en_after(n,root);}
    }
    return 1;
}
fn en_ray_film_supported(e) {
    let mask=ENGINE_SHADOW|ENGINE_POST;
    return !load64(e+32) && (load64(e+168)&mask)==mask &&
           (engine_subject(e) || !render_view_proj(e+1024)) && en_ray_surfaces(e);
}
fn en_ray_film_save(e,p) {
    en_copy(p,engine_stats(e),256);en_copy(p+256,e+17224,24);return 1;
}
fn en_ray_film_restore(e,p) {
    en_copy(engine_stats(e),p,256);en_copy(e+17224,p+256,24);return 1;
}
// The interactive list has already discarded offscreen objects. Start
// from the live hierarchy so those objects can block or reflect light.
fn en_film_defaults(e) {
    if !load64(e+6904) || load64(e+6912) {return 1;}
    let root=load64(e+64);let n=load64(root+16);
    while n {
        if load64(n+320) && load64(n+40) && !(load64(n+56)&ENGINE_OVERLAY) &&
           en_studio_surface(en_mat(e,load64(n+48))) {return en_default_studio(e);}
        if load64(n+320) && load64(n+16) {n=load64(n+16);}else {n=en_after(n,root);}
    }
    return 1;
}
// Split the useful sensor area first, then add overlap. Splitting the
// allocation itself leaves a tiny extra row and column on large images.
fn en_film_span(axis,pieces) {
    let stride=(axis+pieces-1)/pieces;
    return en_min(axis,stride+en_min(2,pieces-1)*en_film_guard);
}
fn en_film_layout(c,width,height,pixels) {
    if pixels<1 {return 0;}
    let cols=1;let rows=0;let best=0;let area=0;
    while cols<=en_max(1,width/16) && !(rows==1 && best) {
        let w=en_film_span(width,cols);
        let cap=pixels/w;rows=1;
        if cap<height {
            rows=2;
            if cap<en_film_span(height,2) {
                let inner=en_max(1,cap-2*en_film_guard);
                rows=(height+inner-1)/inner;
            }
        }
        let h=en_film_span(height,rows);
        let work=(width+2*en_film_guard*(cols-1))*(height+2*en_film_guard*(rows-1));
        if rows<=en_max(1,height/16) && w*h<=pixels &&
           (!best || cols*rows<best || (cols*rows==best && work<area)) {
            best=cols*rows;area=work;
            store64(c+1104,w);store64(c+1112,h);
            store64(c+1264,(width+cols-1)/cols);store64(c+1272,(height+rows-1)/rows);
        }
        cols=cols+1;
    }
    if !best {return 0;}
    let dx=load64(c+1264);let dy=load64(c+1272);
    store64(c+1232,((width+dx-1)/dx)*((height+dy-1)/dy));
    return load64(c+1104)*load64(c+1112);
}
