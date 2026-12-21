import "../../scripts/lib/build.flex";
import "../../libs/game/rdna.flex";

fn main(argc,argv) {
    h_environment(argc,argv);h_assert(hsa_open(),"HSA");
    let dir=b_option(argc,argv,"--kernels","build/orbit");
    let d=rdna_create(dir,RDNA_PREVIEW);h_assert(d,"RDNA backend");
    let s=game_scene(24);let view=game_view();let w=scene_new(5,6,2);
    h_assert(game_box(s,-600,-500,-350,600,500,350,0xffd34022),"static box");
    let split=game_scene_mark(s);
    h_assert(game_box(s,1500,-500,-400,2200,500,400,0x8069bbed),"moving box");
    let cpu=game_rdna_asset(s,0,game_count(s),2000,2210,1);
    h_assert(cpu && asset_count(cpu)==24 && asset_material_count(cpu)==2,"palette");
    h_assert(load64(asset_material(cpu,2)+48)==2056 && load64(asset_material(cpu,2)+80)==2,"game alpha");
    h_assert(load64(asset_triangle(cpu,0))== -39322,"signed millimetres");
    h_assert(!game_rdna_asset(s,1,6,0,0,0) && !game_rdna_asset(s,0,75,0,0,0),"batch bounds");
    asset_free(cpu);
    let a=game_rdna_upload(s,0,split,303,2210,0);
    let b=game_rdna_upload(s,split,game_count(s)-split,4010,701,0);
    let front=path_asset_bind(w,a);let back=path_asset_bind(w,b);
    let o=path_asset_instance(w,a,front,0,0,0,0,0,0,65536);
    h_assert(o && path_asset_instance(w,b,back,0,0,0,0,0,0,65536),"batch upload");
    game_scene_reset(s);h_assert(game_count(s)==split,"source unaffected");
    let width=480;let height=254;let n=width*height;let mark=h_mark();
    let rgba=h_take(n*8);let ids=h_take(n*8);let screen=h_take(24);let out=h_take(24);
    h_assert(game_perspective(view,500,650,3800,0,0,0,width,height,1900000,5,10000),"game lens");
    render_view_set_pan(view,180000000,4000000,-3010000);
    h_assert(game_rdna_camera(w,view),"camera conversion");
    h_assert(game_project(view,1800,0,0,screen) && cine_project(out,w,game_rdna_mm(1800),0,0),"projection");
    let u=load64(screen);let v=load64(screen+8);
    h_assert(sc_abs(width/2+(load64(out)*height>>16)-u)<=1 &&
             sc_abs(height/2-(load64(out+8)*height>>16)-v)<=1,"camera projection parity");
    scene_sun(w,4,6,3,sc_rgb(4096,3380,2780),7300,125);
    scene_environment(w,1,sc_rgb(1980,2180,2580));
    h_assert(!rdna_select(d,2) && !rdna_begin(d,width,height,0),"bad mode");
    h_assert(rdna_draw(d,w,width,height,rgba,ids),"preview");
    let mid=(height/2*width+width/2)*8;let side=(v*width+u)*8;
    h_assert(load64(ids+mid)==1 && load64(ids+side)==2,"preview picks");
    h_assert(path_png("build/orbit/bridge-preview.png",rgba,width,height),"preview png");
    h_assert(rdna_select(d,RDNA_FILM) && rdna_quality(d,4,2,1,4096),"switch to path");
    h_assert(rdna_draw(d,w,width,height,rgba,ids),"path");
    h_assert(load64(ids+mid)==1 && load64(ids+side)==2,"film picks");
    h_assert(path_png("build/orbit/bridge-film.png",rgba,width,height),"film png");
    let ref=h_take(n*12);bytes_copy(ref,rgba,n*4);bytes_copy(ref+n*4,ids,n*8);
    h_assert(rdna_refine(d,w,width,height,rgba,ids)==1,"start progressive exposure");
    h_assert(!rdna_refine(d,0,width-1,height,rgba,ids) && !rdna_sample(d,w),"preview ownership");
    h_assert(rdna_refine(d,0,width,height,rgba,ids)==2,"second progressive sample");
    h_assert(rdna_refine(d,w,width,height,rgba,ids)==1,"changed camera restarts accumulation");
    let j=2;
    while j<=4 {
        h_assert(rdna_refine(d,0,width,height,rgba,ids)==j,"progressive sample count");j=j+1;
    }
    h_assert(bytes_common_prefix(ref,rgba,n*4)==n*4 && bytes_common_prefix(ref+n*4,ids,n*8)==n*8,
             "progressive and batch output differ");
    h_assert(!rdna_refine(d,0,width,height,rgba,ids),"no samples beyond target");
    // Display used to leave its flare pointer in the filter's guide slot.
    // A standalone filter pass must still work on a finished frame.
    let path=load64(d+16);
    h_assert(load64(path+272)==load64(path) && load64(path+304)==load64(path+32),"display clobbered trace launch");
    path_finish(path,2,4096);path_read(path,rgba);
    h_assert(rdna_begin(d,63,37,1) && !rdna_sample(d,0),"first sample needs a scene");
    h_assert(!rdna_refine(d,w,width,height,rgba,ids),"never steal a manual exposure");
    h_assert(!rdna_exr(d,"ignored",0,0) && !rdna_select(d,RDNA_PREVIEW),"no stale frame or switch");
    h_assert(rdna_sample(d,w) && !rdna_begin(d,66,33,0) && !rdna_quality(d,1,1,1,1),"no mid-frame edits");
    h_assert(!rdna_resolve(d,rgba,ids,16,0,0,4096) && rdna_cancel(d),"cancel");
    scene_spectral(w,1);
    h_assert(!rdna_draw(d,w,63,37,rgba,ids),"incomplete wavelength set");
    scene_spectral(w,0);
    h_assert(rdna_begin(d,63,37,1) && rdna_sample(d,w) && rdna_sample(d,0),"manual exposure");
    scene_move(o,8000,-1500,0);
    h_assert(rdna_sample(d,w) && rdna_sample(d,0) && !rdna_sample(d,w),"shutter endpoint");
    h_assert(rdna_resolve(d,rgba,ids,16,0,0,4096) && (load64(rgba)>>48)==-1,"16-bit film");
    h_assert(rdna_deep(d,"build/orbit/bridge-deep.exr",COMP_REC709),"deep write");
    h_assert(rdna_exr(d,"build/orbit/bridge.exr",COMP_REC709,COMP_EXR_RLE),"flat write");
    h_assert(rdna_select(d,RDNA_PREVIEW) && rdna_draw(d,w,192,113,rgba,ids),"warm preview");
    h_assert(!rdna_deep(d,"ignored",0) && !rdna_exr(d,"ignored",0,0),"no export of stale data");
    h_assert(rdna_select(d,RDNA_FILM) && rdna_quality(d,2,1,RDNA_LEARNED,4096) &&
             rdna_draw(d,w,193,113,rgba,ids),"learned viewport");
    h_assert(game_ortho(view,0,0,0,0,0,-1000000,500,500,2000) && !game_rdna_camera(w,view),"orthographic guard");
    path_asset_drop(a);path_asset_drop(b);scene_drop(w);rdna_destroy(d);
    h_reset(mark);syscall(11,s,32+24*48,0,0,0,0);syscall(11,view,512,0,0,0,0);
    hsa_close();h_print(2,"Game batch, lens, film, picks, exposure and preview switching passed\n");return 0;
}
