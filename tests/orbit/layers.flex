// Independent reference built from the full game/film world, before layer
// extraction. Compare evaluated world positions, identities, lights, jets
// and packed gas cells against an external OpenUSD/OpenVDB reader.
import "../../examples/orbit/world.flex";
import "../../examples/orbit/options.flex";
import "../../libs/render/path/exchange.flex";

fn ref_mesh(out,w,first,end) {
    let a=path_snapshot(w,first,end);let n=asset_count(a);
    h_assert(n && av_u64(out,n) && ae_bytes(out,asset_triangles(a),80*n),"reference triangles");
    asset_free(a);return 1;
}
fn ref_world(out,w,s,frame,t,scratch) {
    let q=load64(s);let cut=cine_find_cut_us(q,t);h_assert(cut,"timeline");
    let us=cine_source_us(q,cut,t);
    let actor=orbit_scene(s,w,us,us);orbit_camera(s,w,cut,us,us);
    let objects=load64(w+560);let first=(actor-objects)/256;
    let ice=load64(w+512)-184;let shell=first+1;
    while shell<ice && load64(objects+shell*256+16)>=65537 {shell=shell+1;}
    h_assert(first>416 && shell<ice && load64(objects+shell*256)==3,"live scene layout");
    av_u64(out,frame);ae_bytes(out,w,120);
    av_u64(out,load64(w+256));ae_bytes(out,load64(w+576),load64(w+256)*80);
    av_u64(out,load64(w+488));ae_bytes(out,w+1024,72*load64(w+488));
    av_u64(out,shell-first+184);
    let i=first;
    while i<load64(w+512) {
        let o=objects+256*i;
        av_u64(out,load64(o+16));ae_bytes(out,o+40,104);
        i=i+1;if i==shell {i=ice;}
    }
    // Inner ring: 96 cells with four boxes each and 16 pairs of lamps.
    ref_mesh(out,w,0,first-416);ref_mesh(out,w,first-416,first);
    let sparks=shell+1;
    while sparks<ice && load64(objects+256*sparks+16)<196608 {sparks=sparks+1;}
    ref_mesh(out,w,shell+1,sparks);
    sc_words(objects+256*(sparks-1),objects+256*shell,256);
    ref_mesh(out,w,sparks-1,ice);
    let n=load64(w+320);av_u64(out,n);
    if n {
        ae_bytes(out,w+288,32);ae_bytes(out,w+608,72);
        h_assert(!gas_download_cells(load64(load64(s+16)+8),scratch),"gas");
        ae_bytes(out,scratch,8*n*n*n);
    }
    return !load64(out+40);
}
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(hsa_open(),"HSA");
    let dir=b_option(argc,argv,"--kernels","build/orbit/");
    let grid=orb_arg(argc,argv,"--grid","24");let quality=orb_arg(argc,argv,"--quality","1");
    let n=orb_arg(argc,argv,"--frames","9");let start=orb_arg(argc,argv,"--time","5400");
    let every=orb_arg(argc,argv,"--every","1");let fps=orb_arg(argc,argv,"--fps","24");
    h_assert(every>0 && n>0 && n<=9999 && quality>0 && fps>0 && fps<=1000,"range");
    let s=orbit_new(dir,quality,grid);let w=orbit_world();
    let edit=b_option(argc,argv,"--edit",0);
    if edit {
        let timeline=cine_load(edit);h_assert(timeline,"timeline");cine_sequence_free(load64(s));store64(s,timeline);
    }
    let pool=ax_pool();let scratch=ax_take(pool,8*grid*grid*grid);
    let out=ae_open(pool,b_option(argc,argv,"--output",0));h_assert(out && scratch,"reference file");
    let i=0;
    while i<n {
        if !(i%every) || i==n-1 || i==130 || i==131 || i==154 || i==159 || i==228 || i==229 || i==288 || i==394 {
            h_assert(ref_world(out,w,s,i,start*1000+cine_frame_us(i,fps,1),scratch),"reference world");
        }
        i=i+1;
    }
    h_assert(ae_close(out,1),"close");ax_release(pool);scene_drop(w);orbit_close(s);hsa_close();return 0;
}
