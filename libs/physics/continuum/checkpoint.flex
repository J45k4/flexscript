// Pointer-free restart of a prepared world into the same rest mesh.
// Store the rigid broad-phase permutation as well as positions. Contact
// impulses can depend on that stable order when projected intervals tie.
// Rest gradients, adjacency, BVH and scratch come from the destination.
// Borrowed event buffers remain bound and start a fresh log on restore.
import "solver.flex";
import "../../../lib/bytes.flex";

fn fem_checkpoint_size(w,bodies) {
    if !w || !load64(w+120) || bodies<load64(w+96) || bodies>load64(w+88) {return 0;}
    return 320+load64(w+328)*184+fem_node_count(w)*160+fem_element_count(w)*280+
           load64(w+56)*16+bodies*280;
}
fn fem_checkpoint_bytes(w) {
    if !w {return 0;}
    return fem_checkpoint_size(w,fem_body_count(w));
}
fn fem_checkpoint(w,dst,bytes) {
    if !w || dst<=0 || bytes<=0 || bytes!=fem_checkpoint_bytes(w) || !fem_check(w) {return 0;}
    store64(dst,0x314d45464c584c46);store64(dst+8,bytes);
    store64(dst+16,fem_node_count(w));store64(dst+24,fem_element_count(w));
    store64(dst+32,load64(w+56));store64(dst+40,fem_body_count(w));
    store64(dst+48,load64(w+96));store64(dst+56,load64(w+328));
    bytes_copy(dst+64,w+128,192);bytes_copy(dst+256,w+360,24);bytes_copy(dst+280,w+400,40);
    let p=dst+320;let i=0;
    while i<load64(w+328) {
        bytes_copy(p,load64(w+320)+192*i,184);p=p+184;i=i+1;
    }
    let size=fem_node_count(w)*160;
    bytes_copy(p,load64(w),size);p=p+size;
    i=0;
    while i<fem_element_count(w) {
        let e=fem_element(w,i);let k=0;
        while k<4 {
            let id=0;
            if k<fem_arity(e) {id=1+(fem_corner(e,k)-load64(w))/160;}
            store64(p+8*k,id);k=k+1;
        }
        store64(p+32,(load64(e+32)-load64(w+320))/192);
        bytes_copy(p+40,e+40,184);bytes_copy(p+224,e+360,56);p=p+280;i=i+1;
    }
    i=0;
    while i<load64(w+56) {
        // Plastic bending changes both the unloaded angle and total rotation.
        let hinge=load64(w+48)+112*i;
        store64(p,load64(hinge+40));store64(p+8,load64(hinge+64));p=p+16;i=i+1;
    }
    i=0;
    while i<fem_body_count(w) {
        let b=fem_body(w,i);let index=0;
        if load64(b+136) {index=1+(load64(b+136)-load64(w+24))/416;}
        bytes_copy(p,b,136);store64(p+136,index);bytes_copy(p+144,b+144,128);
        store64(p+272,(load64(load64(w+352)+i*8)-load64(w+72))/288);
        p=p+280;i=i+1;
    }
    return p==dst+bytes;
}
fn fem_snapshot_finite(p,n) {
    let i=0;
    while i<n {if !f64_is_finite(load64(p+i)) {return 0;}i=i+8;}
    return 1;
}
fn fem_snapshot_order(w,elements,bodies,n,seen) {
    let count=fem_element_count(w);let i=0;let fragments=0;
    while i<n {
        let b=bodies+280*i;let id=load64(b+136);let order=load64(b+272);
        if id<0 || id>count || order<0 || order>=n || load8(seen+order) ||
           !fem_snapshot_finite(b,136) || !fem_snapshot_finite(b+152,120) ||
           !fem_nonnegative(load64(b+160)) || !fem_positive(load64(b+120)) ||
           (load64(b+144)&-2) {return 0;}
        store8(seen+order,1);
        if id {
            if load8(seen+n+id-1) || !load64(elements+(id-1)*280+72) {return 0;}
            store8(seen+n+id-1,1);fragments=fragments+1;
        }
        i=i+1;
    }
    if fragments+load64(w+96)!=n {return 0;}
    i=0;
    while i<count {
        if (load64(elements+280*i+72)!=0)!=load8(seen+n+i) {return 0;}
        i=i+1;
    }
    return 1;
}
// Validate topology and all array indices before writing any live state.
fn fem_can_resume(w,src,bytes) {
    if !w || src<=0 || bytes<320 || load64(src)!=0x314d45464c584c46 ||
       load64(src+8)!=bytes || bytes!=fem_checkpoint_size(w,load64(src+40)) ||
       load64(src+16)!=fem_node_count(w) || load64(src+24)!=fem_element_count(w) ||
       load64(src+32)!=load64(w+56) || load64(src+48)!=load64(w+96) ||
       load64(src+56)!=load64(w+328) || load64(src+168) || !fem_snapshot_finite(src+64,256) {return 0;}
    let p=src+320;let i=0;
    while i<load64(w+328) {
        if bytes_common_prefix(p,load64(w+320)+192*i,184)!=184 {return 0;}
        p=p+184;i=i+1;
    }
    i=0;
    while i<fem_node_count(w) {
        if bytes_common_prefix(p+72,fem_node(w,i)+72,24)!=24 || !fem_snapshot_finite(p,160) ||
           !fem_nonnegative(load64(p+96)) || !fem_nonnegative(load64(p+104)) ||
           (load64(p+112)&-2) || load64(p+144)<0 || load64(p+144)>fem_element_count(w) {return 0;}
        p=p+160;i=i+1;
    }
    let elements=p;i=0;
    while i<fem_element_count(w) {
        let e=fem_element(w,i);
        if load64(p+40)!=fem_arity(e) || load64(p+32)!=(load64(e+32)-load64(w+320))/192 ||
           load64(p+48)!=load64(e+48) || load64(p+56)!=load64(e+56) ||
           load64(p+72)<0 || load64(p+72)>3 || !fem_snapshot_finite(p+64,216) ||
           !fem_nonnegative(load64(p+64)) || !fem_nonnegative(load64(p+88)) ||
           !fem_nonnegative(load64(p+112)) || !fem_nonnegative(load64(p+248)) {return 0;}
        let k=0;
        while k<4 {
            let id=0;
            if k<fem_arity(e) {id=1+(fem_corner(e,k)-load64(w))/160;}
            if id!=load64(p+k*8) {return 0;}k=k+1;
        }
        p=p+280;i=i+1;
    }
    if !fem_snapshot_finite(p,load64(w+56)*16) {return 0;}
    p=p+load64(w+56)*16;
    let size=load64(src+40)+fem_element_count(w)+1;
    let seen=alloc(size);if seen<=0 {return 0;}
    let ok=fem_snapshot_order(w,elements,p,load64(src+40),seen);
    syscall(11,seen,size,0,0,0,0);return ok;
}
fn fem_restore_validated(w,src) {
    bytes_copy(w+128,src+64,192);bytes_copy(w+360,src+256,24);bytes_copy(w+400,src+280,40);
    let p=src+320+load64(w+328)*184;
    let size=fem_node_count(w)*160;
    bytes_copy(load64(w),p,size);p=p+size;
    let i=0;
    while i<fem_element_count(w) {
        let e=fem_element(w,i);
        bytes_copy(e+40,p+40,184);bytes_copy(e+360,p+224,56);store64(e+352,0);
        p=p+280;i=i+1;
    }
    i=0;
    while i<load64(w+56) {
        let hinge=load64(w+48)+112*i;
        store64(hinge+40,load64(p));store64(hinge+64,load64(p+8));p=p+16;i=i+1;
    }
    store64(w+80,load64(src+40));i=0;
    while i<fem_body_count(w) {
        let b=fem_body(w,i);let id=load64(p+136);
        bytes_copy(b,p,136);store64(b+136,0);bytes_copy(b+144,p+144,128);
        if id {
            let e=fem_element(w,id-1);
            store64(e+352,b);store64(b+136,e);
        }
        store64(load64(w+352)+8*i,fem_body(w,load64(p+272)));
        p=p+280;i=i+1;
    }
    fem_events_clear(w);return 1;
}
fn fem_resume(w,src,bytes) {
    return fem_can_resume(w,src,bytes) && fem_restore_validated(w,src);
}
