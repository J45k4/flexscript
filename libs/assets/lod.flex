// Vertex-cluster LOD. Quantize relative to the mesh bounds, average each
// cluster, then drop collapsed triangles and duplicate faces. Retain separate
// source nodes and material IDs, even when they occupy the same space.
import "topology.flex";
fn al_collect(a,table,refs,bounds,cell) {
    let i=0;while i<asset_count(a) {
        let t=asset_triangle(a,i);let j=0;
        while j<3 {
            let p=t+24*j;
            let x=ax_round(load64(p)-load64(bounds),cell);
            let y=ax_round(load64(p+8)-load64(bounds+8),cell);
            let z=ax_round(load64(p+16)-load64(bounds+16),cell);
            let v=aw_entry(table,x,y,z,asset_source_node(a,i),1);if !v {return 0;}
            store64(refs+i*24+8*j,v);
            let k=0;while k<24 {store64(v+56+k,load64(v+56+k)+load64(p+k));k=k+8;}
            store64(v+80,load64(v+80)+1);j=j+1;
        }
        i=i+1;
    }
    let v=load64(table+16);while v {
        let k=0;while k<24 {store64(v+56+k,ax_round(load64(v+56+k),load64(v+80)));k=k+8;}
        v=load64(v+40);
    }
    return 1;
}
fn al_reduce(a,cell,pool) {
    let n=asset_count(a);let table=aw_table(pool,n,32);let unique=aw_table(pool,n,8);
    let refs=ax_take(pool,n*24);let p=ax_take(pool,240);
    if !table || !unique || !refs || !p || !asset_bounds(a,p) || !al_collect(a,table,refs,p,cell) {return 0;}
    let count=0;let i=0;
    while i<n {
        let r=refs+i*24;let x=load64(r);let y=load64(r+8);let z=load64(r+16);
        let keep=0;
        if x!=y && y!=z && z!=x && ax_face(p,x+56,y+56,z+56) {
            let t=asset_triangle(a,i);let face=aw_face(unique,load64(x+48),load64(y+48),load64(z+48),load64(t+72));
            if !face {return 0;}
            if !load64(face+56) && ax_face(p+24,t,t+24,t+48) && aw_dot(p,p+24)>0 {
                store64(face+56,1);count=count+1;keep=1;
            }
        }
        if !keep {store64(r,0);}i=i+1;
    }
    if !count {return 0;}let out=ax_derive(a,count);if !out {return 0;}
    i=0;while i<n {
        let r=refs+i*24;
        if load64(r) {
            let j=0;while j<3 {
                let v=ax_get_layers(p+80*j,a,i,j);ax_copy(v,load64(r+8*j)+56,24);j=j+1;
            }
            if !ax_emit(out,p,p+80,p+160,load64(asset_triangle(a,i)+72),asset_source_node(a,i),asset_attributes(a,i)) {
                return asset_free(out);
            }
        }
        i=i+1;
    }
    return out;
}
fn asset_lod(a,cell) {
    if !asset_count(a) || cell<1 || cell>549755813888 {return 0;}
    let pool=ax_pool();if !pool {return 0;}
    let b=al_reduce(a,cell,pool);ax_release(pool);return b;
}
// Search for a nonempty result under a triangle budget. Counts need not be
// strictly monotone, so keep the densest qualifying candidate sampled.
fn asset_lod_target(a,limit) {
    if !asset_count(a) || limit<=0 {return 0;}if asset_count(a)<=limit {return asset_clone(a);}
    let p=alloc(48);if p<=0 {return 0;}asset_bounds(a,p);
    let extent=ax_size3(load64(p+24)-load64(p),load64(p+32)-load64(p+8),load64(p+40)-load64(p+16));
    ax_drop(p,48);
    let lo=1;let hi=extent*2+1;let best=0;let rounds=0;
    while lo<=hi && rounds<20 && asset_count(best)<limit {
        let mid=(lo+hi)/2;let b=asset_lod(a,mid);
        if asset_count(b)>limit {lo=mid+1;}else {
            hi=mid-1;
            if asset_count(b)>asset_count(best) {asset_free(best);best=b;b=0;}
        }
        asset_free(b);rounds=rounds+1;
    }
    return best;
}
