import "../../scripts/lib/build.flex";
import "../../libs/render/path/exchange.flex";
import "../../libs/assets/edit.flex";
import "motion.flex";
import "project.flex";

fn orbit_export_trial(take,frame,rig,object,matrix,s,cam) {
    let state=load64(take+16);let ms=pilot_take_sample(state,take,cine_frame_us(frame,24,1));
    if !pilot_pose(object,state) {return 0;}
    orbit_export_matrix(matrix,object+40,mm(PILOT_HULL_MM));
    if !s {return 1;}
    if rig<0 {rig=pilot_cut_rig(take,frame);}
    pilot_view(cam,state,rig,ms);
    return asset_shot_frame(s,matrix,cam,pilot_fstop(rig),rig);
}
// One evaluation feeds the camera layer and the world-space vertex cache.
// Only one transformed mesh is live even for an entire reel. No GPU here.
fn orbit_motion(q,take,rig,a,model,path,abc,start,count,fps,width,height,shutter) {
    let s=0;let stream=0;let ok=1;
    if path {
        s=asset_shot_create(count,fps,width,height,shutter);if !s {return 0;}
        let w=scene_new(1,1,16);ok=w && orbital_suns(w);let i=0;
        while ok && i<load64(w+256) {
            ok=asset_shot_sun(s,load64(w+576)+80*i);i=i+1;
        }
        if w {scene_drop(w);}
    }
    if abc && ok {stream=asset_abc_open(abc,fps,asset_material_count(a),1);ok=stream!=0;}
    let mark=h_mark();let pose=h_zero(h_take(256),256);let matrix=h_take(128);let cam=h_take(120);
    let i=0;
    while ok && i<count {
        if take {ok=orbit_export_trial(take,i+1,rig,pose,matrix,s,cam);}
        else {ok=orbit_export_pose(q,start+cine_frame_us(i,fps,1),pose,matrix,s,cam);}
        if ok && stream {
            let frame=asset_transform(a,matrix);
            ok=frame && asset_abc_frame(stream,frame);asset_free(frame);
        }
        i=i+1;
    }
    h_reset(mark);
    if stream {if ok {ok=asset_abc_close(stream);}else {asset_abc_abort(stream);}}
    if ok && s {ok=asset_write_shot_usda(s,path,model);}
    asset_shot_drop(s);return ok;
}
fn orbit_vdb(c,path,us) {
    let show=orb_show(c);let q=load64(show);let cut=cine_find_cut_us(q,us);
    if !cut {return 0;}
    let time=cine_value_us(cine_channel(q,ORB_DAMAGE),cine_source_us(q,cut,us));
    let d=orbit_damage(show,gas_max(0,gas_min(time,3600)));
    let g=load64(d+8);let n=gas_size(g);let b=load64(d+16);
    let count=n*n*n;let cells=alloc(count*8);
    h_assert(cells>0 && !gas_download_cells(g,cells),"gas readback");
    let i=0;let active=0;
    while i<count {
        let p=cells+i*8;let rho=gas_smoke(load64(p));
        if rho {active=active+1;}store64(p,rho*16);i=i+1;
    }
    // OpenVDB lattice in the solver's local, unscaled metre coordinates.
    let step=ax_round(load64(b+40),n);
    let ok=asset_vdb_write_dense(path,cells,n,n,n,ax_round(load64(b+16)+step/2,step),
              ax_round(load64(b+24)+step/2,step),ax_round(load64(b+32)+step/2,step),step);
    h_print(2,h_cat3("active density voxels ",h_int(active),"\n"));
    syscall(11,cells,count*8,0,0,0,0);return ok;
}
fn main(argc,argv) {
    h_environment(argc,argv);STU_MESH_ENABLED=1;STU_OPTICS_ENABLED=1;STU_LINK_ENABLED=1;
    let ms=orb_arg(argc,argv,"--time","6400");h_assert(ms<=1000000,"invalid time");let us=ms*1000;
    let world=orb_flag(argc,argv,"--world");let scene=b_option(argc,argv,"--scene",0);
    let glb=b_option(argc,argv,"--glb",0);let obj=b_option(argc,argv,"--obj",0);
    let usd=b_option(argc,argv,"--usda",0);let mx=b_option(argc,argv,"--mtlx",0);
    let shot=b_option(argc,argv,"--shot-usda",0);
    let abc=b_option(argc,argv,"--abc",0);let vdb=b_option(argc,argv,"--vdb",0);
    let count=orb_arg(argc,argv,"--frames","1");let fps=orb_arg(argc,argv,"--fps","24");
    h_assert(glb || usd || mx || abc || obj || vdb,"select an output path");
    h_assert(!shot || (asset_shot_reference(shot,usd) && !scene && !world),"--shot-usda needs a distinct sibling --usda courier model");
    let edit=b_option(argc,argv,"--edit",0);
    let flight=b_option(argc,argv,"--flight",0);let take=0;let rig= -1;
    h_assert(!pilot_impact_option(argc,argv) || (world && flight),"--impact requires --world and --flight");
    h_assert(!flight || !vdb,"--vdb exports the live orbital simulation");
    if flight && !world {
        h_assert(!edit && !scene && !vdb && (shot || abc) && fps==24 && !orb_flag(argc,argv,"--time"),
            "a 24 fps flight export starts at the first displayed tick");
        take=pilot_take_open(flight);h_assert(take,"invalid flight recording or simulation checksum mismatch");
        let pictures=(load64(take+8)+4)/5;if !orb_flag(argc,argv,"--frames") {count=pictures;}
        h_assert(count<=pictures,"flight export exceeds recording");
        if orb_flag(argc,argv,"--rig") {rig=pilot_rig(b_option(argc,argv,"--rig","chase"));}
    }
    h_assert(count==1 || ((abc || shot) && !scene && !world),"motion export requires the courier");
    h_assert(count>=1 && count<=AB_MAX_SAMPLES && fps>=1 && fps<=1000,"cache settings");
    h_assert(!edit || (!scene && (world || vdb || shot || count>1)),"--edit needs an orbital scene or motion cache");
    let device=scene || world || vdb;let c=0;let q=0;
    if device {
        h_assert(hsa_open(),"HSA");
        c=orb_project(b_option(argc,argv,"--kernels","build/orbit/"),orb_arg(argc,argv,"--quality","1"),orb_arg(argc,argv,"--grid","96"),0);
    }
    if edit {
        let loaded=cine_load(edit);h_assert(loaded && load64(loaded+8)>=42,"timeline load");
        q=loaded;
        if device {let show=orb_show(c);cine_sequence_free(load64(show));store64(show,q);}
    }else if !take && (shot || count>1) {
        if device {q=load64(orb_show(c));}else {q=orb_edit();}
    }
    let a=0;
    if world || scene {
        orb_inputs(c,argc,argv);
        if scene {let doc=studio_new();h_assert(studio_load(doc,scene),"document");store64(c+64,doc);}
        orb_sample(c,us,us,0);let w=load64(c);a=path_snapshot(w,0,load64(w+512));
    }else if glb || usd || mx || abc || obj {a=ship_asset();}
    if glb || usd || mx || abc || obj {
        h_assert(a,"snapshot exceeds mesh limits");h_print(2,h_cat3("triangles ",h_int(asset_count(a)),"\n"));
        if glb {h_assert(asset_write_glb(a,glb),"GLB export");}
        if usd {h_assert(asset_write_usda(a,usd),"USD export");}
        if mx {h_assert(asset_write_materialx(a,mx),"MaterialX export");}
        if obj {h_assert(asset_write_obj(a,obj),"OBJ export");}
        if shot || count>1 || take {
            let width=3840;let height=1608;
            if take {width=1536;height=640;}
            width=orb_arg(argc,argv,"--width",h_int(width));height=orb_arg(argc,argv,"--height",h_int(height));
            let angle=orb_arg(argc,argv,"--shutter","165");h_assert(angle<=360,"invalid shutter");
            h_assert(orbit_motion(q,take,rig,a,usd,shot,abc,us,count,fps,width,height,angle*1000),"motion export failed");
        }else if abc {h_assert(asset_write_alembic(a,abc),"Alembic export");}
        asset_free(a);
    }
    if vdb {h_assert(orbit_vdb(c,vdb,us),"OpenVDB export");}
    pilot_take_close(take);
    if device {orb_project_close(c);hsa_close();}else {cine_sequence_free(q);}
    return 0;
}
