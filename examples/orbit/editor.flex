import "../../scripts/lib/build.flex";
import "../../libs/studio/editor.flex";
import "viewport.flex";
import "../../libs/studio/rig.flex";

fn orbit_edit_track(state,id,name,x,y,z,scale,rgb) {
    let p=stu_pose(state,id);bytes_fill(stu_name(state,id),0,32);label_copy_text(stu_name(state,id),name,32);
    sc_v(p+8,mm(x),mm(y),mm(z));sc_v(p+56,mm(scale),mm(scale),mm(scale));stu_rgb(p,rgb);
    h_assert(stu_apply(state,id),"track");return p;
}
// An editable version of the inbound shot. Camera orbit and independent
// keys can be changed without touching the procedural station or solver.
fn orbit_sample_document(c,state) {
    let q=load64(orb_show(c));store64(stu_doc(state)+24,12000);
    let id=stu_add(state,4);let p=orbit_edit_track(state,id,"Peregrine",2200,90,5630,867,0xdbe7f6);
    let channel=cine_channel(q,ORB_ACTOR);let i=0;
    while i<cine_count(channel) {
        let ms=load64(cine_key_at(channel,i));
        if ms<=12000 {
            studio_seek(state,ms);let j=0;
            while j<6 {store64(p+8+j*8,cine_value(cine_channel(q,ORB_ACTOR+j),ms));j=j+1;}
            h_assert(stu_key_put(state,id),"trajectory");
        }
        i=i+1;
    }
    studio_seek(state,12000);
    let channelId=0;
    while channelId<6 {
        store64(p+8+channelId*8,cine_value(cine_channel(q,ORB_ACTOR+channelId),12000));channelId=channelId+1;
    }
    h_assert(stu_key_put(state,id),"exit key");
    // Convert the inbound shot to an editable orbit rig. Preserve the
    // physical lens, axial focus, aperture and roll at each camera key.
    let eyes=cine_channel(q,CINE_EYE);i=0;
    while i<cine_count(eyes) {
        let t=load64(cine_key_at(eyes,i));studio_seek(state,t);
        h_assert(studio_rig_pose(state,q,0,t*1000,165000),"camera rig");
        h_assert(stu_key_put(state,0),"camera key");i=i+1;
    }
    studio_seek(state,1700);
    let l=orbit_edit_track(state,stu_add(state,3),"Amber beacon",-3450,1470,2410,1000,0xff792f);
    store64(l+120,9400);stu_apply(state,2);
    let j=0;
    while j<2 {
        let o=orbit_edit_track(state,stu_add(state,4),"Outbound",0,0,0,202-j*57,0xffab59);
        if j {label_copy_text(stu_name(state,4),"Escort 02",32);}else {label_copy_text(stu_name(state,3),"Escort 01",32);}
        let k=0;
        while k<4 {
            studio_seek(state,k*2200);
            sc_v(o+8,mm(1360-k*2060+j*830),mm(3080-k*1030+j*260),mm(3300-k*2000-j*1740));
            sc_v(o+32,-822000+k*234000,2430000,400000);
            h_assert(stu_key_put(state,j+3),"escort");k=k+1;
        }
        j=j+1;
    }
    studio_seek(state,1700);store64(state+8,1);stu_reset_history(state);return 1;
}
fn orbit_asset_document(c,s) {
    // Begin with an actual editable instance of the supplied file. Match
    // the scale and pivot of the turntable, within editor transform bounds.
    store64(stu_doc(s)+16,0);stu_default_camera(stu_pose(s,0),0);
    store64(stu_pose(s,0)+48,mm(5400));stu_apply(s,0);
    let id=stu_add(s,4);let p=stu_pose(s,id);let b=c+80;let k=0;let r=1;
    while k<24 {r=label_max(r,load64(b+k+24)-load64(b+k));k=k+8;}
    let scale=stu_bounded(id,7,65536*131072/r);k=0;
    while k<24 {
        store64(p+8+k,stu_bounded(id,k/8+1,-((load64(b+k)+load64(b+k+24))*scale>>17)));k=k+8;
    }
    store64(p+56,scale);stu_rgb(p,0xffffff);
    sc_words(p+104,load64(c+56)+40,24);
    store64(p+120,stu_bounded(id,15,load64(p+120)));
    h_assert(stu_apply(s,id),"asset pose");
    bytes_fill(stu_name(s,id),0,32);label_copy_text(stu_name(s,id),"Imported mesh",32);
    stu_reset_history(s);return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);STU_MESH_ENABLED=1;STU_OPTICS_ENABLED=1;STU_LINK_ENABLED=1;
    let path=b_option(argc,argv,"--scene","build/orbit/untitled.studio");
    let image=b_option(argc,argv,"--capture",0);let demo=orb_flag(argc,argv,"--sample");
    let asset=b_option(argc,argv,"--asset",0);
    let attach=b_option(argc,argv,"--attach",0);
    h_assert(!attach || (!asset && !demo),"use --attach separately from --sample and --asset");
    h_assert(hsa_open(),"HSA required");
    STU_TRACE_ENABLED=1;STU_TRACE_DEFAULT=orb_flag(argc,argv,"--path");
    STU_TRACE_SAMPLES=orb_arg(argc,argv,"--samples","8");
    let c=orb_project(b_option(argc,argv,"--kernels","build/orbit/"),orb_arg(argc,argv,"--quality","1"),
        orb_arg(argc,argv,"--grid","48"),!STU_TRACE_DEFAULT);
    let denoise=orb_arg(argc,argv,"--denoise","1");
    if orb_flag(argc,argv,"--learned") {denoise=RDNA_LEARNED;}
    if orb_flag(argc,argv,"--variance") {
        h_assert(denoise!=RDNA_LEARNED,"choose either --variance or --learned");
        denoise=RDNA_VARIANCE;
    }
    h_assert(rdna_quality(load64(c+8),STU_TRACE_SAMPLES,orb_arg(argc,argv,"--depth","2"),denoise,
        orb_arg(argc,argv,"--exposure","4096")),"invalid editor path settings");
    let prefix=b_option(argc,argv,"--render-to",path);let scale=orb_arg(argc,argv,"--scale","2");
    h_assert(prefix && load8(prefix) && scale>=1 && scale<=4,"expected --render-to PREFIX and --scale 1..4");
    store64(c+240,prefix);store64(c+248,scale);
    let still=orb_flag(argc,argv,"--snapshot");
    h_assert(!orb_flag(argc,argv,"--flight") && !orb_flag(argc,argv,"--edit"),"editor requires a studio scene");
    orb_inputs(c,argc,argv);
    let s=studio_new();h_assert(s,"studio state");
    if demo && syscall(21,path,0,0,0,0,0)==-2 {
        h_assert(orbit_sample_document(c,s) && studio_save(s,path),"save sample scene");
    }
    if asset && syscall(21,path,0,0,0,0,0)==-2 {
        h_assert(orbit_asset_document(c,s) && studio_save(s,path),"save imported project");
    }
    if attach {
        if syscall(21,path,0,0,0,0,0)==-2 {
            store64(stu_doc(s)+16,0);stu_default_camera(stu_pose(s,0),0);stu_apply(s,0);
        }else {h_assert(studio_load(s,path),"load project before attaching");}
        let clip= -1;if ax_ext(attach,".abc") {clip=0;}
        if orb_flag(argc,argv,"--clip") {clip=orb_arg(argc,argv,"--clip","0");}
        h_assert(studio_attach(s,attach,clip),"use a relative mesh path below the scene directory");
        let tracks=rdna_tracks_create(path);store64(c+2216,tracks);
        h_assert(rdna_tracks_seek(tracks,s,studio_time(s)*1000),"cannot read linked meshes");
        h_assert(studio_save(s,path),"save linked document");
        if !image && !still {studio_free(s);orb_project_close(c);hsa_close();return 0;}
    }
    let rc=0;
    if image || still {
        if syscall(21,path,0,0,0,0,0)!= -2 {h_assert(studio_load(s,path),"load project");}
        if orb_flag(argc,argv,"--time") {studio_seek(s,orb_arg(argc,argv,"--time","0"));}
        h_assert(stu_ui_open(c,s,path,1440,864),"studio initialization");
        stu_tool=1;if orb_flag(argc,argv,"--camera") {stu_select(0);}
        if still {h_assert(stu_action(STU_RENDER),"studio render");}
        stu_draw();
        while stu_refining() && (!still || load64(s+120)) {stu_draw();}
        h_assert(stu_preview_ok && (!still || load64(s+184)==1),"studio viewport or render");
        if demo && !orb_flag(argc,argv,"--time") && studio_time(s)==1700 && stu_selected(s)==1 {
            h_assert(stu_selection_visible,"courier picking");
        }
        if image {h_assert(path_png(image,hud_pixels,hud_w,hud_h),"studio image");}
        stu_ui_close();
    }else {rc=studio_run(c,path);}
    studio_free(s);orb_project_close(c);hsa_close();return rc;
}
