// Compare the raw sampled data between the production layer export and
// the small flight cache. This is also a CPU-only check for relocated kits.
import "../../examples/orbit/impact-input.flex";
import "../../examples/orbit/options.flex";

fn check_field(a,b,name) {
    let count=asset_vdb_active(a,name);
    let src=asset_vdb_samples(a,name);let packed=asset_vdb_samples(b,name);
    h_assert(src && packed && asset_vdb_active(b,name)==count && asset_vdb_voxel(b,name)==asset_vdb_voxel(a,name)
        && h_bytes(src,packed,count*32),"field scale, lattice coordinates and samples");
    return count;
}
fn check_pack(dir,out,grid) {
    let pool=ax_pool();let span=h_take(24);
    let a=asset_abc_reader(h_join(dir,"Breach.abc"));let b=asset_abc_reader(h_join(out,"Breach.abc"));
    h_assert(a && b && asset_abc_fps(a)==asset_abc_fps(b),"matching frame rate");
    let rows=breach_timeline(pool,ax_read(pool,h_join(dir,"Timeline.tsv")),asset_abc_frames(a),grid);
    let clip=breach_timeline(pool,ax_read(pool,h_join(out,"Timeline.tsv")),asset_abc_frames(b),grid);
    h_assert(clip && breach_span(rows,asset_abc_frames(a),asset_abc_fps(a),span),"impact interval");
    let low=load64(span+8);let count=load64(span+16)-low+1;
    h_assert(count==asset_abc_frames(b),"two seconds of preroll and the first inactive sample");
    let i=0;let sites=0;let faces=0;
    while i<count {
        let mark=h_mark();let src=rows+(i+low)*136;let dst=clip+i*136;let n=load64(dst+64);
        h_assert(h_bytes(src+8,dst+8,128),"same solver and film samples at the new indices");
        let p=asset_abc_snapshot(a,i+low);let q=asset_abc_snapshot(b,i);
        h_assert(p && q && asset_count(p)==n && asset_count(q)==n &&
            h_bytes(asset_triangles(p),asset_triangles(q),80*n) &&
            h_bytes(asset_normals(p),asset_normals(q),72*n),"world positions, material IDs and normals");
        faces=faces+n;asset_free(p);asset_free(q);
        if load64(dst+120) {
            let r=asset_vdb_reader(h_join(dir,layer_fog_name(i+low)));
            let t=asset_vdb_reader(h_join(out,layer_fog_name(i)));
            h_assert(asset_vdb_count(t)==3 && breach_fields(t,dst),"only the three raw fields");
            sites=sites+check_field(r,t,"density")+check_field(r,t,"heat")+check_field(r,t,"fuel");
            asset_vdb_drop(t);asset_vdb_drop(r);
        }
        h_reset(mark);i=i+1;
    }
    asset_abc_drop(a);asset_abc_drop(b);ax_release(pool);
    h_print(1,h_cat3(h_int(count)," flight samples with ",h_int(faces)));
    h_print(1,h_cat3(" faces and ",h_int(sites)," gas values matched the original shot.\n"));return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let rows=h_zero(h_take(140*136),140*136);let span=h_take(24);
    h_assert(!breach_span(rows,140,24,span),"reject a clip without an event");
    store64(rows+68*136+120,1);store64(rows+120*136+120,1);
    h_assert(breach_span(rows,140,24,span) && load64(span)==68 && load64(span+8)==20 && load64(span+16)==121,
        "crop leading and trailing holds without dropping gaps");
    let dir=b_option(argc,argv,"--input",0);let out=b_option(argc,argv,"--packed",0);
    h_assert(dir && out,"pass --input and --packed");
    check_pack(dir,out,orb_arg(argc,argv,"--grid","96"));return 0;
}
