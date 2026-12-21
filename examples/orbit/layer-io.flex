import "../../scripts/lib/host.flex";
import "../../libs/assets/vdb.flex";

fn layer_gas_grids(fields,data,n) {
    let bytes=n*n*n*8;
    asset_vdb_grid(fields,"density",data,n,n,n,0,0,0,65536);
    asset_vdb_grid(fields+72,"heat",data+bytes,n,n,n,0,0,0,65536);
    return asset_vdb_grid(fields+144,"fuel",data+bytes*2,n,n,n,0,0,0,65536);
}
fn layer_log_row(w,p,flash) {
    ae_list(w,p,16,1,"\t");ae_char(w,9);ae_int(w,flash);return ae_char(w,10);
}

fn layer_fog_name(index) {
    let digits=h_int(index);return h_cat3("Gas/Plume_","0000"+h_len(digits),h_cat(digits,".vdb"));
}
fn layer_head() {
    return "frame\toutput_us\tsource_us\tdamage_ms\texchange_ms\truptures\tfirst_ms\theat_j\ttriangles\tdensity_voxels\theat_voxels\tfuel_voxels\tjets\tescorts\tgain_q12\tgrid\tflash_q12\n";
}
