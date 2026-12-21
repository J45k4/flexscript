// Independent depth-sorted point images. Merge is a stable per-pixel
// depth merge. The first input is in front on equal Z. No volume intervals
// or translucency reconstruction is implied by first-surface coverage.
import "read.flex";

fn comp_points_create(w,h,n,space) {
    if !comp__size(w,h) || n<0 || n>67108864 || w*h>67108864 || space<0 || space>1 {return 0;}
    let size=80+(w*h+1)*8+n*32;
    let a=alloc(size);if a<=0 {return 0;}
    store64(a,w);store64(a+8,h);store64(a+16,n);store64(a+24,space);store64(a+32,size);
    let at=a+80+(w*h+1)*8;store64(a+40,at);store64(a+48,at+n*8);
    store64(a+56,at+n*16);store64(a+64,at+n*24);
    return a;
}
fn comp_points_close(a) {if !a {return 0;}return comp__release(a,load64(a+32));}
fn comp_points_offsets(a) {return a+80;}
fn comp_points_colors(a) {return load64(a+40);}
fn comp_points_alpha(a) {return load64(a+48);}
fn comp_points_z(a) {return load64(a+56);}
fn comp_points_ids(a) {return load64(a+64);}
fn comp_points_valid(a) {
    return a && comp__deep_check(load64(a),load64(a+8),a+80,load64(a+16),
        load64(a+48),load64(a+56),load64(a+64));
}
fn comp_points_write(a,path) {
    if !a {return 0;}
    return comp__deep_export(path,load64(a),load64(a+8),a+80,load64(a+16),
        load64(a+40),load64(a+48),load64(a+56),load64(a+64),load64(a+24),comp__point17,load64(a+72));
}
fn comp_points_read(r) {
    if !r || !comp_is_deep(r) || comp_channel_type(r,"A")<1 || comp_channel_type(r,"Z")<1 ||
       comp__find(r,"ZBack") {return 0;}
    let space=comp_space(r);if space== -1 {space=COMP_REC709;}
    let a=comp_points_create(comp_width(r),comp_height(r),comp_samples(r),space);
    if !a {return 0;}
    store64(a+72,(comp_origin_x(r)&4294967295)|(comp_origin_y(r)<<32));
    bytes_copy(a+80,comp_offsets(r),(comp_width(r)*comp_height(r)+1)*8);
    if !comp_read_triple(r,"R","G","B",load64(a+40),17) ||
       !comp_read_plane(r,"A",load64(a+48),12) || !comp_read_plane(r,"Z",load64(a+56),16) ||
       (comp__find(r,"ObjectID") && !comp_read_ids(r,load64(a+64))) || !comp_points_valid(a) {
        return comp_points_close(a);
    }
    return a;
}
fn comp_points_merge(a,b) {
    if !comp_points_valid(a) || !comp_points_valid(b) || load64(a)!=load64(b) ||
       load64(a+8)!=load64(b+8) || load64(a+24)!=load64(b+24) || load64(a+72)!=load64(b+72) {return 0;}
    let dst=comp_points_create(load64(a),load64(a+8),load64(a+16)+load64(b+16),load64(a+24));
    if !dst {return 0;}
    store64(dst+72,load64(a+72));
    let p=0;let left=0;let right=0;
    while p<load64(a)*load64(a+8) {
        let lEnd=load64(a+88+p*8);let rEnd=load64(b+88+p*8);
        if lEnd+rEnd-left-right>65536 {return comp_points_close(dst);}
        while left<lEnd || right<rEnd {
            let index=(left+right)*8;let src=a;let at=left*8;
            if right==rEnd || (left<lEnd && load64(load64(a+56)+at)<=load64(load64(b+56)+right*8)) {
                left=left+1;
            }else {src=b;at=right*8;right=right+1;}
            let k=40;
            while k<=64 {
                store64(load64(dst+k)+index,load64(load64(src+k)+at));k=k+8;
            }
        }
        store64(dst+88+p*8,left+right);p=p+1;
    }
    return dst;
}
// Per-object light adjustment before compositing. ID -1 includes sky.
// Tint is three Q12 factors in the usual 16-bit layout. Stored deep RGB
// has three 17-bit lanes to retain a stop above the normal film buffer.
fn comp_points_grade(a,id,gain,tint) {
    if !a || id< -1 || gain<0 || gain>1048576 {return 0;}
    let i=0;
    while i<load64(a+16)*8 {
        if id== -1 || load64(load64(a+64)+i)==id {
            let p=load64(a+40)+i;let c=load64(p);let rgb=0;let k=0;
            while k<3 {
                let x=(c>>(k*17))&131071;let t=(tint>>(k*16))&65535;
                rgb=rgb|(comp__clamp((x*t*gain+8388608)>>24,0,131071)<<(k*17));k=k+1;
            }
            store64(p,rgb);
        }
        i=i+8;
    }
    return 1;
}
// Flat premultiplied RGB, optional composite alpha, first depth and
// coverage of one object (including repeated appearances in a stack).
fn comp_points_resolve(a,rgb,alpha,depth,mask,id) {
    if !comp_points_valid(a) || rgb<=0 || alpha<0 || depth<0 || mask<0 || id<0 {return 0;}
    let p=0;let at=0;
    while p<load64(a)*load64(a+8) {
        let end=load64(a+88+p*8);let trans=16777216;
        let r=0;let g=0;let b=0;let z=0;let coverage=0;
        while at<end && trans {
            let c=load64(load64(a+40)+at*8);
            let opacity=load64(load64(a+48)+at*8);
            if !z && opacity {z=load64(load64(a+56)+at*8);}
            r=r+trans*(c&131071);g=g+trans*((c>>17)&131071);b=b+trans*((c>>34)&131071);
            let next=(trans*(4096-opacity)+2048)>>12;
            if mask && load64(load64(a+64)+at*8)==id {coverage=coverage+trans-next;}
            trans=next;at=at+1;
        }
        store64(rgb+p*8,comp_pack((r+8388608)>>24,(g+8388608)>>24,(b+8388608)>>24));
        if alpha {store64(alpha+p*8,(16777216-trans+2048)>>12);}
        if depth {store64(depth+p*8,z);}
        if mask {store64(mask+p*8,(coverage+2048)>>12);}
        at=end;p=p+1;
    }
    return 1;
}

