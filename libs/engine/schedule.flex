import "passes.flex";
import "environment.flex";
import "occlusion.flex";

global ENGINE_SHADOW_PASS=0;
global ENGINE_DEPTH_PASS=1;
global ENGINE_OPAQUE_PASS=2;
global ENGINE_ALPHA_PASS=3;
global ENGINE_SELECTION_PASS=4;
global ENGINE_OVERLAY_PASS=5;
global ENGINE_POST_PASS=6;
global ENGINE_REFLECTION_PASS=7;
global ENGINE_SKY_PASS=8;
global ENGINE_UNIFORM_BYTES=26;
global ENGINE_PACKED_BYTES=27;
global ENGINE_BUDGET_STEPS=31;

// Cached instances. GPU layout is three affine rows, tint/opacity and
// emission/gloss. Different colours do not force separate draws.
fn en_f4(p,x,y,z,w,den) {
    render_float(p,x,den);render_float(p+4,y,den);
    render_float(p+8,z,den);render_float(p+12,w,den);return p;
}
fn en_rgb(p,rgb) {
    render_float(p,rgb>>16,255);render_float(p+4,(rgb>>8)&255,255);
    render_float(p+8,rgb&255,255);return p;
}
// Invert the display curve for the clear colour. Transparent objects over
// empty space must blend in the same colour space as those over geometry.
fn en_clear_linear(byte) {
    let lo=0;let hi=1000;
    while lo<hi {
        let m=(lo+hi)/2;
        if m*m*m*m*m*255<byte*1000000000000000 {lo=m+1;}else {hi=m;}
    }
    let y=byte*byte*lo*1000/65025;
    lo=0;hi=80000;
    while lo<hi {
        let x=(lo+hi)/2;
        if x*(251*x+30000)*1000000<y*(x*(243*x+590000)+1400000000) {lo=x+1;}
        else {hi=x;}
    }
    return lo;
}
fn en_clear(e,p) {
    let dst=load64(p+160);let rgb=load64(e+224);
    if load64(p+192) {
        let i=0;
        while i<3 {
            let byte=(rgb>>(16-i*8))&255;
            render_float(dst+i*4,en_clear_linear(byte),load64(e+232)*10);i=i+1;
        }
        render_float(dst+12,0,1);
    }else {en_rgb(dst,rgb);render_float(dst+12,1,1);}
    return 1;
}
fn en_instance(e,n,dst) {
    let i=0;let scale=load64(n+224);let fine=load64(n+392);
    while i<3 {
        let p=dst+i*16;let b=n+152+i*8;
        render_float(p,load64(b)*scale,1000000000);
        render_float(p+4,load64(b+24)*scale,1000000000);
        render_float(p+8,load64(b+48)*scale,1000000000);
        let position=load64(n+128+i*8);
        if fine {
            let residual=((fine>>(30+i*11))&2047)-1024;
            render_float(p+12,position*500+residual,500000);
        }else {render_float(p+12,position,1000);}
        i=i+1;
    }
    return en_paint(e,n,dst+48);
}
fn en_paint(e,n,dst){
    let m=en_mat(e,load64(n+48));
    let opacity=load64(m+8);if load64(m+80)>0 {opacity= -load64(m+80);}
    en_rgb(dst,en_colour(n,m));render_float(dst+12,opacity,255);
    // Like texture flags, the brush code uses disjoint two-unit bands.
    // Clearcoat still occupies [0,1] and glass keeps a negative IOR.
    let finish=load64(m+40);let option=((finish>>16)&65535)+2000*(finish>>32);
    if finish<0 {finish= -finish;option= -(finish>>16);}
    let metal=finish&65535;
    if option>=0 && load64(n)==load64(engine_packet(e)+240) {metal= -1000-metal;}
    // Keep an 80-byte instance even for mapped PBR. Integer texture flags
    // occupy the otherwise unused range above perceptual roughness [0,1].
    let maps=(load64(m+64)!=0)+2*(load64(m+72)!=0)+4*(load64(m+80)<0)+8*load64(m+88);
    en_f4(dst+16,load64(m+24),1000-load64(m+32)+2000*maps,metal,option,1000);return 1;
}
fn en_pack(e,count) {
    let p=engine_packet(e);let stamps=load64(e+432);let list=load64(e+416);
    let i=0;let runs=0;let start= -1;
    while i<count {
        let n=load64(list+i*8);let entry=stamps+i*16;
        if i>=load64(e+360) || load64(entry)!=load64(n) || load64(entry+8)!=load64(n+232) {
            store64(entry,load64(n));store64(entry+8,load64(n+232));
            // A camera turn can shift a whole batch of static meshes into
            // different slots. Convert each pose and material only once.
            if load64(n+512)!=load64(n+232) {
                en_instance(e,n,n+520);store64(n+512,load64(n+232));
            }
            en_copy(load64(p+40)+i*80,n+520,80);en_inc(e,ENGINE_PACKED_BYTES,80);
            if start<0 {start=i;}
        }else if start>=0 {
            let r=load64(p+56)+runs*16;store64(r,start);store64(r+8,i-start);
            runs=runs+1;start= -1;
        }
        i=i+1;
    }
    if start>=0 {
        let r=load64(p+56)+runs*16;store64(r,start);store64(r+8,count-start);runs=runs+1;
    }
    // The device buffer is capacity-sized. Removing offscreen casters
    // from an idle draw list leaves their slots and revisions intact.
    store64(p+48,count);store64(p+64,runs);
    store64(e+360,en_max(count,load64(e+360)));
    en_stat(e,ENGINE_UPDATED_RANGES,runs);return 1;
}
fn en_casts(e,n) {
    let passes=engine_pass_packet(e);
    if passes {
        let b=ep_object(passes,load64(n));
        if load64(b)!=load64(n) || !load64(b+112) || !load64(b+48) {return 0;}
    }
    return load64(n+40) && !(load64(n+56)&(ENGINE_NO_SHADOW|ENGINE_OVERLAY)) &&
           !en_alpha(en_mat(e,load64(n+48)));
}
// The first reflective material gets a studio probe without application
// setup. Keep it as the lighting for the scene even as objects leave the
// frustum. An explicit probe, clear, or effects policy takes precedence.
fn en_studio_surface(m) {return load64(m+40) || load64(m+32)>500;}
fn en_default_studio(e) {
    if engine_studio(e) {store64(e+6912,1);}
    else {store64(e+6912,3);}
    return 1;
}
fn en_defaults(e,count) {
    if !load64(e+6904) || load64(e+6912) || !load64(e+152) || !count ||
       engine_backend(e)==ENGINE_RDNA {return 1;}
    let list=load64(e+416);let i=0;
    while i<count {
        let n=load64(list+i*8);let m=en_mat(e,load64(n+48));
        if load64(n+352)!=5 && en_studio_surface(m) {return en_default_studio(e);}
        i=i+1;
    }
    return 1;
}
fn en_reflection(e,p) {
    let n=en_node(e,load64(p+240));let active=0;
    if n && engine_visible(e,load64(n)) && en_scene_quality(e)==ENGINE_FULL &&
       engine_backend(e)>=ENGINE_GL && engine_backend(e)<=ENGINE_WEBGPU &&
       !render_view_proj(e+1024) && load64(n+352)==ENGINE_OPAQUE_PASS &&
       load64(n+184)>999990 && (load64(e+168)&ENGINE_POST) && load64(p+184) {
        let y=load64(n+136)+load64(n+224)*load64(p+248)/1000;
        if en_coord(y) && en_eye(e+1024,8)>y {active=1;store64(p+224,y);}
    }
    // Changing policy need not change the numeric quality. Invalidate the
    // cached image even if the camera and every instance stayed still.
    if active!=load64(p+208) && !load64(e+152) {en_change(e,4);}
    store64(p+216,active && (!load64(p+208) || load64(e+152)));
    store64(p+208,active);return active;
}
fn en_reflected(e,n,p) {
    if !load64(n+40) || load64(n)==load64(p+240) || (load64(n+56)&ENGINE_OVERLAY) ||
       en_alpha(en_mat(e,load64(n+48))) {return 0;}
    let y=load64(p+224);
    if load64(n+248)+load64(n+264)<=y {return 0;}
    return en_project(e+1024,load64(n+240),2*y-load64(n+248),load64(n+256),load64(n+264),e+7360);
}
// Fit one orthographic light camera to the complete enabled world.
// Offscreen casters get their own tail only on a shadow refresh. Main
// draws keep stable instance slots even when the light or camera moves.
fn en_shadows(e,count) {
    let p=engine_packet(e);let size=0;let passes=engine_pass_packet(e);
    if (load64(e+168)&ENGINE_SHADOW) && load64(e+288) && count && en_scene_quality(e) {
        size=load64(e+336);
        if load64(e+6904) {
            let side=en_max(load64(e+17328),load64(e+17336));
            size=256;
            while size<side && size<2048 {size=size*2;}
            if engine_backend(e)==ENGINE_SOFTWARE {size=en_min(size,512);}
            if engine_backend(e)==ENGINE_RDNA {size=0;}
        }
        if size && en_scene_quality(e)==1 {size=en_max(32,size/2);}
    }
    if size!=load64(p+24) {store64(e+464,1);}
    store64(p+24,size);store64(p+120,0);
    if !passes {en_reflection(e,p);}
    let relight=size && load64(e+464);
    if !relight && !load64(p+216) {return count;}
    let root=load64(e+64);let lo=e+7168;let hi=lo+24;
    let list=load64(e+416);let n=load64(root+16);let total=count;let any=0;
    while n {
        let casts=relight && load64(n+320) && en_casts(e,n);
        if casts {
            let k=0;
            while k<24 {
                let left=load64(n+240+k)-load64(n+264);let right=load64(n+240+k)+load64(n+264);
                if !any || left<load64(lo+k) {store64(lo+k,left);}
                if !any || right>load64(hi+k) {store64(hi+k,right);}
                k=k+8;
            }
            any=1;
        }
        if load64(n+320) && load64(n+360)!=load64(p+136) &&
           (casts || (load64(p+216) && en_reflected(e,n,p))) {
            store64(n+328,load64(n+40));store64(n+344,load64(n+40));store64(n+352,0);
            store64(list+total*8,n);total=total+1;
        }
        if load64(n+320) && load64(n+16) {n=load64(n+16);}else {n=en_after(n,root);}
    }
    en_sort(list+count*8,load64(e+424),total-count);
    if !relight {return total;}
    if !any {store64(p+24,0);return total;}
    let x=(load64(lo)+load64(hi))/2;let a=load64(hi)-x+1;
    let y=(load64(lo+8)+load64(hi+8))/2;let b=load64(hi+8)-y+1;
    let z=(load64(lo+16)+load64(hi+16))/2;let c=load64(hi+16)-z+1;
    let radius=fixed3_root(a*a+b*b+c*c)+10;
    if passes && load64(passes+4816) {
        x=load64(passes+4792);y=load64(passes+4800);z=load64(passes+4808);radius=load64(passes+4816);
    }
    if !render_view_ortho(e+2048,x,y,z,-load64(e+256),-load64(e+264),-load64(e+272),
                          radius,radius,radius,size,size,RENDER_UP_Y) {return -1;}
    store64(e+472,radius);
    store64(p+120,1);en_stat(e,ENGINE_SHADOW_UPDATES,1);
    return total;
}
// Coalesce only adjacent compatible entries. Back-to-front compositing
// order takes precedence over binding locality for translucent instances.
fn en_emit(e,pass,index,n) {
    let packet=engine_packet(e);let base=load64(packet+72);let used=load64(packet+80);
    let mesh=en_mesh(e,load64(n+328));let tex=0;
    let m=en_mat(e,load64(n+48));
    if !pass {
        // A camera move must not make a cached shadow depend on the LOD
        // from the last time the caster happened to be visible. Use its
        // diameter on the light's orthographic map, even offscreen.
        let diameter=load64(n+264)*load64(packet+24)/load64(e+472);
        mesh=en_mesh(e,en_display_detail(e,load64(n+40),diameter*1000,!load64(m+80)));
    }
    if pass>=2 || load64(m+80)>0 {tex=load64(m+48);}
    let cmd=base+used*40;
    if used && load64(cmd-40)==pass && load64(cmd-32)==mesh &&
       load64(cmd-24)==tex && load64(cmd-16)+load64(cmd-8)==index {
        store64(cmd-8,load64(cmd-8)+1);
    }else {
        en_vec(cmd,pass,mesh,tex);store64(cmd+24,index);store64(cmd+32,1);
        store64(packet+80,used+1);
    }
    return 1;
}
fn en_commands(e,visible,total) {
    let p=engine_packet(e);let list=load64(e+416);
    store64(p+80,0);store64(p+176,0);let pass=0;let depth=load64(e+168)&ENGINE_DEPTH;
    // Large opaque scenes may amortize a prepass.
    if visible>=256 && en_scene_quality(e)==2 && engine_backend(e)>=ENGINE_GL &&
       engine_backend(e)<=ENGINE_WEBGPU {depth=1;}
    while pass<=5 {
        let i=0;let limit=visible;
        if !pass {limit=total;if !load64(p+120) {limit=0;}}
        if pass==1 && (!depth || !en_scene_quality(e)) {limit=0;}
        while i<limit {
            let n=load64(list+i*8);let layer=load64(n+352);
            if pass==3 && layer==3 && load64(en_mat(e,load64(n+48))+40)<0 {store64(p+176,1);}
            if (!pass && en_casts(e,n)) || (pass==1 && layer==2) ||
               (pass==4 && layer!=5 && (load64(n+56)&ENGINE_SELECTED)) ||
               (pass>=2 && pass==layer) {en_emit(e,pass,i,n);}
            i=i+1;
        }
        if !pass && load64(p+216) {
            i=0;
            while i<total {
                let item=load64(list+i*8);
                if en_reflected(e,item,p) {en_emit(e,ENGINE_REFLECTION_PASS,i,item);}
                i=i+1;
            }
        }
        pass=pass+1;
    }
    let post=(load64(e+168)&ENGINE_POST) && en_scene_quality(e)==2;
    if load64(e+6904) && (engine_backend(e)==ENGINE_RDNA || (!visible && !en_sky(e) && !load64(e+7600))) {post=0;}
    store64(p+112,post);
    store64(p+192,load64(p+112) && load64(p+184));
    return 1;
}
fn en_uniform(e,pass,block) {
    let p=engine_packet(e);let v=e+1024;
    en_copy(block,v,64);en_copy(block+64,e+2048,64);
    en_f4(block+128,en_eye(v,0),en_eye(v,8),en_eye(v,16),0,1000);
    render_float(block+140,engine_backend(e)==ENGINE_WEBGPU,1);
    en_f4(block+144,load64(e+256),load64(e+264),load64(e+272),load64(e+280)*1000,1000000);
    en_f4(block+160,0,0,0,0,1);
    render_float(block+164,load64(e+6864),360000);
    // The full-screen pass uses the panorama's background settings.
    // Only opaque geometry integrates the volume up to its visible depth.
    if pass==ENGINE_POST_PASS {
        render_float(block+168,load64(e+6872)*7,1000);
        render_float(block+172,load64(e+6880),1000);
    }
    if pass==ENGINE_POST_PASS {
        // Per-sample weight for linear integration.
        let samples=load64(e+7600);
        render_float(block+160,samples>0,en_max(1,samples));
    }else if pass>=ENGINE_OPAQUE_PASS && en_scene_quality(e)==ENGINE_FULL {
        render_float(block+160,en_sun_radius(e),1000);
    }
    en_rgb(block+176,load64(e+304));render_float(block+188,load64(e+288),1000);
    // Keep the reflection target in linear HDR until the main image
    // applies the display curve.
    let linear=load64(p+192) || pass==ENGINE_REFLECTION_PASS;
    en_f4(block+192,pass,load64(p+24),0,(load64(p+168)!=0)+linear*2,1);
    render_float(block+200,load64(e+232),1000);
    render_float(block+208,1,engine_width(e));render_float(block+212,1,engine_height(e));
    render_float(block+216,load64(v+248),1);render_float(block+220,load64(v+256),1000);
    if pass==ENGINE_POST_PASS {
        en_f4(block+176,load64(e+7080),load64(e+7088),load64(e+7096),render_view_focal(v)/1000,1000);
        if load64(e+7080) && !render_view_proj(v) {
            render_float(block+220,load64(e+7608)*381966%1000000,1000000);
        }
    }
    if pass==ENGINE_OPAQUE_PASS && en_haze(e) {
        render_float(block+168,load64(e+7040),1000);
        render_float(block+172,load64(e+7048),1000);
        // Perspective leaves the orthographic scale free for a per-sample shift.
        render_float(block+220,load64(e+7608)*381966%1000000,1000000);
    }
    en_f4(block+224,load64(v+112)/1000000,load64(v+120)/1000000,load64(v+128)/1000000,load64(v+232),1000);
    en_f4(block+240,load64(v+184),load64(v+192),load64(v+200),0,1000000);
    render_float(block+252,load64(v+240),1000);
    // Perspective never needs explicit near/far in the shader.
    if load64(p+208) {
        render_float(block+236,-load64(p+232),1000);render_float(block+252,load64(p+224),1000);
    }
    return 1;
}
// A frame that exceeds the budget can be replanned at a lower quality.
// Mark tentative pins separately so an abandoned plan never extends the
// lifetime of a mesh or leaves a fine LOD pinned beside its replacement.
fn en_pin(a,serial) {
    if serial {store64(a+88,serial);}
    else {store64(a+96,load64(a+96)|2);}
    return 1;
}
fn en_describe(e) {
    let p=engine_packet(e);let i=0;let mask=0;let triangles=0;
    let draws=load64(p+80);let serial=load64(e+160);
    if engine_backend(e)>=ENGINE_GL && engine_backend(e)<=ENGINE_WEBGPU {serial=0;}
    store64(p+16,load64(e+224));
    if load64(e+152) {en_clear(e,p);}
    let sky=en_sky(e);
    if load64(p+168) && (draws || sky) {en_pin(load64(p+168),serial);}
    while i<draws {
        let cmd=load64(p+72)+i*40;let a=load64(cmd+8);let t=load64(cmd+16);
        en_pin(a,serial);
        if t {
            let k=0;
            while k<24 {
                let map=load64(t+k);if map {en_pin(map,serial);}k=k+8;
            }
        }
        mask=mask|(1<<load64(cmd));triangles=triangles+load64(a+16)/3*load64(cmd+32);
        i=i+1;
    }
    if load64(p+112) {
        let filters=3;if engine_backend(e)==ENGINE_SOFTWARE {filters=1;}
        if load64(e+7600) {
            filters=1;if load64(e+7608)+1==load64(e+7600) {filters=4;}
        }
        mask=mask|64;draws=draws+filters;triangles=triangles+filters;
    }
    // Sky and post share the fullscreen uniform block. Sky precedes the
    // depth pass so the transmission copy includes the actual background.
    en_stat(e,ENGINE_BATCHES,draws+sky);en_stat(e,ENGINE_PASSES,mask|(sky<<ENGINE_SKY_PASS));
    if sky {triangles=triangles+1;mask=mask|64;}
    en_stat(e,ENGINE_TRIANGLES,triangles);en_stat(e,ENGINE_INSTANCES,load64(p+48));
    let dirty=0;i=0;
    while i<8 {
        if mask&(1<<i) {
            let dst=e+3072+i*256;let scratch=e+7168;
            en_uniform(e,i,scratch);
            if !(load64(p+152)&(1<<i)) || !en_equal(dst,scratch,256) {
                en_copy(dst,scratch,256);dirty=dirty|(1<<i);en_inc(e,ENGINE_UNIFORM_BYTES,256);
            }
        }
        i=i+1;
    }
    if load64(p+80) && !(load64(p+152)&256) {
        dirty=dirty|256;en_inc(e,ENGINE_UNIFORM_BYTES,128);
        if load64(e+6936) {dirty=dirty|1024;en_inc(e,ENGINE_UNIFORM_BYTES,128);}
    }
    store64(p+128,dirty|(sky<<9));store64(p+152,mask|dirty|load64(p+152));return 1;
}
fn en_op(p,asset,create) {
    let count=load64(p+96);let op=load64(p+88)+count*16;
    store64(op,asset);store64(op+8,create);store64(p+96,count+1);
    store64(asset+96,create);return 1;
}
// CPU data survives evictions and device loss. Only the current
// working set is pinned. Evict cold buffers before allocating replacements.
fn en_budget(e) {
    let p=engine_packet(e);let serial=load64(e+160);let table=0;
    // Frame and light blocks, white 2D and inactive 3D bindings.
    let used=load64(e)*80+9*256+32+4+1;
    if load64(e+7136) {used=used+en_vol_bytes-1;}
    let area=engine_width(e)*engine_height(e);
    if load64(e+7600) {
        if engine_backend(e)==ENGINE_GL {used=used+area*16;}
        else {used=used+area*8;}
    }
    // Browser targets use a depth buffer and the canvas colour attachment.
    if engine_backend(e)==ENGINE_GL {used=used+area*8;}else {used=used+area*4;}
    if load64(p+24) {used=used+load64(p+24)*load64(p+24)*8;}
    if load64(p+112) {
        if engine_backend(e)==ENGINE_GL {used=used+area*8;}
        else {used=used+area*4;}
        used=used+area*4*load64(p+192);
        let small=((engine_width(e)+3)/4)*((engine_height(e)+3)/4);
        used=used+small*(8+8*load64(p+192));
        if engine_backend(e)==ENGINE_GL {used=used+small*8;}
    }
    if load64(p+176) {used=used+area*4*(1+load64(p+192));}
    if load64(p+208) {used=used+((engine_width(e)+1)/2)*((engine_height(e)+1)/2)*12;}
    let needed=used;
    while table<2 {
        let i=1;
        while i<=load64(e+112+table*16) {
            let a=load64(e+72+table*16)+i*128;
            let size=load64(a+8+table*40);
            if load64(a+96)&2 {
                needed=needed+size;used=used+size;
            }else if load64(a+96) {used=used+size;}
            i=i+1;
        }
        table=table+1;
    }
    let limit=load64(e+344);
    let fits=!limit || needed<=limit;
    let stage=0;
    while stage<2 {
        table=0;
        while table<2 {
            let i=1;
            while i<=load64(e+112+table*16) {
                let a=load64(e+72+table*16)+i*128;
                if !stage && (load64(a+96)&2) {
                    store64(a+96,load64(a+96)&1);
                    if fits {store64(a+88,serial);}
                }
                let age=serial-load64(a+88);
                if fits && !stage && age && load64(a+96) && (age>load64(e+352) || (limit && used>limit)) {
                    en_op(p,a,0);used=used-load64(a+8+table*40);en_inc(e,ENGINE_RETIRED,1);
                }
                if stage && !age {
                    let changed=!table && load64(a+32)==4;
                    if load64(a+96) && !changed {en_inc(e,ENGINE_CACHE_HITS,1);}else {
                        en_op(p,a,1);
                        if changed {store64(a+32,3);}
                        if !table {en_inc(e,ENGINE_GEOMETRY_BYTES,load64(a+8));}
                        else {en_inc(e,ENGINE_TEXTURE_BYTES,load64(a+8));}
                    }
                }
                i=i+1;
            }
            table=table+1;
        }
        if !fits {return 0;}
        stage=stage+1;
    }
    en_stat(e,ENGINE_RESIDENT_BYTES,used);
    en_stat(e,ENGINE_GPU_BYTES,used);
    en_stat(e,ENGINE_INSTANCE_BYTES,engine_stat(e,ENGINE_PACKED_BYTES));
    en_stat(e,ENGINE_UPLOAD_BYTES,engine_stat(e,ENGINE_GEOMETRY_BYTES)+engine_stat(e,ENGINE_TEXTURE_BYTES)+
        engine_stat(e,ENGINE_INSTANCE_BYTES)+engine_stat(e,ENGINE_UNIFORM_BYTES));
    return 1;
}
// Call after releasing device objects, or after a device is lost.
fn en_invalidate(e) {
    if !e {return 0;}
    if engine_pass_packet(e) {ep_invalidate(engine_pass_packet(e));}
    let table=0;
    while table<2 {
        let i=1;
        while i<=load64(e+112+table*16) {
            let a=load64(e+72+table*16)+i*128;
            en_vec(a+96,0,0,0);i=i+1;
        }
        table=table+1;
    }
    en_reset_budget(e);store64(engine_packet(e)+152,0);store64(e+360,0);
    en_stat(e,ENGINE_RESIDENT_BYTES,0);
    store64(e+6888,0);return en_change(e,1);
}
// The retained pass mask describes the plan. Work counters describe the
// actual submission, so a presentation-only frame executes no triangles.
fn en_reuse_image(e) {
    en_stat(e,ENGINE_TRIANGLES,0);en_stat(e,ENGINE_DRAW_CALLS,0);return 1;
}
fn en_schedule(e,coarse,hidden) {
    let p=engine_packet(e);let root=load64(e+64);
    store64(p+96,0);store64(p+64,0);
    let visible=load64(p+144);
    if load64(e+152)&3 {
        let prior=visible;visible=en_visibility(e);
        if visible<prior && !engine_stat(e,ENGINE_BUDGET_STEPS) {
            let quality=en_scene_quality(e);en_reset_budget(e);
            // Lifting a memory cap can restore details culled by the
            // previous plan. Resolve them before packing this frame.
            if en_scene_quality(e)!=quality {visible=en_visibility(e);}
        }
    }
    else {
        en_stat(e,ENGINE_VISIBLE,visible);en_stat(e,ENGINE_CULLED,load64(root+320)-visible);
        en_stat(e,ENGINE_COARSE,coarse);en_stat(e,ENGINE_OCCLUDED,hidden);
    }
    en_defaults(e,visible);
    let total=en_shadows(e,visible);if total<0 {return 0;}
    if (load64(e+152)&11) || load64(p+120) || load64(p+216) {
        en_pack(e,total);
    }else {store64(p+48,total);}
    if load64(e+152) || load64(p+120) || load64(p+216) {
        en_commands(e,visible,total);
    }else {
        // The only transient commands are the shadow and reflection
        // refreshes at the head. All subsequent idle frames reuse the list.
        let base=load64(p+72);let i=0;
        while i<load64(p+80) && (!load64(base+i*40) || load64(base+i*40)==7) {i=i+1;}
        if i {
            let count=load64(p+80)-i;
            en_copy(base,base+i*40,count*40);store64(p+80,count);
        }
    }
    en_describe(e);
    if !en_vol_plan(e) {return 0;}
    let backend=engine_backend(e);
    if backend>=ENGINE_GL && backend<=ENGINE_WEBGPU {
        if !en_budget(e) {
            // No device operation was issued. Keep resident handles intact
            // and resend the uncommitted instance and uniform ranges later.
            store64(p+152,0);store64(e+360,0);en_reproject(e,1);return -1;
        }
    }else {en_stat(e,ENGINE_UNIFORM_BYTES,0);}
    store64(e+152,0);store64(e+464,0);return 1;
}
fn en_begin_plan(e) {
    let p=engine_packet(e);
    if load64(e+152) {store64(p+200,0);}else {store64(p+200,load64(p+200)+1);}
    if load64(e+504) {en_quality(e,load64(e+504)-1);}
    render__view_zero(engine_stats(e),256);en_vec(e+17224,0,0,0);
    // A collision query may already have resolved this frame's poses.
    en_stat(e,ENGINE_TRANSFORMS,load64(e+17368));en_stat(e,ENGINE_BOUNDS,load64(e+17376));
    store64(e+17368,0);store64(e+17376,0);
    store64(e+160,load64(e+160)+1);
    return en_world(e) && en_follow(e);
}
fn en_plan(e) {return en_begin_plan(e) && en_plan_raster(e);}
fn en_plan_raster(e) {
    let p=engine_packet(e);
    // A film exposure has its own counters and does not replace the
    // interactive draw list. Keep the list's two retained counts with it.
    let coarse=load64(e+8072);let hidden=load64(e+8080);
    if engine_pass_packet(e) {
        let ok=ep_plan(e,engine_pass_packet(e),coarse);
        store64(e+8072,engine_stat(e,ENGINE_COARSE));return ok;
    }
    let steps=0;
    while 1 {
        let ok=en_schedule(e,coarse,hidden);
        if ok>=0 {
            if ok {
                store64(e+8072,engine_stat(e,ENGINE_COARSE));
                store64(e+8080,engine_stat(e,ENGINE_OCCLUDED));
            }
            return ok;
        }
        let q=en_scene_quality(e);
        let drop_probe=load64(e+6912)==1;
        if !drop_probe && (!q || load64(e+184)!=ENGINE_ADAPTIVE) {return 0;}
        // Keep transform/refit counts and one frame serial. No GPU work
        // has been submitted, so only the accepted plan counts as traffic.
        render__view_zero(engine_stats(e)+16,240);
        steps=steps+1;en_stat(e,ENGINE_BUDGET_STEPS,steps);
        if drop_probe {
            store64(p+168,0);store64(e+6912,3);
        }else {en_quality(e,q-1);store64(e+6856,q);}
    }
    return 0;
}
