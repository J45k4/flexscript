// Sweep a section around the Y axis. Rows are (Q16 radius, Q16 height,
// outgoing material ID). Link the profile explicitly by repeating its first
// point for a hollow object, or start and end on the axis for a capped solid.
// Run the outside from bottom to top. UVs follow angle and row number.
import "generate.flex";
import "surface.flex";

fn ageo_lathe_corner(c,row,i,j,segments,rows) {
    let a=ax_round(i*360000,segments);let r=load64(row);
    let u=ax_round(i*65536,segments);
    if !r {u=ax_round((i*2+1)*32768,segments);}
    ax_corner(c,ageo_cosine(r,a),load64(row+8),ageo_sine(r,a),u,ax_round(j*65536,rows-1),0,0,0);
    return 1;
}
fn ageo_lathe_strip(a,p,lo,j,segments,rows) {
    let hi=lo+24;let mat=load64(lo+16);
    let i=0;
    while i<segments {
        ageo_lathe_corner(p,lo,i,j,segments,rows);
        ageo_lathe_corner(p+64,hi,i,j+1,segments,rows);
        ageo_lathe_corner(p+128,hi,i+1,j+1,segments,rows);
        ageo_lathe_corner(p+192,lo,i+1,j,segments,rows);
        if !load64(hi) {store64(p+128+24,load64(p+64+24));}
        if load64(hi) && (!ax_face(p+256,p,p+64,p+128) || !ax_emit(a,p,p+64,p+128,mat,-1,1)) {return 0;}
        if load64(lo) && (!ax_face(p+256,p,p+128,p+192) || !ax_emit(a,p,p+128,p+192,mat,-1,1)) {return 0;}
        i=i+1;
    }
    return 1;
}
fn asset_lathe(profile,rows,segments,materials,crease) {
    if profile<=0 || rows<2 || rows>65536 || segments<3 || segments>65536 ||
        materials<1 || materials>65535 || crease< -65536 || crease>65536 {return 0;}
    let faces=0;let j=0;
    while j<rows {
        let q=profile+j*24;let r=load64(q);let y=load64(q+8);
        if r<0 || !ax_coord(r) || !ax_coord(y) || (!r && j>0 && j+1<rows) {return 0;}
        if j+1<rows {
            let next=load64(q+24);
            if load64(q+16)<1 || load64(q+16)>materials || (!r && !next) ||
                (r==next && y==load64(q+32)) {return 0;}
            faces=faces+segments*((r!=0)+(next!=0));
            if faces>1048576 {return 0;}
        }
        j=j+1;
    }
    let p=alloc(280);if p<=0 {return 0;}
    let a=asset_create(faces,materials);if !a {return ax_drop(p,280);}
    j=0;
    while j+1<rows {
        if !ageo_lathe_strip(a,p,profile+j*24,j,segments,rows) {
            ax_drop(p,280);return asset_free(a);
        }
        j=j+1;
    }
    ax_drop(p,280);
    if asset_count(a)!=faces || !asset_smooth_normals(a,crease) {return asset_free(a);}
    return a;
}