// Write a transparent flat plate with nearest Z and the two strongest
// visible IDs. Retain the premultiplied convention of the point samples.
fn comp_points_flat_exr(a,path) {
    if !comp_points_valid(a) {return 0;}
    let w=load64(a);let h=load64(a+8);let bytes=w*h*8;
    let tmp=alloc(bytes*7);if tmp<=0 {return 0;}
    let alpha=tmp+bytes;let z=alpha+bytes;
    let first=z+bytes;let fa=first+bytes;let second=fa+bytes;let sa=second+bytes;
    let file=comp_exr_create(w,h,load64(a+24));
    let ok=file && comp_exr_origin(file,(load64(a+72)<<32)>>32,load64(a+72)>>32) &&
        comp_points_resolve(a,tmp,alpha,z,0,0) &&
        comp_deep_mattes(w,h,a+80,load64(a+16),comp_points_alpha(a),comp_points_z(a),
                         comp_points_ids(a),first,fa,second,sa) &&
        comp_exr_add(file,"R",tmp,COMP_EXR_R) && comp_exr_add(file,"G",tmp,COMP_EXR_G) &&
        comp_exr_add(file,"B",tmp,COMP_EXR_B) && comp_exr_add(file,"A",alpha,COMP_EXR_Q12) &&
        comp_exr_add(file,"Z",z,COMP_EXR_Q16) && comp_exr_objects(file,first,fa,second,sa) &&
        comp_exr_compression(file,COMP_EXR_RLE) && comp_exr_write(file,path);
    if file {comp_exr_free(file);}
    comp__release(tmp,bytes*7);return ok;
}
