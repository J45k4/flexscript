// Host-only input shared by the GPU player and the game cache packer.
import "layer-io.flex";
import "../../libs/assets/abc-read.flex";
import "../../libs/assets/vdb-read.flex";

// Read the exact tabular contract shared with the layer exporter. Only the
// impact clock can go negative, during the projectile's approach.
fn breach_row(p,end,row,index,grid) {
    let i=0;
    while i<17 {
        let v=0;let negative=p<end && load8(p)==45;
        if negative {if i!=3 {return 0;}p=p+1;}
        if p>=end || !ax_digit(load8(p)) {return 0;}
        while p<end && ax_digit(load8(p)) {
            if v>100000000000 {return 0;}
            v=v*10+load8(p)-48;p=p+1;
        }
        if p>=end || load8(p)!=9+(i==16) {return 0;}
        if negative {v=-v;}
        store64(row+i*8,v);p=p+1;i=i+1;
    }
    let limit=grid*grid*grid;
    if load64(row)!=index || load64(row+32)>3600 || load64(row+48)>load64(row+32) ||
        load64(row+64)>2097152 || load64(row+72)>limit || load64(row+80)>limit ||
        load64(row+88)>limit || load64(row+120)>1 || load64(row+128)>1048576 {return 0;}
    if !load64(row+120) && (load64(row+72) || load64(row+80) || load64(row+88) || load64(row+128)) {return 0;}
    return p;
}
fn breach_timeline(pool,file,frames,grid) {
    if !file || frames<1 || frames>9999 {return 0;}
    let p=load64(file);let end=p+load64(file+8);let head=layer_head();let n=h_len(head);
    if end-p<n || !h_bytes(p,head,n) {return 0;}
    let rows=ax_take(pool,frames*136);if !rows {return 0;}
    p=p+n;let i=0;while i<frames {
        p=breach_row(p,end,rows+136*i,i,grid);if !p {return 0;}
        i=i+1;
    }
    if p!=end {return 0;}return rows;
}
fn breach_fields(r,row) {
    return r && asset_vdb_voxel(r,"density")==65536 && asset_vdb_active(r,"density")==load64(row+72) &&
        asset_vdb_active(r,"heat")==load64(row+80) && asset_vdb_active(r,"fuel")==load64(row+88);
}
// Include two seconds of approach and the first inactive sample after
// the last gas, if available. The final pose is held after the fly-by.
fn breach_span(rows,count,fps,span) {
    if !rows || !count || !fps {return 0;}
    let i=0;let first=count;let last=0;
    while i<count {
        if load64(rows+i*136+120) {first=ax_min(first,i);last=i;}
        i=i+1;
    }
    if first==count {return 0;}
    return ax_xyz(span,first,ax_max(0,first-2*fps),ax_min(count-1,last+1));
}
