import "world.flex";
import "take.flex";
import "options.flex";
import "../../libs/render/rdna.flex";
import "../../libs/render/rdna_tracks.flex";
import "../../libs/studio/files.flex";

// Project state reused by interactive inspection and offline rendering.
fn orb_project(dir,quality,grid,raster) {
    // 208..255 viewport cache, 256..895 object name pairs, 896..2175
    // track names, 2176..2199 optional full-resolution still buffers,
    // 2200 animated Alembic mapping, 2208 project path and 2216
    // optional per-track geometry cache.
    let c=alloc(2560);store64(c,orbit_world());
    h_assert(load64(c),"scene allocation");
    let mode=RDNA_FILM;if raster {mode=RDNA_PREVIEW;}
    store64(c+8,rdna_create(dir,mode));h_assert(load64(c+8),"renderer initialization");
    store64(c+24,dir);store64(c+32,quality);store64(c+40,grid);
    return c;
}
fn orb_show(c) {
    if !load64(c+48) {store64(c+48,orbit_new(load64(c+24),load64(c+32),load64(c+40)));}
    return load64(c+48);
}
fn orb_project_close(c) {
    if !c {return 0;}
    orb_still_free(c);
    rdna_tracks_drop(load64(c+2216));
    asset_abc_drop(load64(c+2200));
    pilot_take_close(load64(c+192));
    path_look_drop(load64(c+184));path_hdr_drop(load64(c+160));scene_drop(load64(c));orbit_close(load64(c+48));path_asset_drop(load64(c+56));
    rdna_destroy(load64(c+8));
    studio_free(load64(c+64));return syscall(11,c,2560,0,0,0,0);
}
fn orb_import(c,path) {
    let file=0;
    if load64(c+2200) {
        file=asset_abc_snapshot(load64(c+2200),0);h_assert(file,"Alembic first pose");
    }else {
        file=asset_read_ex(path,-1,c+176);if !file {h_die(load64(c+176));}
    }
    let a=path_asset(file);h_assert(a,"device mesh upload failed");
    path_asset_drop(load64(c+56));store64(c+56,a);h_assert(asset_bounds(file,c+80),"asset bounds");asset_free(file);
    return a;
}
// The bind-pose framing stays fixed as an actor walks or deforms. An
// Alembic clip reuses the device mesh within a held pose, even for
// progressive exposures and shutter samples requested at different times.
fn orb_motion_asset(c,us) {
    if !load64(c+136) {return 0;}
    let sec=gas_max(0,us)*65536/1000000;let key=sec;let reader=load64(c+2200);
    if reader {key=asset_abc_index(reader,sec);}
    if key==load64(c+152) {return 1;}
    let file=0;
    if reader {file=asset_abc_snapshot(reader,key);h_assert(file,"Alembic pose");}
    else {
        file=asset_read_pose_ex(load64(c+136),-1,load64(c+144),sec,c+176);
        if !file {h_die(load64(c+176));}
    }
    let a=path_asset(file);h_assert(a,"pose upload");asset_free(file);
    path_asset_drop(load64(c+56));store64(c+56,a);store64(c+152,key);return 1;
}
fn orb_inputs(c,argc,argv) {
    store64(c+2208,b_option(argc,argv,"--scene","build/orbit/untitled.studio"));
    let path=b_option(argc,argv,"--asset",0);
    let flight=b_option(argc,argv,"--flight",0);
    h_assert(flight || !pilot_impact_option(argc,argv),"--impact requires a flight recording");
    if flight {
        h_assert(!path && !orb_flag(argc,argv,"--scene") && !orb_flag(argc,argv,"--edit"),"a flight is a separate camera source");
        let take=pilot_take_open(flight);h_assert(take,"invalid flight recording or simulation checksum mismatch");
        h_assert(pilot_impact_args(load64(take+16),argc,argv,0),"impact cache, grid or preload budget");
        store64(c+192,take);store64(c+200,pilot_rig(b_option(argc,argv,"--rig","chase")));
    }
    if orb_flag(argc,argv,"--animation") {
        h_assert(path,"--animation requires --asset");
        store64(c+136,path);store64(c+144,orb_arg(argc,argv,"--animation","0"));store64(c+152,-1);
        if ax_ext(path,".abc") {
            let r=asset_abc_reader(path);
            h_assert(r && !load64(c+144),"expected Flexscript Alembic cache and animation 0");
            store64(c+2200,r);store64(c+152,0);
        }
    }
    if path {orb_import(c,path);orb_motion_asset(c,0);}
    let hdr=b_option(argc,argv,"--hdri",0);
    if hdr {
        let map=path_hdr_open(hdr,orb_arg(argc,argv,"--hdr-gain","4096"));h_assert(map,"HDR environment load");store64(c+160,map);
    }
    return 1;
}
fn orb_product(c,w,us) {
    scene_reset(w);store64(w+280,us/1000);
    let a=load64(c+56);let b=c+80;let first=path_asset_bind(w,a);
    let r=0;let k=0;
    while k<24 {
        r=gas_max(r,load64(b+k+24)-load64(b+k));k=k+8;
    }
    let scale=gas_min(65536*1000,65536*131072/gas_max(1,r));h_assert(scale>0,"asset extent too large");
    let x=(load64(b)+load64(b+24))*scale>>17;let y=(load64(b+8)+load64(b+32))*scale>>17;
    let z=(load64(b+16)+load64(b+40))*scale>>17;
    h_assert(path_asset_instance(w,a,first,-x,-y,-z,0,0,0,scale),"asset instance");
    scene_environment(w,1,sc_rgb(2510,2480,2770));
    scene_sun(w,-3,6,5,sc_rgb(4096,3740,3100),5990,4100);
    scene_sun(w,4,2,-3,sc_rgb(1600,2620,4096),8270,1900);
    let angle=(us%12000000)*6283185/12000000;
    h_assert(cine_look(w,sc_sin(angle)*4,12500,sc_cos(angle)*4,0,0,0,0,37300,0,0),"product camera");
    return 4096;
}
fn orb_edit_camera(w,state) {
    let a=studio_camera(state);
    return cine_look(w,load64(a),load64(a+8),load64(a+16),load64(a+24),load64(a+32),load64(a+40),
        studio_roll(state),load64(a+48),studio_focus(state),studio_fstop(state));
}
fn orb_edit_mesh(c,w,p,paint,state,id) {
    let a=load64(c+56);let x=load64(p+8);let y=load64(p+16);let z=load64(p+24);
    let rx=load64(p+32);let ry=load64(p+40);let rz=load64(p+48);let scale=load64(p+56);
    if studio_linked(state,id) {
        let tracks=load64(c+2216);a=rdna_track_asset(tracks,id);
        let first=rdna_track_bind(tracks,state,id,w);
        let o=path_asset_instance(w,a,first,x,y,z,rx,ry,rz,scale);
        h_assert(o,"linked mesh or material table full");return o;
    }
    if a {
        // Keep all texture bindings. Tint each base colour independently.
        let first=path_asset_bind(w,a);h_assert(first,"material table full");
        let i=0;
        while i<load64(a) {
            let m=load64(w+568)+(first+i)*96;let rgb=load64(m);
            store64(m,sc_rgb((rgb&65535)*load64(p+80)>>12,((rgb>>16)&65535)*load64(p+88)>>12,
                            (rgb>>32)*load64(p+96)>>12));
            let k=0;
            while k<24 {
                // Leave the imported differences between materials intact
                // until the corresponding control is edited.
                if load64(p+104+k)!=load64(a+40+k) {store64(m+8+k,load64(p+104+k));}
                k=k+8;
            }
            i=i+1;
        }
        let o=path_asset_instance(w,a,first,x,y,z,rx,ry,rz,scale);
        h_assert(o,"studio asset instance");return o;
    }
    let base=orb_palette(w);
    sc_words(load64(w+568)+(base+10)*96,load64(w+568)+paint*96,32);
    let o=scene_instance(w,load64(orb_show(c)+8),0,x,y,z,scale);
    h_assert(o,"studio courier");scene_rotate(o,rx,ry,rz);store64(o+248,base-1);
    ship_exhaust(w,o,2440);return o;
}
fn orb_edit_item(c,w,p,marker,state,id) {
    let kind=load64(p);let x=load64(p+8);let y=load64(p+16);let z=load64(p+24);
    let rgb=sc_rgb(load64(p+80),load64(p+88),load64(p+96));
    let m=scene_material(w,rgb,load64(p+104),load64(p+112),load64(p+120));let o=0;
    if kind==4 {return orb_edit_mesh(c,w,p,m,state,id);}
    if kind==1 {o=scene_sphere(w,m,x,y,z,load64(p+56));}
    else if kind==2 {
        o=scene_box(w,m,x,y,z,load64(p+56),load64(p+64),load64(p+72));
        scene_rotate(o,load64(p+32),load64(p+40),load64(p+48));
    }else {
        let info=studio_light_info(state,id);let radius=0;let light=0;
        if info {radius=load64(info+264);}
        if info && load64(info+256)==2 {
            light=scene_sun(w,x,y,z,rgb,load64(p+120),radius);
        }else {
            light=scene_bulb(w,x,y,z,rgb,load64(p+120),radius);
            if marker {o=scene_sphere(w,m,x,y,z,5120);store64(o+24,1);}
        }
        if info && light && load64(info+312) && rdna_mode(load64(c+8))==RDNA_FILM {
            scene_caustics(w,light,load64(info+272),load64(info+280),load64(info+288),
                load64(info+296),load64(info+304),load64(info+312),load64(info+320));
        }
    }
    return o;
}
// Include the track number so duplicates with the same display name always
// have distinct mattes. The renderer borrows the table through EXR export.
fn orb_track_names(c,w,state) {
    let pairs=c+256;let count=load64(w+704);let i=1;
    h_assert(count<=8,"background name capacity");
    if count {sc_words(pairs,load64(w+696),count*16);}
    while i<=studio_count(state) {
        let text=c+896+(i-1)*40;
        store8(text,84);label_dec(text+1,i,2);store8(text+3,46);
        label_copy_text(text+4,stu_name(state,i),36);
        store64(pairs+count*16,1048576+i);store64(pairs+count*16+8,text);
        count=count+1;i=i+1;
    }
    return scene_names(w,pairs,count);
}
fn orb_document(c,state,us,old,pick) {
    let w=load64(c);
    let tracks=load64(c+2216);
    if stu_has_links(state) && !tracks {
        tracks=rdna_tracks_create(load64(c+2208));
        if !tracks {return stu_note(state,"Cannot open project directory");}
        store64(c+2216,tracks);
    }
    if tracks && !rdna_tracks_seek(tracks,state,us) {
        let link=studio_linked(state,load64(tracks+16));
        if link {h_print(2,h_cat3("Cannot load linked asset ",link,"\n"));}
        return stu_note(state,"Check linked mesh files");
    }
    if studio_showcase(state) {
        let hero=1;let index=0;
        while index<studio_count(state) {
            if !load64(c+56) && load64(studio_object(state,index))==4 && !studio_linked(state,index+1) {hero=0;}
            index=index+1;
        }
        orbit_layer(orb_show(c),w,us,old,hero);
        if pick {
            let j=0;
            while j<load64(w+512) {store64(load64(w+560)+j*256+16,0);j=j+1;}
        }
    }else if load64(stu_doc(state)+56) {
        scene_reset(w);let flags=load64(stu_doc(state)+56);
        scene_environment(w,(flags&255)-1,load64(stu_doc(state)+48));scene_glare(w,flags>>8);
    }else {
        scene_reset(w);scene_environment(w,1,sc_rgb(1240,1510,1980));
        scene_sun(w,-3,5,2,sc_rgb(4096,3740,3100),6100,2200);
        scene_sun(w,3,4,-3,sc_rgb(1850,2600,4096),4270,2100);
    }
    if !pick {studio_seek(state,old/1000);}
    h_assert(orb_edit_camera(w+128,state),"previous document camera");
    let i=0;let mark=h_mark();let previous=h_take(32*96);
    while i<studio_count(state) {
        let p=studio_object(state,i);let pose=previous+i*96;
        sc_words(pose,p+8,24);sc_euler(pose+24,load64(p+32),load64(p+40),load64(p+48));i=i+1;
    }
    if !pick {studio_seek(state,us/1000);}
    h_assert(orb_edit_camera(w,state),"document camera");i=0;
    while i<studio_count(state) {
        let o=orb_edit_item(c,w,studio_object(state,i),pick,state,i+1);
        if o {
            let id=i+1;if !pick {id=id+1048576;}
            while o<load64(w+560)+load64(w+512)*256 {
                store64(o+16,id);if !pick {scene_previous(w,o,previous+i*96);}o=o+256;
            }
        }
        i=i+1;
    }
    if !pick {h_assert(orb_track_names(c,w,state),"studio names");}
    h_reset(mark);return 4096;
}
fn orb_sample(c,center,us,frame) {
    orb_motion_asset(c,us);
    let gain=orb_layers(c,center,us,frame);
    if load64(c+160) {path_hdr_bind(load64(c),load64(c+160));}
    return gain;
}
fn orb_layers(c,center,us,frame) {
    let w=load64(c);
    if load64(c+192) {
        pilot_take_scene(load64(c+192),orb_show(c),w,load64(c+32),us,us-frame,load64(c+200));
        return 4096;
    }
    if load64(c+56) && !load64(c+64) {
        orb_product(c,w,us-frame);sc_words(w+128,w,120);return orb_product(c,w,us);
    }
    if load64(c+64) {
        let gain=orb_document(c,load64(c+64),us,us-frame,0);
        h_assert(gain,"cannot render studio project");return gain;
    }
    let s=orb_show(c);let q=load64(s);
    center=gas_max(0,gas_min(center,ORB_END_MS*1000));
    let cut=cine_find_cut_us(q,center);h_assert(cut,"timeline gap");
    let t=cine_source_us(q,cut,us);let old=cine_source_us(q,cut,us-frame);
    orbit_scene(s,w,t,old);orbit_camera(s,w,cut,t,old);
    return cine_value_us(cine_channel(q,ORB_GAIN),t);
}
fn orb_still_free(c) {
    if load64(c+2176) {syscall(11,load64(c+2176),load64(c+2184),0,0,0,0);}
    store64(c+2176,0);store64(c+2184,0);return 0;
}
