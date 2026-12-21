// Field-based fracture works for closed mesh fields, hollow objects, CSG
// and sculpted volumes. No planar cap loop or convexity assumption.
import "surface.flex";

// Deterministic rejection sampling. Write up to n XYZ triples. A partial
// result reports how many sites fit the clearance and spacing constraints.
fn geo_scatter(f,sites,n,seed,spacing,clearance,x,y,z,u,v,w) {
    if !f || !sites || n<1 || n>1024 || !gx_xyz_ok(x,y,z) || !gx_xyz_ok(u,v,w) ||
        x>u || y>v || z>w || spacing<0 || !gx_coord(spacing) || clearance<0 || !gx_coord(clearance) {return -1;}
    let count=0;let attempt=1;
    while count<n && attempt<=256*n {
        let a=x+gx_hash(seed,attempt,1)%(u-x+1);
        let b=y+gx_hash(seed,attempt,2)%(v-y+1);
        let c=z+gx_hash(seed,attempt,3)%(w-z+1);
        let d=gx_eval(f,a,b,c,0);if d==geo_invalid() {return -1;}
        if d< -clearance {
            let ok=1;let i=0;
            while i<count && ok {
                let p=sites+24*i;let dx=a-load64(p);let dy=b-load64(p+8);let dz=c-load64(p+16);
                let dist=dx*dx+dy*dy+dz*dz;
                ok=dist>0 && dist>=spacing*spacing;i=i+1;
            }
            if ok {gx_xyz(sites+24*count,a,b,c);count=count+1;}
        }
        attempt=attempt+1;
    }
    return count;
}

fn geo_fragment_count(pieces) {if !pieces {return 0;}return load64(pieces);}
fn geo_fragment_site(pieces,index) {
    if index<0 || index>=geo_fragment_count(pieces) {return 0;}
    return pieces+8+32*index;
}
fn geo_fragment(pieces,index) {
    let p=geo_fragment_site(pieces,index);if !p {return 0;}return load64(p+24);
}
fn geo_fragment_take(pieces,index) {
    let p=geo_fragment_site(pieces,index);if !p {return 0;}
    let m=load64(p+24);store64(p+24,0);return m;
}
fn geo_fragments_free(pieces) {
    let n=geo_fragment_count(pieces);let i=0;
    while i<n {geo_mesh_free(geo_fragment(pieces,i));i=i+1;}
    return gx_drop(pieces,8+32*n);
}
fn gx_shatter_into(out,f,sites,n,inset,material,x,y,z,step,depth,cell) {
    // Reuse a transient, read-only extension of the input graph. There is
    // no mutation or capacity requirement on the caller's graph.
    let planes=cell+160;
    gx_xyz(cell+8,9,f,0);store64(cell+48,load64(f+48));store64(cell+56,material);
    gx_xyz(cell+64,planes,n-1,inset);store64(cell+144,load64(f+144)+2);
    let i=0;let total=0;
    while i<n {
        gx_cell_planes(planes,sites,n,i);
        let m=geo_tessellate(cell,x,y,z,step,depth);if !m {return 0;}
        let entry=geo_fragment_site(out,i);gx_copy(entry,sites+24*i,24);store64(entry+24,m);
        total=total+geo_count(m);if total>4194304 {return 0;}i=i+1;
    }
    return 1;
}
// Each piece has the same extraction window and lattice. A site with no
// sampled interior has a valid empty mesh so the site indices stay stable.
fn geo_shatter(f,sites,n,inset,material,x,y,z,step,depth) {
    if !f || !gx_sites_ok(sites,n) || inset<0 || !gx_coord(inset) || material<1 {return 0;}
    let out=gx_alloc(8+32*n);if !out {return 0;}store64(out,n);
    let bytes=160+48*(n-1);let cell=gx_alloc(bytes);if !cell {return geo_fragments_free(out);}
    let ok=gx_shatter_into(out,f,sites,n,inset,material,x,y,z,step,depth,cell);
    gx_drop(cell,bytes);if !ok {return geo_fragments_free(out);}return out;
}
