import "scene.flex";
import "fps.flex";

// Per-frame counters. GPU bytes are owned vertex, texture, instance and
// render-target storage, excluding driver metadata and the swap chain.
global ENGINE_TRANSFORMS=0;
global ENGINE_BOUNDS=1;
global ENGINE_TESTED=2;
global ENGINE_VISIBLE=3;
global ENGINE_CULLED=4;
global ENGINE_OCCLUDED=5;
global ENGINE_COARSE=6;
global ENGINE_DRAW_CALLS=7;
global ENGINE_TRIANGLES=8;
global ENGINE_INSTANCES=9;
global ENGINE_UPLOAD_BYTES=10;
global ENGINE_GPU_BYTES=11;
global ENGINE_FRAME_US=12;
global ENGINE_PLAN_US=13;
global ENGINE_PASSES=14;
global ENGINE_RETIRED=15;
global ENGINE_INSTANCE_BYTES=16;
global ENGINE_GEOMETRY_BYTES=17;
global ENGINE_CACHE_HITS=18;
global ENGINE_GROUPS_CULLED=19;
global ENGINE_RESIDENT_BYTES=20;
global ENGINE_FALLBACKS=21;
global ENGINE_SHADOW_UPDATES=22;
global ENGINE_TEXTURE_BYTES=23;
global ENGINE_BATCHES=24;
global ENGINE_UPDATED_RANGES=25;
global ENGINE_DISPATCHES=32;
global ENGINE_AS_BUILDS=33;
global ENGINE_PRESENT_BYTES=34;
global ENGINE_RAY_WIDTH=35;
global ENGINE_RAY_HEIGHT=36;

