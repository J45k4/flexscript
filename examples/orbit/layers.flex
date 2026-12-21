// Export the film's centre samples directly from Flexscript. The editor,
// a display server and external DCC libraries are all optional.
import "options.flex";
import "layer-cache.flex";
import "layer-stage.flex";
import "../../libs/render/path/dome.flex";

fn layer_cache(s,w,dir,start,n,fps,shutter,frames,v) {
    let a=ship_asset();let model=h_join(dir,"Peregrine.usda");
    let ok=a && asset_write_usda(a,model);asset_free(a);if !ok {return 0;}
    let shot=asset_shot_create(n,fps,3840,1608,shutter);
    if !shot {return 0;}
    scene_reset(w);orbital_suns(w);let i=0;
    while i<load64(w+256) {
        h_assert(asset_shot_sun(shot,load64(w+576)+80*i),"sun");i=i+1;
    }
    let file=h_join(dir,"Breach.abc");let stream=asset_abc_open(file,fps,32,0);
    let palette=h_zero(h_take(8),8);let grid=load64(s+40);let bytes=24*grid*grid*grid+72*7;
    let scratch=alloc(bytes);ok=stream && scratch>0;i=0;
    while ok && i<n {
        let p=frames+i*ORB_LAYER_STRIDE;
        store64(p,i);store64(p+8,start+cine_frame_us(i,fps,1));
        ok=layer_sample(s,w,shot,stream,palette,p,v,scratch,dir);
        if !(i%24) || i+1==n {
            h_print(2,h_cat3("frame ",h_int(i),h_cat3("    breach faces ",h_int(load64(p+64)),"\n")));
        }
        i=i+1;
    }
    ax_drop(scratch,bytes);path_medium_drop(load64(v+128));store64(v+128,0);
    if ok {ok=asset_abc_close(stream);}else {asset_abc_abort(stream);}
    if ok {
        let r=asset_abc_reader(file);
        ok=r && asset_abc_frames(r)==n && asset_write_motion_usda(r,load64(palette),h_join(dir,"Breach.usda")) &&
            asset_write_materialx(load64(palette),h_join(dir,"Alloys.mtlx"));
        asset_abc_drop(r);
    }
    asset_free(load64(palette));
    if ok {ok=asset_write_shot_usda(shot,h_join(dir,"Camera.usda"),model);}
    asset_shot_drop(shot);return ok;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let dir=b_option(argc,argv,"--output",0);h_assert(dir && h_len(dir),"supply --output DIRECTORY");
    let kernels=b_option(argc,argv,"--kernels",h_dir(load64(argv)));
    let n=orb_arg(argc,argv,"--frames","528");let fps=orb_arg(argc,argv,"--fps","24");
    let start=orb_arg(argc,argv,"--time","0");let grid=orb_arg(argc,argv,"--grid","96");
    let quality=orb_arg(argc,argv,"--quality","2");let sky=orb_arg(argc,argv,"--sky-size","4096");
    let shutter=orb_arg(argc,argv,"--shutter","165");let edit=b_option(argc,argv,"--edit",0);
    h_assert(n>=1 && n<=9999 && fps>=1 && fps<=1000 && start>=0 && start<=1000000 && shutter>=0 && shutter<=360,"invalid timing");
    h_assert(grid>=16 && grid<=192 && quality>=1 && quality<=2 && sky>=8 && sky<=5792 && !(sky%2),"invalid layer resolution");
    h_assert(hsa_open() && h_equal(hsa_device_name(),"gfx1201"),"native Radeon HSA required");
    let s=orbit_new(kernels,quality,grid);let w=orbit_world();
    h_assert(w,"world");
    if edit {
        let q=cine_load(edit);h_assert(q && load64(q+8)>=42,"timeline");
        cine_sequence_free(load64(s));store64(s,q);
    }
    let i=0;
    while i<n {
        h_assert(cine_find_cut_us(load64(s),start*1000+cine_frame_us(i,fps,1)),"requested range outside timeline");
        i=i+1;
    }
    h_mkdir(dir);h_mkdir(h_join(dir,"Gas"));
    let frames=alloc(ORB_LAYER_STRIDE*n);let v=h_zero(h_take(136),136);h_assert(frames>0,"frame transforms");
    orbital_sky(w);let hdr=path_planet_hdr(w,kernels,sky);
    h_assert(hdr && asset_hdr_write(hdr,h_join(dir,"Horizon.hdr")),"environment");
    asset_hdr_free(hdr);
    h_assert(layer_rings(w,quality,dir),"station layers");
    h_assert(layer_cache(s,w,dir,start*1000,n,fps,shutter*1000,frames,v),"motion layers");
    h_assert(layer_measurements(dir,frames,n) && layer_stage(dir,frames,n,fps,v),"shot assembly");
    scene_drop(w);orbit_close(s);ax_drop(frames,ORB_LAYER_STRIDE*n);hsa_close();
    h_print(1,h_cat3("Stage saved in ",dir,"\n"));return 0;
}
