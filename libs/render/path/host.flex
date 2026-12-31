import "../../scene.flex";
import "../rdna_film/device.flex";
import "../rdna_mesh/builder.flex";
import "../rdna_mesh/leaves.flex";
import "bounds.flex";
// A mesh has one independent bottom-level tree and one copy of attributes
// regardless of instance count. Each triangle has 3 normals, 3 UV pairs
// and one material word (16 signed words). Zero normals use the face normal.
fn path_mesh(src,n,attributes) {
    return path_mesh_with_maps(src,n,attributes,0);
}
// Optional extra data contains UV1 and three signed tangent frames per
// triangle. A relative byte offset shares the material word with its ID.
// Unmapped meshes still have a 128-byte stride and need no extra storage.
fn path_mesh_with_maps(src,n,attributes,extra) {
    if n<1 || n>65535 {return 0;}
    let tree=mesh_build(src,n);if !tree {return 0;}
    let leaves=mesh_leaves(src,n);
    let bytes=128*n;if extra {bytes=bytes+144*n;}
    let mesh=alloc(96);let attr=alloc(bytes);
    if extra {sc_words(attr+n*128,extra,n*144);}
    let t=0;let maxmat=0;
    while t<n {
        let q=src+t*80;let out=attr+t*128;
        if attributes {sc_words(out,attributes+t*128,120);}
        else {
            let a=load64(q+24)-load64(q);let b=load64(q+32)-load64(q+8);let c=load64(q+40)-load64(q+16);
            let d=load64(q+48)-load64(q);let e=load64(q+56)-load64(q+8);let f=load64(q+64)-load64(q+16);
            let x=b*f-c*e;let y=c*d-a*f;let z=a*e-b*d;
            while sc_abs(x)>536870912 || sc_abs(y)>536870912 || sc_abs(z)>536870912 {x=x>>1;y=y>>1;z=z>>1;}
            if !sc_unit(out,x,y,z) {sc_v(out,0,65536,0);}
            sc_words(out+24,out,24);sc_words(out+48,out,24);
            let u=0;let v=8;
            if sc_abs(x)>sc_abs(y) && sc_abs(x)>sc_abs(z) {u=16;}
            else if sc_abs(y)>sc_abs(z) {v=16;}
            let j=0;
            while j<3 {
                store64(out+72+j*16,load64(q+j*24+u));store64(out+80+j*16,load64(q+j*24+v));j=j+1;
            }
        }
        let m=load64(q+72);let word=m;
        if extra {word=word|((128*n+t*16)<<16);}
        store64(out+120,word);if m>maxmat {maxmat=m;}
        t=t+1;
    }
    let k=0;
    while k<24 {
        let lo=load64(src+k);let hi=lo;let j=0;
        while j<n {
            let a=0;
            while a<72 {
                let v=load64(src+j*80+a+k);
                if v<lo {lo=v;}if v>hi {hi=v;}a=a+24;
            }
            j=j+1;
        }
        store64(mesh+24+k,(lo+hi)/2);store64(mesh+48+k,(hi-lo)/2+1);k=k+8;
    }
    store64(mesh+72,maxmat);store64(mesh+80,n);
    store64(mesh+88,sc_words(alloc(80*n),src,80*n));
    let packed=path_pack_mesh(tree);h_assert(packed,"packed mesh nodes");
    store64(mesh,film_upload(packed,load64(packed)));
    syscall(11,packed,load64(packed),0,0,0,0);
    store64(mesh+8,film_upload(leaves,n*64));store64(mesh+16,film_upload(attr,bytes));
    syscall(11,tree,mesh_bytes(tree)+16*n,0,0,0,0);syscall(11,leaves,64*n,0,0,0,0);syscall(11,attr,bytes,0,0,0,0);
    return mesh;
}
fn path_mesh_drop(m) {
    if !m {return 0;}
    film_check(hsa_free(load64(m)));film_check(hsa_free(load64(m+8)));film_check(hsa_free(load64(m+16)));
    syscall(11,load64(m+88),load64(m+80)*80,0,0,0,0);
    return syscall(11,m,96,0,0,0,0);
}
// Independent of resolution. Buffers grow with the number of submitted
// objects and are reused on subsequent frames.
fn path_upload(ctx,w) {
    let gpu=path_try_upload(ctx,w,0);
    if !gpu {h_die(hsa_error());}
    return gpu;
}
// A bounded context borrows a slice of a larger allocation. Never free
// or resize that slice. The caller can recover by selecting another device.
fn path_try_upload(ctx,w,bounded) {
    let nodes=scene_build(w)/2;let materials=(load64(w+520)+1)*96;let objects=load64(w+512)*256;
    let lights=load64(w+256)*80;let jets=load64(w+488)*72;let prev=0;
    if load64(w+688) {prev=load64(w+512)*80;}
    let bytes=768+nodes+materials+objects+lights+jets+72+prev;
    if bytes>load64(ctx+8) {
        if bounded {return 0;}
        if load64(ctx) && hsa_free(load64(ctx)) {return 0;}
        store64(ctx,hsa_alloc_gpu(bytes*2));store64(ctx+8,0);
        if !load64(ctx) {return 0;}
        store64(ctx+8,bytes*2);
    }
    let gpu=load64(ctx);let mat=gpu+768;let obj=mat+materials;let bvh=obj+objects;let light=bvh+nodes;
    store64(w+360,mat);store64(w+368,obj);store64(w+376,bvh);store64(w+384,light);store64(w+496,light+lights);
    store64(w+120,0);
    if load64(w+600) {
        store64(w+120,light+lights+jets);if hsa_upload(load64(w+120),w+608,72) {return 0;}
    }
    store64(w+248,gpu+512);store64(w+768,0);
    if prev {
        store64(w+768,light+lights+jets+72);
        if hsa_upload(load64(w+768),load64(w+680),prev) {return 0;}
    }
    if hsa_upload(gpu+512,w+768,256) {return 0;}
    store64(w+392,nodes);let err=hsa_upload(gpu,w,512);store64(w+392,nodes*2);
    if err || hsa_upload(mat,load64(w+568),materials) {return 0;}
    if objects {
        let packed=alloc(nodes);if packed<=0 {return 0;}
        path_pack_nodes(packed,load64(w+584),nodes/32,0);
        err=hsa_upload(obj,load64(w+560),objects) || hsa_upload(bvh,packed,nodes);
        syscall(11,packed,nodes,0,0,0,0);
        if err {return 0;}
    }
    if lights && hsa_upload(light,load64(w+576),lights) {return 0;}
    if jets && hsa_upload(light+lights,w+1024,jets) {return 0;}
    return gpu;
}

// Seven planes of 64 words shared by the two material shader entry points.
fn path_queue_shade(mod,n,src,args) {
    return path_queue(mod,n,src,0,args,3584);
}

// Queue the ordered passes of one exposure together. The HSA wrapper
// copies all eight launch words into a unique slot before returning.
// Synchronize before wrapping either ring and at each CPU readback.
fn path_queue(mod,n,src,dst,args,shared) {
    return film_check(path_try_queue(mod,n,src,dst,args,shared,0));
}
fn path_try_queue(mod,n,src,dst,args,shared,finish) {
    let capacity=hsa_kernarg_slots;if hsa_queue_size<capacity {capacity=hsa_queue_size;}
    let sync=finish || (hsa_kernarg_slot+1)%capacity==0;
    return hsa_dispatch_3d(mod,(n+63)/64,1,1,64,1,1,shared,src,dst,n,args,sync);
}
