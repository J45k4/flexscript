// Linear subdivision preserves hard edges. Loop subdivision welds positions
// per source node, builds edge adjacency, applies the manifold boundary rule
// and keeps each face's UV values independent at texture seams.
import "surface.flex";

fn as_mid(dst,p,q) {
    let k=0;while k<40 {store64(dst+k,ax_round(load64(p+k)+load64(q+k),2));k=k+8;}
    if !ax_unit(dst+40,load64(p+40)+load64(q+40),load64(p+48)+load64(q+48),load64(p+56)+load64(q+56)) {
        ax_copy(dst+40,p+40,24);
    }
    store64(dst+64,ax_round(load64(p+64)+load64(q+64),2));
    store64(dst+72,ax_round(load64(p+72)+load64(q+72),2));
    return dst;
}
fn as_patch(b,p,id,node,flags) {
    let ab=p+240;let bc=p+320;let ca=p+400;
    return ax_emit(b,p,ab,ca,id,node,flags) && ax_emit(b,ab,p+80,bc,id,node,flags) &&
        ax_emit(b,ca,bc,p+160,id,node,flags) && ax_emit(b,ab,bc,ca,id,node,flags);
}
// Vertex payload: valence, neighbor sum, boundary valence, boundary sum,
// updated vertex. Edge payload: first directed start, opposite vertices,
// updated edge point. Entries themselves are stable point identities.
fn as_neighbor(p,q,boundary) {
    let at=p+56;if boundary {at=p+88;}
    store64(at,load64(at)+1);
    let k=0;while k<24 {store64(at+8+k,load64(at+8+k)+load64(q+k));k=k+8;}return 1;
}
fn as_attach(edges,v,w,opposite) {
    if v==w || v==opposite || w==opposite {return 0;}
    let edge=aw_edge(edges,v,w);if !edge {return 0;}
    if !load64(edge+56) {
        store64(edge+56,v);store64(edge+64,opposite);as_neighbor(v,w,0);as_neighbor(w,v,0);
    }else {
        if load64(edge+72) || load64(edge+56)==v || load64(edge+64)==opposite {return 0;}
        store64(edge+72,opposite);
    }
    return 1;
}
fn as_rules(vertices,edges) {
    let edge=load64(edges+16);
    while edge {
        let v=load64(edge);let w=load64(edge+8);let p=load64(edge+64);let q=load64(edge+72);
        if !q {as_neighbor(v,w,1);as_neighbor(w,v,1);}
        let k=0;while k<24 {
            let sum=load64(v+k)+load64(w+k);let x=ax_round(sum,2);
            if q {x=ax_round(3*sum+load64(p+k)+load64(q+k),8);}
            store64(edge+80+k,x);k=k+8;
        }
        edge=load64(edge+40);
    }
    let v=load64(vertices+16);while v {
        let n=load64(v+56);let boundary=load64(v+88);
        if (boundary && boundary!=2) || (!boundary && n<3) {return 0;}
        // beta*n = 5/8 - (3/8 + cos(2*pi/n)/4)^2
        let c=375000+fixed3_cos(ax_round(360000,n))/4;let weight=625000-ax_round(c*c,1000000);
        let k=0;while k<24 {
            let x=0;
            if boundary {x=ax_round(6*load64(v+k)+load64(v+96+k),8);}else {
                let average=ax_round(load64(v+64+k),n);
                x=ax_round(load64(v+k)*(1000000-weight)+average*weight,1000000);
            }
            store64(v+120+k,x);k=k+8;
        }
        v=load64(v+40);
    }
    return 1;
}
fn as_topology(a,pool,refs) {
    let n=asset_count(a);let vertices=aw_table(pool,n,88);let edges=aw_table(pool,2*n,48);
    if !vertices || !edges {return 0;}
    let i=0;while i<n {
        let t=asset_triangle(a,i);let local=refs+24*i;let k=0;
        while k<3 {
            let v=aw_position(vertices,t+24*k,asset_source_node(a,i));if !v {return 0;}
            store64(local+k*8,v);k=k+1;
        }
        k=0;while k<3 {
            let v=load64(local+k*8);let w=load64(local+((k+1)%3)*8);let opposite=load64(local+((k+2)%3)*8);
            if !as_attach(edges,v,w,opposite) {return 0;}k=k+1;
        }
        i=i+1;
    }
    if !as_rules(vertices,edges) {return 0;}return edges;
}
fn as_split(a,pool,smooth) {
    let n=asset_count(a);let p=ax_take(pool,480);if !p {return 0;}
    let refs=0;let edges=0;
    if smooth {
        refs=ax_take(pool,24*n);if !refs {return 0;}
        edges=as_topology(a,pool,refs);if !edges {return 0;}
    }
    let b=ax_derive(a,n*4);if !b {return 0;}
    let i=0;while i<n {
        let k=0;while k<3 {ax_get_layers(p+80*k,a,i,k);k=k+1;}
        k=0;while k<3 {
            let mid=as_mid(p+240+80*k,p+80*k,p+80*((k+1)%3));
            if smooth {
                let v=load64(refs+24*i+8*k);let w=load64(refs+24*i+8*((k+1)%3));
                let e=aw_edge(edges,v,w);if !e {return asset_free(b);}
                ax_copy(mid,e+80,24);ax_copy(p+80*k,v+120,24);
            }
            k=k+1;
        }
        if !as_patch(b,p,load64(asset_triangle(a,i)+72),asset_source_node(a,i),asset_attributes(a,i)) {
            return asset_free(b);
        }
        i=i+1;
    }
    return b;
}
fn as_levels(a,levels,smooth) {
    if !asset_count(a) || levels<0 || levels>10 {return 0;}
    if !levels {return asset_clone(a);}
    if asset_count(a)>(2097152>>(2*levels)) {return 0;}
    let b=a;
    while levels>0 {
        let pool=ax_pool();let next=0;
        if pool {next=as_split(b,pool,smooth);ax_release(pool);}
        if b!=a {asset_free(b);}if !next {return 0;}
        b=next;levels=levels-1;
    }
    if smooth && !asset_smooth_normals(b,-65536) {return asset_free(b);}
    return b;
}
fn asset_subdivide(a,levels) {return as_levels(a,levels,0);}
fn asset_loop_subdivide(a,levels) {return as_levels(a,levels,1);}
