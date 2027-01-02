// WebGPU has no portable hardware ray-query operation. Build the two
// acceleration levels in Wasm. Shared triangle buffers stay in SDK order.
// Each 32-byte GPU node stores min.xyz, leaf, max.xyz, escape. A zero leaf
// descends to the next node. A miss skips the entire subtree. Escapes are
// absolute indices, so traversal needs no per-ray stack or recursion.
import "../scene/bins.flex";
import "ray-common.flex";

// Build records contain six fixed-point bounds and a 64-bit primitive
// reference. Use micrometres for triangles and millimetres for instances.
fn en_tree_triangle(box,v,ref) {
    let k=0;
    while k<12 {
        let a=render_load_f32(v+k,1000000);let b=render_load_f32(v+k+32,1000000);
        let d=render_load_f32(v+k+64,1000000);
        store64(box+k*2,en_min(a,en_min(b,d))-2);store64(box+24+k*2,en_max(a,en_max(b,d))+2);k=k+4;
    }
    store64(box+48,ref);return 1;
}
fn en_tree_instance(box,n,mesh) {
    // A display proxy may have a different local centre from the source.
    en_mesh_extent(box,n,mesh);let k=0;
    while k<24 {
        let shift=en_transform_axis(n,k,load64(mesh+40),load64(mesh+48),load64(mesh+56))-load64(n+240+k);
        store64(box+k,load64(box+k)+shift);store64(box+24+k,load64(box+24+k)+shift);k=k+8;
    }
    store64(box+48,load64(n)&65535);return 1;
}
fn en_tree_pack(node,box,den) {
    let k=0;
    while k<3 {
        let lo=load64(box+8*k);let hi=load64(box+24+8*k);
        // Keep the slab conservative through fixed-to-float rounding.
        render_float(node+k*4,lo-(render__abs(lo)>>21),den);
        render_float(node+16+k*4,hi+(render__abs(hi)>>21),den);k=k+1;
    }
    return 1;
}
// Reuse one partition workspace through the entire recursive build.
// t: node buffer, cursor, reference buffer (zero for the TLAS), reference
// word offset and cursor, partition pointers, 17 SAH bins, union scratch.
fn en_tree_build(t,ids,count,depth) {
    let index=load64(t+8);let node=load64(t)+index*32;store64(t+8,index+1);
    let joined=t+1152;let refs=load64(t+16);let i=0;
    store64(joined,0);
    while i<count {sc_join_box(joined,load64(ids+i*8),1);i=i+1;}
    let box=joined+8;let span=0;let k=0;
    while k<24 {span=en_max(span,load64(box+24+k)-load64(box+k));k=k+8;}
    en_tree_pack(node,box,1000+999000*(refs!=0));
    if refs && count<=4 {
        let first=load64(t+32);gui__put32(node+12,((load64(t+24)+first)<<3)|count);
        i=0;
        while i<count {gui__put32(refs+(first+i)*4,load64(load64(ids+8*i)+48));i=i+1;}
        store64(t+32,first+count);
    }else if count==1 {
        gui__put32(node+12,load64(load64(ids)+48));
    }else {
        let m=0;
        // Bound recursion even for coincident or exponentially spaced
        // centres. The median fallback still leaves every face reachable.
        if depth<28 && count>2 {m=sc_split_boxes(ids,load64(t+40),count,span,t+64,0);}
        if !m {m=count/2;}
        gui__put32(node+12,0);
        en_tree_build(t,ids,m,depth+1);en_tree_build(t,ids+8*m,count-m,depth+1);
    }
    gui__put32(node+28,load64(t+8));return index;
}
// Every packed word read here has a preceding word. End reads at the
// last byte of the field even for the final escape or triangle reference.
fn en_tree_word(p) {return (load64(p-4)>>32)&4294967295;}
// Retain the partition and references of deformable meshes only. Static
// geometry and film-only trees can release the entire upload buffer.
fn en_tree_keep(e,c,t,bytes) {
    let dest=en_alloc(bytes);if !dest {return 0;}
    store64(c+256,dest);store64(c+264,bytes);
    let i=1;
    while i<=load64(c+464) {
        let slot=en_ray_mesh(c,i);
        if load64(slot+16) {
            let size=load64(slot+16);let n=load64(en_mesh(e,i)+16)/3;
            en_copy(dest,load64(t)+load64(slot+8)*32,size);
            en_copy(dest+size,load64(t+16)+(load64(slot+24)-load64(t+24))*4,n*4);
            store64(slot+16,dest);dest=dest+size+((n*4+7)& -8);
        }
        i=i+1;
    }
    return 1;
}
fn en_tree_bottom(e,c,total,largest,ref_offset) {
    let bytes=total*68;let data=en_alloc(bytes);if !data {return 0;}
    store64(c+160,data);store64(c+168,bytes);
    let scratch=largest*72+1280;let t=en_alloc(scratch);if !t {return 0;}
    let ids=t+1280;let boxes=ids+largest*16;
    en_vec(t,data,0,data+total*64);store64(t+24,ref_offset/4);store64(t+40,ids+largest*8);
    let i=1;let keep=0;
    while i<=load64(c+464) {
        let slot=en_ray_mesh(c,i);
        if load64(slot) {
            let mesh=en_mesh(e,i);let j=0;let count=load64(mesh+16)/3;
            while j<count {
                let b=boxes+j*56;store64(ids+j*8,b);
                en_tree_triangle(b,load64(mesh)+96*j,load64(slot)+24*j);j=j+1;
            }
            let first=load64(t+24)+load64(t+32);
            let root=en_tree_build(t,ids,count,0);
            store64(slot+8,root);en_inc(e,ENGINE_AS_BUILDS,1);
            if !load64(c+112) && en_ray_dynamic(mesh) {
                let size=(load64(t+8)-root)*32;
                store64(slot+16,size);store64(slot+24,first);
                keep=keep+size+((count*4+7)& -8);
            }
        }
        i=i+1;
    }
    store64(c+24,load64(t+8)*32);
    let ok=!keep || en_tree_keep(e,c,t,keep);
    en_release(t,scratch);if !ok {return 0;}
    en_web_op(c,2,0,data,load64(c+24));en_web_op(c,1,ref_offset,data+total*64,total*4);
    en_inc(e,ENGINE_GEOMETRY_BYTES,total*4+load64(c+24));return 1;
}
// Compare finite binary32 coordinates in integer order. Merging existing
// children avoids inflating the bounds a second time on each refit.
fn en_tree_order(bits) {if bits&2147483648 {return -bits;}return bits;}
fn en_tree_merge(p,index) {
    let a=p+32;let b=p+(en_tree_word(a+28)-index)*32;
    let k=0;
    while k<28 {
        if k!=12 {
            let x=load64(a+k)&4294967295;let y=load64(b+k)&4294967295;
            if (en_tree_order(x)<en_tree_order(y))==(k<12) {gui__put32(p+k,x);}
            else {gui__put32(p+k,y);}
        }
        k=k+4;
    }
    return 1;
}
// Preserve the original absolute escape links and primitive references.
// Each edit changes only the vertices and packed bounds for one mesh.
fn en_tree_deform(e,c,slot,m) {
    let tree=load64(slot+16);if !tree {return 0;}
    let root=load64(slot+8);let count=en_tree_word(tree+28)-root;
    let refs=tree+count*32;let joined=c+2048;let b=joined+64;let i=count;
    while i {
        i=i-1;let p=tree+i*32;let leaf=en_tree_word(p+12);
        if leaf {
            let addr=refs+((leaf>>3)-load64(slot+24))*4;let j=0;
            store64(joined,0);
            while j<(leaf&7) {
                let vertex=en_tree_word(addr+j*4)-load64(slot);
                en_tree_triangle(b,load64(m)+vertex*4,vertex);sc_join_box(joined,b,1);j=j+1;
            }
            en_tree_pack(p,joined+8,1000000);
        }else {en_tree_merge(p,root+i);}
    }
    en_web_op(c,1,load64(slot)*4,load64(m),load64(m+8));
    en_web_op(c,2,root*32,tree,count*32);
    en_inc(e,ENGINE_GEOMETRY_BYTES,load64(m+8)+count*32);en_inc(e,ENGINE_AS_BUILDS,1);
    return en_ray_synced(slot,m);
}
fn en_tree_refit(tree,boxes,count) {
    let i=count*2-1;
    while i {
        i=i-1;let p=tree+i*32;let slot=load64(p+12)&4294967295;
        if slot {en_tree_pack(p,boxes+slot*56,1000);}
        else {en_tree_merge(p,i);}
    }
    return 1;
}
fn en_tree_top(e,c,count,rebuild) {
    let tree=load64(c+176);let old=load64(c+184);let boxes=load64(c+192);
    if rebuild {
        let t=c+2048;let ids=load64(c+200);
        en_vec(t,tree,0,0);store64(t+40,ids+load64(e)*8);
        en_tree_build(t,ids,count,0);
    }else {en_tree_refit(tree,boxes,count);}
    let bytes=(2*count-1)*32;let i=0;
    while i<bytes {
        if i>=load64(c+216) || !en_equal(tree+i,old+i,32) {
            en_copy(old+i,tree+i,32);en_web_op(c,3,i,tree+i,32);en_inc(e,ENGINE_INSTANCE_BYTES,32);
        }
        i=i+32;
    }
    store64(c+216,bytes);en_inc(e,ENGINE_AS_BUILDS,1);return 1;
}