fn en_axis(b,x,y,z) {return (load64(b)*x+load64(b+24)*y+load64(b+48)*z)/1000000;}
fn en_dot(v,x,y,z) {return (load64(v)*x+load64(v+8)*y+load64(v+16)*z)/1000000;}
fn en_identity(b) {
    en_vec(b,1000000,0,0);en_vec(b+24,0,1000000,0);en_vec(b+48,0,0,1000000);return b;
}
// Right-handed Rz Ry Rx. The parent rotates the child's local axes and
// rotates and scales its offset about the parent origin.
fn en_rotation(b,x,y,z) {
    if !x && !y && !z {return en_identity(b);}
    let a=fixed3_cos(x);let s=fixed3_sin(x);
    let c=fixed3_cos(y);let d=fixed3_sin(y);
    let f=fixed3_cos(z);let g=fixed3_sin(z);
    en_vec(b,f*c/1000000,g*c/1000000,-d);
    en_vec(b+24,(f*d*s/1000000-g*a)/1000000,(g*d*s/1000000+f*a)/1000000,c*s/1000000);
    en_vec(b+48,(f*d*a/1000000+g*s)/1000000,(g*d*a/1000000-f*s)/1000000,c*a/1000000);
    return b;
}
fn en_transform_axis(n,k,x,y,z) {
    return load64(n+128+k)+en_axis(n+152+k,x,y,z)*load64(n+224)/1000;
}
// Close-up meshes can opt into fractional GPU placement. The free-list word
// of a live node holds local XYZ offsets (10 bits each, micrometres) and
// inherited world remainders (11 bits each, 2 micrometres). Zero means off.
// Integer scene coordinates, bounds and their existing 3 mm margin stay intact.
fn engine_submm_offset(e,id,x,y,z) {
    let n=en_node(e,id);
    if !n || x< -500 || x>500 || y< -500 || y>500 || z< -500 || z>500 {return 0;}
    let local=(x+512)|((y+512)<<10)|((z+512)<<20);
    if (load64(n+392)&0x3fffffff)==local {return 1;}
    store64(n+392,local);en_mark(n,1);return en_change(e,1);
}
fn en_submm_pose(n,parent) {
    let local=load64(n+392)&0x3fffffff;let inherited=load64(parent+392);
    if !local && !inherited {store64(n+392,0);return 0;}
    let x=load64(n+64)*1000;let y=load64(n+72)*1000;let z=load64(n+80)*1000;
    if local {
        x=x+(local&1023)-512;y=y+((local>>10)&1023)-512;z=z+(local>>20)-512;
    }
    let packed=local;let i=0;
    while i<3 {
        let k=i*8;let shift=30+i*11;
        let delta=en_axis(parent+152+k,x,y,z)*load64(parent+224)/1000;
        delta=delta-(load64(n+128+k)-load64(parent+128+k))*1000;
        if inherited {delta=delta+(((inherited>>shift)&2047)-1024)*2;}
        packed=packed|((1024+render__limit(delta/2,-750,750))<<shift);
        i=i+1;
    }
    store64(n+392,packed);return 1;
}
fn en_pose(e,n) {
    store64(n+464,0);
    let parent=load64(n+8);let local=e+7168;
    let scale=load64(parent+224)*load64(n+112)/1000;
    if scale<1 || scale>1000000 {return 0;}
    store64(n+224,scale);
    en_rotation(local,load64(n+88),load64(n+96),load64(n+104));
    let k=0;
    while k<24 {
        let v=en_transform_axis(parent,k,load64(n+64),load64(n+72),load64(n+80));
        if !en_coord(v) {return 0;}
        store64(n+128+k,v);
        let b=local+k*3;
        let j=0;
        while j<24 {
            store64(n+152+k*3+j,en_axis(parent+152+j,load64(b),load64(b+8),load64(b+16)));
            j=j+8;
        }
        k=k+8;
    }
    if load64(parent+392) || load64(n+392) {en_submm_pose(n,parent);}
    // Bound drift through deep chains without changing the saved local pose.
    if !fixed3_normalize(n+152) {return 0;}
    fixed3_cross(n+200,n+152,n+176);
    if !fixed3_normalize(n+200) {return 0;}
    fixed3_cross(n+176,n+200,n+152);
    let mesh=en_mesh(e,load64(n+40));
    if mesh {
        let r=(load64(mesh+64)*scale+999)/1000;
        if r>200000000 {return 0;}
        store64(n+264,r+3+r/100000);k=0;
        while k<24 {
            let v=en_transform_axis(n,k,load64(mesh+40),load64(mesh+48),load64(mesh+56));
            if !en_coord(v) {return 0;}
            store64(n+240+k,v);k=k+8;
        }
    }
    store64(n+232,load64(e+144));en_inc(e,ENGINE_TRANSFORMS,1);return 1;
}
// Conservative world AABB of this mesh alone, shared by collision,
// lighting and ray queries. The hierarchy uses looser subtree bounds.
fn en_mesh_extent(dst,n,mesh) {
    let packed=load64(mesh+24);let scale=load64(n+224)<<(packed>>60&15);
    let x=packed&1048575;let y=(packed>>20)&1048575;let z=(packed>>40)&1048575;
    let k=0;
    while k<24 {
        let b=n+152+k;
        let half=(render__abs(load64(b))*x+render__abs(load64(b+24))*y+
                  render__abs(load64(b+48))*z+999999)/1000000;
        half=(half*scale+999)/1000+2;
        store64(dst+k,load64(n+240+k)-half);store64(dst+24+k,load64(n+240+k)+half);
        k=k+8;
    }
    return 1;
}
fn en_bounds(e,n) {
    store64(n+472,0);
    let count=0;let k=0;let keep=load64(n+56)&ENGINE_NO_CULL;
    if load64(n+40) {
        while k<24 {
            store64(n+272+k,load64(n+240+k)-load64(n+264));
            store64(n+296+k,load64(n+240+k)+load64(n+264));k=k+8;
        }
        count=1;
    }
    let child=load64(n+16);
    while child {
        if load64(child+320) {
            k=0;
            while k<24 {
                let lo=load64(child+272+k);let hi=load64(child+296+k);
                if !count || lo<load64(n+272+k) {store64(n+272+k,lo);}
                if !count || hi>load64(n+296+k) {store64(n+296+k,hi);}
                k=k+8;
            }
            count=count+load64(child+320);keep=keep|load64(child+376);
        }
        child=load64(child+24);
    }
    if load64(n+56)&ENGINE_HIDDEN {count=0;}
    store64(n+320,count);store64(n+376,keep);store64(n+120,0);
    en_inc(e,ENGINE_BOUNDS,1);return 1;
}
// Iterative pre-order pose update and post-order bounds refit. Clean
// branches cost a flag test. An unchanged frame skips even the root.
fn en_world(e) {
    let n=load64(e+64);
    if !load64(n+120) {return 1;}
    if load64(e+152)&1 {store64(e+17360,0);store64(e+7144,1);}
    while n {
        if load64(n+120)&1 && !en_pose(e,n) {return 0;}
        let child=load64(n+16);
        while child && !load64(child+120) && !(load64(n+120)&1) {child=load64(child+24);}
        if child {
            if load64(n+120)&1 {store64(child+120,3);}
            n=child;
        }else {
            let next=0;
            while n && !next {
                en_bounds(e,n);next=load64(n+24);n=load64(n+8);
                while next && !load64(next+120) && !(load64(n+120)&1) {next=load64(next+24);}
            }
            if next && (load64(n+120)&1) {store64(next+120,3);}
            n=next;
        }
    }
    return 1;
}
// Borrowed XYZ after the latest successful update or render.
fn engine_world_position(e,id) {
    let n=en_node(e,id);if n {return n+128;}return 0;
}
fn engine_world_basis(e,id) {
    let n=en_node(e,id);if n {return n+152;}return 0;
}
// A borrowed view drives both floating-point shaders and integer culling.
// Check the latter's input ranges before performing products or divisions.
fn en_valid_view(v) {
    let i=0;
    while i<64 {
        if (load8(v+i+3)&127)==127 && (load8(v+i+2)&128) {return 0;}
        i=i+4;
    }
    i=0;
    while i<24 {
        if !en_coord(load64(v+64+i)) || !en_coord(load64(v+88+i)) ||
           !en_coord(load64(v+112+i)/1000000) {return 0;}
        i=i+8;
    }
    let axis=v+136;
    while axis<v+208 {
        let x=load64(axis);let y=load64(axis+8);let z=load64(axis+16);
        if x< -1001000 || x>1001000 || y< -1001000 || y>1001000 ||
           z< -1001000 || z>1001000 || render__abs(en_dot(axis,x,y,z)-1000000)>2500 {return 0;}
        let b=v+136;
        while b<axis {if render__abs(en_dot(b,x,y,z))>2500 {return 0;}b=b+24;}
        axis=axis+24;
    }
    return 1;
}
fn engine_view(e,view) {
    if !e || !view || render_view_width(view)!=engine_width(e) ||
       render_view_height(view)!=engine_height(e) || !en_valid_view(view) {return 0;}
    if render_view_proj(view)==RENDER_PROJ_ORTHO_BOX {
        let i=264;
        while i<=280 {if load64(view+i)<1 || load64(view+i)>1000000000 {return 0;}i=i+8;}
    }else if render_view_proj(view)<0 || render_view_proj(view)>1 ||
       render_view_focal(view)<1000 || render_view_focal(view)>10000000 || load64(view+232)<1 ||
       load64(view+240)<=load64(view+232) || load64(view+240)>1000000000 ||
       render_view_distance(view)<1 || render_view_distance(view)>1000000000 {return 0;}
    // An explicit camera takes over from a tracked subject.
    store64(e+7904,0);store64(e+7960,0);
    let f=load64(e+17344);if f {store64(f+128,1);}
    if !en_equal(view,e+1024,296) {
        en_copy(e+1024,view,296);store64(e+6848,load64(e+6848)+1);en_revision(e,2);
    }
    return 1;
}
// Preserve vertical field of view, camera basis, pan and projection mode.
fn engine_resize(e,w,h) {
    if !e || !en_dimensions(w,h) {return 0;}
    store64(e+17272,0);
    return en_sensor(e,w,h,w,h);
}
fn en_sensor(e,w,h,dw,dh) {
    let display=dw!=load64(e+17328) || dh!=load64(e+17336);
    if w==engine_width(e) && h==engine_height(e) {
        if !display {return 1;}
        store64(e+17328,dw);store64(e+17336,dh);
        return en_reproject(e,2);
    }
    let old=e+1024;let v=e+1536;en_copy(v,old,296);
    if render_view_proj(old)==RENDER_PROJ_ORTHO_BOX {
        let half=en_max(1,load64(v+272)*w/h);
        if !render_orthographic_view(v,v+88,v+136,half,load64(v+272),load64(v+280)) {return 0;}
        store64(v+264,half);
    }else {
        // Only the horizontal projection changes. Rebuilding the camera
        // from rounded millimetres can lose a close-up's direction.
        let k=0;let tx=0;let sx=render_view_focal(old)*h/w;
        while k<24 {
            let r=load64(v+136+k);
            render_float(v+k*2,r*sx,1000000000000);
            tx=tx+r*load64(v+64+k);k=k+8;
        }
        render_float(v+48,-(tx/1000000)*sx,1000000000);
    }
    store64(v+208,w);store64(v+216,h);en_copy(old,v,296);
    store64(e+8,w);store64(e+16,h);store64(engine_packet(e),w);store64(engine_packet(e)+8,h);
    store64(e+17328,dw);store64(e+17336,dh);
    store64(e+7528,0);en_reset_budget(e);
    if display || !load64(e+17272) {
        if load64(e+384) {store64(e+464,1);}
        en_free_buffers(e);return en_reproject(e,2);
    }
    // World-space software shadow maps do not depend on sample density.
    en_free_image(e);
    return en_reproject(e,2);
}
// Only engine_fit opts into a lower resolution. Use the same rounding
// when the device first reports its limit and on later window polls.
fn en_fit_pixels(e,w,h,dw,dh) {
    let cap=load64(e+17264);
    if load64(e+184)==ENGINE_ADAPTIVE && cap>0 && w*h>cap && w*h<=4*cap {
        let scale=fixed3_root(cap*10000000000/(w*h));
        w=en_max(1,w*scale/100000);h=en_max(1,h*scale/100000);
    }
    if !en_sensor(e,en_min(w,64*h),en_min(h,64*w),dw,dh) {return 0;}
    store64(e+17272,1);return 1;
}
// Fit an interactive backing image to the display. Pixel dimensions on
// the engine always denote the image actually used for picking and I/O.
// Explicit resize and offscreen captures do not use this preview policy.
fn engine_fit(e,w,h) {
    if !engine_running(e) || !en_dimensions(w,h) {return 0;}
    let scale=1000000;let quality=engine_quality(e);
    if load64(e+504) {quality=load64(e+504)-1;}
    if engine_backend(e)==ENGINE_SOFTWARE && !load64(e+17168) && w*h>144000 {
        scale=fixed3_root(144000000000000000/(w*h));
    }
    // Let the budget scheduler keep its chosen ceiling. Reallocating on
    // each memory step would reset that ceiling and cause oscillation.
    // Ray previews vary the internal sampling grid instead. Picking,
    // temporal history and presentation stay in display coordinates.
    let probing=!load64(e+160) && !load64(e+32) &&
                (load64(e+17280) || engine_backend(e)==ENGINE_GL || engine_backend(e)==ENGINE_RDNA);
    if !probing && !load64(e+17168) && load64(e+184)==ENGINE_ADAPTIVE && !load64(e+6856) && quality<2 && w*h>230400 {
        if quality==1 {scale=scale*17/20;}else {scale=scale*2/3;}
    }
    let iw=en_max(1,(w*scale+500000)/1000000);let ih=en_max(1,(h*scale+500000)/1000000);
    return en_fit_pixels(e,iw,ih,w,h);
}
fn engine_camera(e,ex,ey,ez,tx,ty,tz,focal,near,far) {
    if !e || !en_coord(ex) || !en_coord(ey) || !en_coord(ez) ||
       !en_coord(tx) || !en_coord(ty) || !en_coord(tz) {return 0;}
    let v=e+1536;render_view_init(v);
    let dx=tx-ex;let dy=ty-ey;let dz=tz-ez;let up=1000000;let uz=0;
    let largest=en_max(render__abs(dx),en_max(render__abs(dy),render__abs(dz)));
    if !largest {return 0;}
    if !dx && !dz {up=0;uz= -1000000;if dy>0 {uz=1000000;}}
    let sc=1;if largest<1000 {sc=1000000/largest;}
    if !render_view_look_at_xyz(v,ex,ey,ez,ex+dx*sc,ey+dy*sc,ez+dz*sc,
        0,up,uz,engine_width(e),engine_height(e),focal,near,far) {return 0;}
    if sc!=1 {en_vec(v+88,tx,ty,tz);store64(v+256,render_view_distance(v)/sc);}
    return engine_view(e,v);
}
fn engine_ortho(e,x,y,z,dx,dy,dz,half_height,depth) {
    if !e || !en_coord(x) || !en_coord(y) || !en_coord(z) || !en_coord(dx) || !en_coord(dy) || !en_coord(dz) ||
       half_height<1 || half_height>100000000 || depth<1 || depth>100000000 {return 0;}
    let v=e+1536;render_view_init(v);
    let w=engine_width(e);let h=engine_height(e);
    let largest=en_max(render__abs(dx),en_max(render__abs(dy),render__abs(dz)));
    if !largest {return 0;}
    let sc=en_max(1,1000000/largest);
    if !render_view_ortho(v,x,y,z,dx*sc,dy*sc,dz*sc,en_max(1,half_height*w/h),half_height,depth,w,h,RENDER_UP_Y) {return 0;}
    return engine_view(e,v);
}
// Absolute Y-up orbit in millidegrees. Zero yaw faces the origin from +Z.
// Use the separate render_orbit controller below for drag/pan history.
fn engine_orbit_camera(e,x,y,z,yaw,pitch,distance,focal,near,far) {
    if !e || !en_coord(x) || !en_coord(y) || !en_coord(z) || pitch< -90000 ||
       pitch>90000 || distance<1 || distance>100000000 {return 0;}
    let b=e+7168;let center=en_vec(b+72,x,y,z);let eye=b+96;
    if !render_basis_angles_up(b,yaw%360000,pitch,0,RENDER_UP_Y) ||
       !render_orbit_eye(eye,center,b,distance) {return 0;}
    return engine_camera(e,load64(eye),load64(eye+8),load64(eye+16),x,y,z,focal,near,far);
}
fn engine_orbit(e) {return e+2560;}
// Orbit a live node's world origin. Resolve the target after updating its
// entire parent chain and before visibility, avoiding a one-frame lag.
// Deleting the subject or passing zero freezes the camera at its last pose.
fn engine_track(e,id,yaw,pitch,distance,focal,near,far) {
    if !engine_running(e) {return 0;}
    if !id {store64(e+7904,0);store64(e+7960,0);return 1;}
    if !en_node(e,id) || pitch< -90000 || pitch>90000 || distance<2 || distance>100000000 ||
       focal<1000 || focal>10000000 || near<1 || far<=near || far>1000000000 {return 0;}
    let temp=en_vec(e+7168,id,yaw%360000,pitch);
    en_vec(temp+24,distance,focal,near);store64(temp+48,far);
    if !en_equal(temp,e+7904,56) {en_copy(e+7904,temp,56);en_revision(e,2);}
    return 1;
}
fn engine_subject(e) {if !e {return 0;}return load64(e+7904);}
fn en_follow(e) {
    let a=e+7904;let id=load64(a);
    if !id || !(load64(e+152)&3) {return 1;}
    let n=en_node(e,id);if !n {return 0;}
    // Orbit distances start at two mm. Zero denotes a first-person mount.
    let ok=0;
    if !load64(a+24) {ok=en_fps_apply(load64(e+17344),n);}
    else {
        ok=engine_orbit_camera(e,load64(n+128),load64(n+136),load64(n+144),load64(a+8),load64(a+16),
                               load64(a+24),load64(a+32),load64(a+40),load64(a+48));
    }
    store64(a,id);store64(a+56,!ok);return ok;
}
fn engine_frame_invalid(e) {return load64(load64(e+64)+120)!=0 || load64(e+7960);}
fn engine_use_orbit(e) {
    let v=e+1536;render_view_init(v);
    return render_orbit_sync_view(engine_orbit(e),v,engine_width(e),engine_height(e)) && engine_view(e,v);
}
fn engine_background(e,rgb) {
    if !e || rgb<0 || rgb>0xffffff {return 0;}
    if load64(e+224)!=rgb {store64(e+224,rgb);en_change(e,4);}
    return 1;
}
fn engine_sun(e,x,y,z,ambient,strength) {
    if !e || !en_coord(x) || !en_coord(y) || !en_coord(z) ||
        ambient<0 || ambient>2000 || strength<0 || strength>4000 {return 0;}
    let largest=en_max(render__abs(x),en_max(render__abs(y),render__abs(z)));
    if !largest {return 0;}
    let factor=en_max(1,1000000/largest);
    let p=en_vec(e+7168,x*factor,y*factor,z*factor);
    if !fixed3_normalize(p) {return 0;}
    if !en_equal(p,e+256,24) {en_copy(e+256,p,24);en_change(e,1);}
    if ambient!=load64(e+280) || strength!=load64(e+288) {
        if (strength!=0)!=(load64(e+288)!=0) {store64(e+464,1);}
        store64(e+280,ambient);store64(e+288,strength);en_change(e,4);
    }
    return 1;
}
fn engine_sun_colour(e,rgb) {
    if !e || rgb<0 || rgb>0xffffff {return 0;}
    if rgb!=load64(e+304) {store64(e+304,rgb);en_change(e,4);}
    return 1;
}
// Angular radius in milliradians. Changing the source size affects the
// receiver filter and highlight footprint, not the cached light camera.
fn engine_sun_radius(e,mrad) {
    if !e || mrad<0 || mrad>500 {return 0;}
    if mrad!=load64(e+6896) {store64(e+6896,mrad);en_change(e,4);}
    return 1;
}
// Uniform single scattering. Density is extinction per metre in thousandths.
// The phase asymmetry g is also in thousandths. Zero is isotropic.
fn engine_haze(e,density,forward) {
    if !e || density<0 || density>1000 || forward<0 || forward>900 {return 0;}
    if !density {forward=0;}
    if density==load64(e+7040) && forward==load64(e+7048) {return 1;}
    store64(e+7040,density);store64(e+7048,forward);return en_change(e,4);
}
// Optional near-field indirect light on perspective, floating-point targets.
// Radius in mm, occlusion and diffuse return in thousandths. Radius zero
// restores the inexpensive default contact filter.
fn engine_indirect(e,radius,occlusion,bounce) {
    if !e || radius<0 || radius>100000 || occlusion<0 || occlusion>2000 ||
       bounce<0 || bounce>1000 {return 0;}
    if !radius {occlusion=0;bounce=0;}
    if radius==load64(e+7080) && occlusion==load64(e+7088) && bounce==load64(e+7096) {return 1;}
    en_vec(e+7080,radius,occlusion,bounce);return en_change(e,4);
}
fn en_haze(e) {
    return load64(e+7040) && en_scene_quality(e)==ENGINE_FULL &&
           !render_view_proj(e+1024) && load64(engine_packet(e)+24);
}
fn en_sun_radius(e) {
    let r=load64(e+6896);
    if r<0 {return 35*load64(e+6904);}
    return r;
}
// Four independent light slots. RGB channels are linear energy ratios.
// Position, effective range and luminous radius are in millimetres. A
// zero range or intensity switches the light off without touching geometry.
fn en_emitter(e,index,x,y,z,rgb,range,radius,intensity,axes,normal) {
    if !e || index<0 || index>=4 || !en_coord(x) || !en_coord(y) || !en_coord(z) ||
       rgb<0 || rgb>0xffffff || range<0 || range>100000000 || radius<0 || radius>range ||
       intensity<0 || intensity>16000 {return 0;}
    let p=e+7168;let dst=e+7680+index*56;
    if !intensity || !rgb {range=0;}
    en_vec(p,x,y,z);en_vec(p+24,range,rgb,radius);store64(p+48,intensity);
    let panel=e+5248+index*32;let panels=load64(e+6936)& ~(1<<index);
    if axes && range {panels=panels|(1<<index);}
    if en_equal(dst,p,56) && panels==load64(e+6936) && (!axes || !range || en_equal(panel,axes,32)) {return 1;}
    en_copy(dst,p,56);
    if axes && range {
        en_copy(panel,axes,32);en_copy(e+6944+index*24,normal,24);
        // A negative radius selects the second half of the uniform block.
        radius= -radius;
    }
    store64(e+6936,panels);
    let mask=load64(e+296)& ~(1<<index);
    if range {mask=mask|(1<<index);}
    store64(e+296,mask);
    let light=e+5120+index*32;
    en_f4(light,x,y,z,range,1000);
    en_f4(light+16,(rgb>>16)*intensity,((rgb>>8)&255)*intensity,(rgb&255)*intensity,radius*255,255000);
    let packet=engine_packet(e);store64(packet+152,load64(packet+152)& ~256);
    return en_change(e,4);
}
fn engine_emitter(e,index,x,y,z,rgb,range,radius,intensity) {
    return en_emitter(e,index,x,y,z,rgb,range,radius,intensity,0,0);
}
// One-sided rectangle aimed at a world point. The width and height are
// full dimensions, with roll measured about the viewing direction.
fn engine_softbox(e,index,x,y,z,tx,ty,tz,w,h,roll,rgb,range,intensity) {
    if !e || !en_coord(x) || !en_coord(y) || !en_coord(z) || !en_coord(tx) ||
       !en_coord(ty) || !en_coord(tz) || w<1 || w>100000000 || h<1 || h>100000000 ||
       range<1 || w>range*2 || h>range*2 {return 0;}
    let b=e+7232;let normal=en_vec(b+72,(x-tx)*1000,(y-ty)*1000,(z-tz)*1000);
    if !fixed3_normalize(normal) {return 0;}
    let k=0;
    while k<24 {store64(normal+k,load64(normal+k)*1000);k=k+8;}
    if !render_basis_align_normal_up(b,normal,RENDER_UP_Y) || !render_basis_roll(b,b,roll%360000) {return 0;}
    let axes=b+96;k=0;
    while k<2 {
        let a=b+k*24;let p=axes+k*16;
        en_f4(p,load64(a),load64(a+8),load64(a+16),0,1000000);
        let size=w;if k {size=h;}
        render_float(p+12,size,2000);k=k+1;
    }
    return en_emitter(e,index,x,y,z,rgb,range,en_max(1,(w+h)/4),intensity,axes,b+48);
}
fn engine_light(e,x,y,z,rgb,range) {
    return engine_emitter(e,0,x,y,z,rgb,range,0,1000);
}
fn engine_effects(e,flags,shadow_size,exposure) {
    if !e || flags<0 || flags>15 || exposure<1 || exposure>4000 ||
       shadow_size<0 || shadow_size>4096 || ((flags&ENGINE_SHADOW) && shadow_size<32) {return 0;}
    if load64(e+6904) || flags!=load64(e+168) || shadow_size!=load64(e+336) {
        store64(e+6904,0);
        en_reset_budget(e);
        store64(e+168,flags);store64(e+336,shadow_size);en_change(e,1);
    }
    if exposure!=load64(e+232) {store64(e+232,exposure);en_change(e,4);}
    return 1;
}
// Mark one horizontal surface as a planar reflector. The plane follows its
// node's position and scale. Strength is in thousandths. Zero disables it.
fn engine_reflector(e,id,local_y,strength) {
    if !e || strength<0 || strength>1000 || !en_coord(local_y) {return 0;}
    let n=en_node(e,id);
    if strength && (!n || !load64(n+40)) {return 0;}
    if !strength {id=0;}
    let p=engine_packet(e);let prev=en_node(e,load64(p+240));
    if id==load64(p+240) && strength==load64(p+232) && local_y==load64(p+248) {return 1;}
    en_vec(p+232,strength,id,local_y);en_reset_budget(e);en_change(e,2);
    if prev {store64(prev+232,load64(e+144));}
    if n {store64(n+232,load64(e+144));}
    return 1;
}
fn engine_limits(e,min_millipixels,distance,gpu_bytes,retain_frames) {
    if !e || min_millipixels<0 || min_millipixels>1000000 || distance<0 ||
       distance>1000000000 || gpu_bytes<0 || retain_frames<0 || retain_frames>1000000 {return 0;}
    if gpu_bytes!=load64(e+344) {en_reset_budget(e);store64(e+17264,0);}
    store64(e+344,gpu_bytes);store64(e+352,retain_frames);
    if load64(e+240)==min_millipixels && load64(e+248)==distance {return 1;}
    store64(e+240,min_millipixels);store64(e+248,distance);return en_reproject(e,2);
}
fn en_quality(e,q) {
    store64(e+504,0);
    if load64(e+6856) && load64(e+184)==ENGINE_ADAPTIVE {q=en_min(q,load64(e+6856)-1);}
    store64(e+176,q);
    store64(e+200,0);store64(e+208,0);return 1;
}
fn engine_profile(e,quality,target_us) {
    if !e || quality< -1 || quality>2 || target_us>1000000 {return 0;}
    // A fixed-quality offscreen GL presenter can pace its own submissions.
    // Adaptive quality still requires a positive timing budget.
    if !target_us {
        if quality==ENGINE_ADAPTIVE || engine_backend(e)!=ENGINE_GL || load64(e+48) {return 0;}
    }else if target_us<100 {return 0;}
    let before=en_scene_quality(e);
    store64(e+184,quality);store64(e+192,target_us);store64(e+6856,0);
    if quality==ENGINE_ADAPTIVE {quality=ENGINE_FULL;}
    en_quality(e,quality);
    if before!=quality {en_reproject(e,1);}
    return 1;
}
fn engine_interacting(e,active) {
    if !e {return 0;}
    // A final edit can be a single click with no preceding drag. Explicit
    // rest requests full detail even after several expensive discrete edits.
    if !active && load64(e+184)<0 {store64(e+504,3);}
    store64(e+216,active!=0);
    // Ray previews have their own sampling grid. WebGPU uses completed
    // submissions and Vulkan has synchronous timings, so a pointer press
    // alone is no reason to lower quality on a fast ray device.
    if active && !load64(e+17168) && load64(e+184)<0 && engine_quality(e)>1 {en_quality(e,1);}
    return 1;
}
// Distinguish CPU submission time from the age of unfinished GPU work.
// The latter is a lower bound on queue latency, never a GPU timestamp.
fn engine_work_us(e) {if !e {return 0;}return load64(e+480);}
fn engine_timing(e,us) {return en_frame_timing(e,us,0);}
// Hysteresis keeps isolated slow frames and transient shader compiles
// from toggling quality every frame.
fn en_frame_timing(e,us,queue_us) {
    if !e || us<0 || queue_us<0 {return 0;}
    en_stat(e,ENGINE_FRAME_US,us);us=en_max(us,queue_us);store64(e+480,us);
    if load64(e+184)>=0 {return 1;}
    let q=engine_quality(e);let budget=load64(e+192);
    // Apply timing decisions on the next plan. Picking still refers to
    // the frame just presented, even on a quality transition.
    // A stationary ray sample can deliberately cost more than a moving
    // frame. Changing resolution in response would restart accumulation
    // and can repeatedly toggle the display size on a slow device.
    if !load64(e+216) && (load64(e+17200)>1 || load64(engine_packet(e)+200)>=6) {
        store64(e+200,0);store64(e+208,0);
        if q<2 {store64(e+504,3);}
        return 1;
    }
    if us>budget*6/5 {
        store64(e+208,0);store64(e+200,load64(e+200)+1);
        if q && load64(e+200)>=3 {store64(e+504,q);}
    }else if us<budget*4/5 && (!load64(e+216) || (!load64(e+17280) && engine_stat(e,ENGINE_DISPATCHES))) {
        store64(e+200,0);store64(e+208,load64(e+208)+1);
        if q<2 && load64(e+208)>=12 {store64(e+504,q+2);}
    }else {store64(e+200,0);store64(e+208,0);}
    return 1;
}
