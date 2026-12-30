import "scene.flex";

// Generate a display proxy for a dense triangle list on first distant use.
// Only contract connected edges inside a small cell. The representative
// is an existing vertex, including its original normal and texture UV.
// Scratch vertex (56 bytes): source, parent, relative XYZ, cell, score.
fn en_detail_hash(key,mask) {
    let h=(key^(key>>31))*0x9e3779b97f4a7c15;
    return (h^(h>>29))&mask;
}
fn en_detail_vertex(v,src,m) {
    store64(v,src);store64(v+8,v);
    let k=0;let cell=1;let score=0;let normal=0;
    while k<3 {
        let p=render_load_f32(src+k*4,1000000)-load64(m+40+k*8)*1000;
        // 48 cells across the diameter. With a 24-pixel threshold the
        // diagonal is below one pixel in the full-quality projection.
        let x=p*6144/(load64(m+64)*1000);
        store64(v+16+k*8,x);
        let delta=(x&255)-128;score=score+delta*delta;
        let n=render_load_f32(src+12+k*4,1000);normal=normal+n*n;
        cell=cell*512+((x+6144)/256)*8+render__limit((n+1250)/500,0,4);
        k=k+1;
    }
    if normal<810000 || normal>1210000 {cell=0;}
    store64(v+40,cell);store64(v+48,score);return v;
}
// Weld only identical attribute tuples. The two sides of a UV seam or a
// hard normal split become boundary edges, which will be locked below.
fn en_detail_index(m,vertices,corners,table,mask) {
    let used=0;let i=0;
    while i<load64(m+16) {
        let p=load64(m)+i*32;
        let key=load64(p)*137+load64(p+8)*269+load64(p+16)*521+load64(p+24)*1031;
        let slot=en_detail_hash(key,mask);let tries=0;
        let v=load64(table+8*slot);
        while v && !en_equal(load64(v),p,32) {
            tries=tries+1;if tries>128 {return 0;}
            slot=(slot+1)&mask;v=load64(table+8*slot);
        }
        if !v {
            v=en_detail_vertex(vertices+used*56,p,m);used=used+1;
            store64(table+8*slot,v);
        }
        store64(corners+i*8,v);i=i+1;
    }
    return used;
}
// At most 786432 input corners. Two 20-bit vertex IDs leave separate
// bits for the first direction and its opposite twin.
fn en_detail_edge(vertices,table,mask,a,b) {
    if a==b {store64(a+40,0);return 1;}
    let lo=(en_min(a,b)-vertices)/56+1;let hi=(en_max(a,b)-vertices)/56+1;
    let key=(lo<<20)|hi;let dir=(a>b)<<40;
    let slot=en_detail_hash(key,mask);let tries=0;let old=load64(table+slot*8);
    while old && (old&0xffffffffff)!=key {
        tries=tries+1;if tries>128 {return 0;}
        slot=(slot+1)&mask;old=load64(table+slot*8);
    }
    if !old {store64(table+slot*8,key|dir);return 1;}
    if (old&(1<<41)) || (old&(1<<40))==dir {
        // Non-manifold or inconsistent winding.
        store64(a+40,0);store64(b+40,0);
    }
    store64(table+slot*8,old|(1<<41));return 1;
}
fn en_detail_lock(vertices,corners,count,table,mask) {
    render__view_zero(table,(mask+1)*8);let i=0;
    while i<count {
        let a=load64(corners+i*8);let b=load64(corners+i*8+8);let c=load64(corners+i*8+16);
        if !en_detail_edge(vertices,table,mask,a,b) || !en_detail_edge(vertices,table,mask,b,c) ||
           !en_detail_edge(vertices,table,mask,c,a) {return 0;}
        i=i+3;
    }
    i=0;
    while i<=mask {
        let k=load64(table+i*8);
        if k && !(k&(1<<41)) {
            store64(vertices+(((k>>20)&0xfffff)-1)*56+40,0);
            store64(vertices+((k&0xfffff)-1)*56+40,0);
        }
        i=i+1;
    }
    return 1;
}
fn en_detail_root(v) {
    while load64(v+8)!=v {
        let root=load64(load64(v+8)+8);store64(v+8,root);v=root;
    }
    return v;
}
fn en_detail_join(a,b) {
    if !load64(a+40) || load64(a+40)!=load64(b+40) {return 0;}
    a=en_detail_root(a);b=en_detail_root(b);if a==b {return 0;}
    if load64(a+48)<=load64(b+48) {store64(b+8,a);}else {store64(a+8,b);}
    return 1;
}
fn en_detail_target(v) {
    let root=load64(v+8);
    if !load64(root+40) {return v;}
    return root;
}
fn en_detail_normal(out,a,b,c) {
    let x=load64(b+16)-load64(a+16);let y=load64(b+24)-load64(a+24);let z=load64(b+32)-load64(a+32);
    let u=load64(c+16)-load64(a+16);let v=load64(c+24)-load64(a+24);let w=load64(c+32)-load64(a+32);
    return en_vec(out,y*w-z*v,z*u-x*w,x*v-y*u);
}
// Revert clusters that flip or flatten a remaining triangle. A change to
// one cluster can affect another face, so recheck before accepting it.
fn en_detail_check(corners,count,scratch) {
    let i=0;let kept=0;let changed=0;
    while i<count {
        let a=load64(corners+i*8);let b=load64(corners+i*8+8);let c=load64(corners+i*8+16);
        let x=en_detail_target(a);let y=en_detail_target(b);let z=en_detail_target(c);
        if x!=y && y!=z && z!=x {
            if a!=x || b!=y || c!=z {
                let prev=en_detail_normal(scratch,a,b,c);let next=en_detail_normal(scratch+24,x,y,z);
                if load64(prev)*load64(next)+load64(prev+8)*load64(next+8)+load64(prev+16)*load64(next+16)<=0 {
                    if a!=x {store64(x+40,0);}if b!=y {store64(y+40,0);}if c!=z {store64(z+40,0);}
                    changed=1;
                }
            }
            kept=kept+3;
        }
        i=i+3;
    }
    if changed {return -1;}
    return kept;
}
fn en_detail_reduce(e,m,vertices,corners,table,mask) {
    let count=load64(m+16);
    let used=en_detail_index(m,vertices,corners,table,mask);
    if !used || !en_detail_lock(vertices,corners,count,table,mask) {return 0;}
    let i=0;
    while i<count {
        let a=load64(corners+i*8);let b=load64(corners+i*8+8);let c=load64(corners+i*8+16);
        en_detail_join(a,b);en_detail_join(b,c);en_detail_join(c,a);
        i=i+3;
    }
    i=0;
    while i<used {
        let v=vertices+i*56;store64(v+8,en_detail_root(v));i=i+1;
    }
    let kept= -1;let tries=0;
    while kept<0 && tries<4 {kept=en_detail_check(corners,count,table);tries=tries+1;}
    if kept<3 || kept*4>count*3 {return 0;}
    // Compact the corner list in place to pointers into the immutable
    // source. The vertex work area can then hold the final triangle list.
    let dst=corners;i=0;
    while i<count {
        let x=en_detail_target(load64(corners+i*8));let y=en_detail_target(load64(corners+i*8+8));
        let z=en_detail_target(load64(corners+i*8+16));
        if x!=y && y!=z && z!=x {
            en_vec(dst,load64(x),load64(y),load64(z));dst=dst+24;
        }
        i=i+3;
    }
    i=0;
    while i<kept {en_copy(vertices+i*32,load64(corners+i*8),32);i=i+1;}
    let old=load64(e+112);let id=en_asset(e,vertices,kept*32,kept,0,0,0);
    // Every proxy vertex belongs to the source, so its original bounding
    // sphere remains conservative. Proxies never certify solid occlusion.
    if id>old {en_copy(en_mesh(e,id)+40,m+40,32);}
    return id;
}
// Optional prewarm for loading screens. A failed or unhelpful reduction
// leaves the source in use and is not retried on subsequent frames.
fn engine_prepare_lod(e,mesh) {
    let m=en_mesh(e,mesh);if !m {return 0;}
    if load64(m+32)!=1 {return load64(m+72);}
    store64(m+32,0);
    let count=load64(m+16);let slots=1;
    if count<12288 || count>786432 {return 0;}
    while slots<count+count/2 {slots=slots*2;}
    let bytes=count*64+slots*8;let v=en_alloc(bytes);if !v {return 0;}
    let id=en_detail_reduce(e,m,v,v+count*56,v+count*64,slots-1);
    en_release(v,bytes);
    if id {store64(m+32,2);store64(m+72,id);store64(m+80,24);}
    return id;
}
fn en_display_detail(e,id,millipixels,allow_auto) {
    let m=en_mesh(e,id);
    if allow_auto && millipixels<24000 && load64(m+32)==1 {engine_prepare_lod(e,id);}
    while load64(m+72) && millipixels<load64(m+80)*1000 {
        if load64(m+32)==2 && !allow_auto {return id;}
        id=load64(m+72);m=en_mesh(e,id);
    }
    return id;
}
