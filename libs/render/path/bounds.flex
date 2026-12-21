// Device traversal nodes occupy one 32-byte sector. A branch stores the
// byte offset to the next sibling, an instance stores its index in the
// high word. Mesh leaves store the original material and triangle tag.
// Branch and instance bounds are in binary32, in the same units as the
// triangle intersection operands. Expand outwards before rounding.
import "../../../lib/gpu.flex";
fn path_bound(q,sign) {
    let v=q;if v<0 {v= -v;}
    return gpu_f32_from_i64(q+sign*(2+(v>>20)));
}
fn path_pack_nodes(dst,src,count,mesh) {
    let step=64;if mesh {step=80;}
    let i=0;
    while i<count {
        let tag=load64(src);
        if mesh && tag {store64(dst,tag);}else {
            if tag {store64(dst,(tag<<32)|32);}else {store64(dst,load64(src+56)/step*32);}
            let k=0;
            while k<24 {
                gpu_store_u32(dst+8+k/2,path_bound(load64(src+8+k),-1));
                gpu_store_u32(dst+20+k/2,path_bound(load64(src+32+k),1));
                k=k+8;
            }
        }
        dst=dst+32;src=src+step;i=i+1;
    }
    return count*32;
}
fn path_pack_mesh(tree) {
    let count=(load64(tree)-8)/80;let bytes=32+count*32;
    let packed=alloc(bytes);if packed<=0 {return 0;}
    store64(packed,bytes);path_pack_nodes(packed+32,tree+8,count,1);return packed;
}
