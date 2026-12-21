// Trim an exported shot for the flight game on a CPU. Keep the original
// physical clock and the three raw gas fields. Both renderers reconstruct
// the four optical fields when drawing the clip. No camera or GPU is used.
import "impact-input.flex";
import "options.flex";

fn pack_gas(dir,out,row,index,grids) {
    if !load64(row+120) {return 1;}
    let r=asset_vdb_reader(h_join(dir,layer_fog_name(load64(row))));
    let ok=breach_fields(r,row);let j=0;
    while ok && j<3 {
        ok=asset_vdb_read(r,grids+72*j);j=j+1;
    }
    asset_vdb_drop(r);
    return ok && asset_vdb_write_grids(h_join(out,layer_fog_name(index)),grids,3);
}
fn pack_range(pool,dir,out,source,rows,low,high,n) {
    let fields=ax_take(pool,216);let data=ax_take(pool,n*n*n*24);
    if !fields || !data {return 0;}
    layer_gas_grids(fields,data,n);
    let stream=asset_abc_open(h_join(out,"Breach.abc"),asset_abc_fps(source),32,0);
    if !stream {return 0;}
    let i=low;let ok=1;
    while ok && i<=high {
        let mark=h_mark();let row=rows+i*136;let a=asset_abc_snapshot(source,i);
        ok=a && asset_material_count(a)<=27 && asset_count(a)==load64(row+64) &&
            asset_abc_frame(stream,a) && pack_gas(dir,out,row,i-low,fields);
        asset_free(a);h_reset(mark);i=i+1;
    }
    if !ok {return asset_abc_abort(stream);}
    if !asset_abc_close(stream) {return 0;}
    // Publish the index last so the player cannot open an incomplete clip.
    let w=ae_open(pool,h_join(out,"Timeline.tsv"));if !w {return 0;}
    ae_text(w,layer_head());i=low;
    while i<=high {
        let row=rows+i*136;store64(row,i-low);layer_log_row(w,row,load64(row+128));i=i+1;
    }
    return ae_close(w,1);
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let dir=b_option(argc,argv,"--input",0);let out=b_option(argc,argv,"--output",0);
    let n=orb_arg(argc,argv,"--grid","96");
    h_assert(ax_len(dir) && ax_len(dir)<=4000 && ax_len(out) && ax_len(out)<=4000 && n>=16 && n<=192,
        "supply --input Layers --output NEW_DIRECTORY and the source --grid");
    let source=asset_abc_reader(h_join(dir,"Breach.abc"));h_assert(source,"input geometry");
    let pool=ax_pool();let count=asset_abc_frames(source);let span=h_take(24);
    let rows=breach_timeline(pool,ax_read(pool,h_join(dir,"Timeline.tsv")),count,n);
    h_assert(breach_span(rows,count,asset_abc_fps(source),span),"no impact in the timeline or incompatible cache");
    let low=load64(span+8);let high=load64(span+16);
    h_mkdir(h_dir(out));
    h_assert(!syscall(83,out,448,0,0,0,0),"output must be a new directory");
    h_mkdir(h_join(out,"Gas"));
    let ok=pack_range(pool,dir,out,source,rows,low,high,n);
    asset_abc_drop(source);ax_release(pool);h_assert(ok,"impact frame or output failure");
    h_print(1,h_cat3("Source frames ",h_int(low),h_cat3(" through ",h_int(high),"\n")));
    h_print(1,h_cat3("Packed frames 0 through ",h_int(high-low),h_cat3(" in ",out,"\n")));
    return 0;
}
