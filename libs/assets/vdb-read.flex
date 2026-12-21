// Random field access for the version 225 FloatGrid profile in vdb.flex.
// Opening copies the file and indexes the grid descriptors. The first
// request for a channel decodes just that tree and caches its active sites.
import "vdb.flex";

// Reader: pool, field count, then 112 bytes per field. Fields hold name,
// scale, active count, roots, topology/blocks/end, bounds and sample array.
fn asset_vdb_drop(r) {if !r {return 0;}return ax_release(load64(r));}
fn asset_vdb_count(r) {if !r {return 0;}return load64(r+8);}
fn asset_vdb_name(r,i) {
    if i<0 || i>=asset_vdb_count(r) {return 0;}return load64(r+16+112*i);
}
fn avr_find(r,name) {
    if !name {return 0;}
    let i=0;while i<asset_vdb_count(r) {
        if ax_same(asset_vdb_name(r,i),name) {return r+16+i*112;}i=i+1;
    }
    return 0;
}
fn asset_vdb_voxel(r,name) {let g=avr_find(r,name);if !g {return 0;}return load64(g+8);}
fn asset_vdb_active(r,name) {let g=avr_find(r,name);if !g {return -1;}return load64(g+16);}

// A cursor never traverses a grid boundary. Lengths are unsigned u32.
fn avr_take(c,n) {
    let p=load64(c);if n<0 || n>load64(c+8)-p {return 0;}
    store64(c,p+n);return p;
}
fn avr_string(c,pool) {
    let size=avr_take(c,4);if !size {return 0;}
    let n=ax_word32(size);if !n || n>255 {return 0;}
    let p=avr_take(c,n);if !p || !ax_text(p,n) {return 0;}return ax_slice(pool,p,n);
}
fn avr_match(c,s) {
    let n=ax_len(s);let p=avr_take(c,n+4);if !p || ax_word32(p)!=n {return 0;}
    let i=0;while i<n {if load8(p+4+i)!=load8(s+i) {return 0;}i=i+1;}return 1;
}
fn avr_int(p) {return (ax_word32(p)<<32)>>32;}
fn avr_xyz(p,s) {return ax_xyz(p,avr_int(s),avr_int(s+4),avr_int(s+8));}
fn avr_box(c,field) {
    if !avr_match(c,"vec3i") {return 0;}
    let p=avr_take(c,16);if !p || ax_word32(p)!=12 {return 0;}return avr_xyz(field,p+4);
}
fn avr_metadata(c,pool,g) {
    let p=avr_take(c,8);if !p || ax_word32(p)!=2 {return 0;}
    let n=ax_word32(p+4);if n>64 {return 0;}
    let i=0;let flags=0;
    while i<n {
        let key=avr_string(c,pool);if !key {return 0;}
        let bit=0;
        if ax_same(key,"name") {
            bit=1;if !avr_match(c,"string") || !avr_match(c,load64(g)) {return 0;}
        }else if ax_same(key,"class") {
            bit=2;if !avr_match(c,"string") || !avr_match(c,"fog volume") {return 0;}
        }else if ax_same(key,"file_compression") {
            bit=4;if !avr_match(c,"string") || !avr_match(c,"active values") {return 0;}
        }else if ax_same(key,"file_voxel_count") {
            bit=8;if !avr_match(c,"int64") {return 0;}
            p=avr_take(c,12);if !p || ax_word32(p)!=8 {return 0;}
            let count=load64(p+4);if count<0 || count>16777216 {return 0;}
            store64(g+16,count);
        }else if ax_same(key,"file_bbox_min") {
            bit=16;if !avr_box(c,g+56) {return 0;}
        }else if ax_same(key,"file_bbox_max") {
            bit=32;if !avr_box(c,g+80) {return 0;}
        }else {
            if !avr_string(c,pool) {return 0;}
            p=avr_take(c,4);if !p || !avr_take(c,ax_word32(p)) {return 0;}
        }
        if flags&bit {return 0;}flags=flags|bit;i=i+1;
    }
    if !load64(g+16) {return flags==15;}
    if flags!=63 {return 0;}
    i=0;while i<24 {if load64(g+56+i)>load64(g+80+i) {return 0;}i=i+8;}
    return 1;
}
fn avr_transform(c,g) {
    if !avr_match(c,"UniformScaleMap") {return 0;}
    let p=avr_take(c,120);if !p {return 0;}
    let scale=load64(p);
    if scale<=0 || !f64_is_finite(scale) || f64_gt(scale,0x4140000000000000) {return 0;}
    let voxel=ax_q16(scale);
    if voxel<=0 || !ax_coord(voxel) || ax_from_q16(voxel)!=scale {return 0;}
    let inv=f64_div(0x3ff0000000000000,scale);
    let i=0;while i<5 {
        let x=scale;if i==2 {x=inv;}if i==3 {x=f64_mul(inv,inv);}
        if i==4 {x=f64_mul(inv,0x3fe0000000000000);}
        if load64(p)!=x || load64(p+8)!=x || load64(p+16)!=x {return 0;}
        p=p+24;i=i+1;
    }
    store64(g+8,voxel);return 1;
}
fn avr_index(c,r,base,length,count) {
    let pool=load64(r);let i=0;
    while i<count {
        let g=r+16+i*112;let name=avr_string(c,pool);
        if !name || avr_find(r,name) || !avr_match(c,"Tree_float_5_4_3") || !avr_match(c,"") {return 0;}
        store64(g,name);
        let offsets=avr_take(c,24);if !offsets {return 0;}
        let start=load64(offsets);let blocks=load64(offsets+8);let end=load64(offsets+16);
        if start!=load64(c)-base || blocks<start || end<blocks || end>length {return 0;}
        store64(c+8,base+blocks);
        if !avr_metadata(c,pool,g) || !avr_transform(c,g) {return 0;}
        let tree=avr_take(c,16);
        if !tree || ax_word32(tree)!=1 || ax_word32(tree+4) || ax_word32(tree+8) {return 0;}
        let roots=ax_word32(tree+12);let active=load64(g+16);
        if roots>8192 || roots>active || (!roots && active) || active>(end-blocks)/4 {return 0;}
        store64(g+24,roots);ax_xyz(g+32,load64(c),base+blocks,base+end);
        store64(c,base+end);store64(c+8,base+length);
        i=i+1;store64(r+8,i);
    }
    return load64(c)==base+length;
}
fn asset_vdb_reader(path) {
    let pool=ax_pool();if !pool {return 0;}
    let file=ax_read(pool,path);
    if !file || load64(file+8)<65 {return ax_release(pool);}
    let base=load64(file);let length=load64(file+8);
    if load64(base)!=0x56444220 || ax_word32(base+8)!=225 || load8(base+20)!=1 ||
        ax_word32(base+57) {return ax_release(pool);}
    let count=ax_word32(base+61);if count<1 || count>256 {return ax_release(pool);}
    let c=ax_take(pool,16);let r=ax_take(pool,16+count*112);if !r || !c {return ax_release(pool);}
    store64(r,pool);store64(c,base+65);store64(c+8,base+length);
    if !avr_index(c,r,base,length,count) {return ax_release(pool);}return r;
}

// The topology stream carries one mask per leaf. The block stream repeats
// that mask before the packed values. Traverse both in the same Z-fast order.
fn avr_next(mask,bits,k) {
    while k<bits {
        if !load8(mask+(k>>3)) {k=(k|7)+1;}
        else if av_bit(mask,k) {return k;}
        else {k=k+1;}
    }
    return bits;
}
fn avr_node(c,bytes) {
    let p=avr_take(c,2*bytes+1);if !p || load8(p+2*bytes) {return 0;}
    let i=0;while i<bytes {if load64(p+bytes+i) {return 0;}i=i+8;}
    return p;
}
fn avr_ordered(a,b) {
    let i=0;while i<12 {
        let x=avr_int(a+i);let y=avr_int(b+i);
        if x!=y {return x<y;}i=i+4;
    }
    return 0;
}
// Walk state: topology cursor, block cursor, sample cursor and end,
// measured minimum and maximum. The zero background needs no sample.
fn avr_leaf(c,x,y,z) {
    let mask=avr_take(c,64);let values=avr_take(c+16,65);
    if !mask || !values || load8(values+64) {return 0;}
    let i=0;while i<64 {if load64(mask+i)!=load64(values+i) {return 0;}i=i+8;}
    i=avr_next(mask,512,0);if i==512 {return 0;}
    while i<512 {
        let p=load64(c+32);let src=avr_take(c+16,4);
        if p>=load64(c+40) || !src {return 0;}
        let bits=ax_word32(src);
        if !bits || bits>0x4a000000 {return 0;}
        // At the upper limit the writer can round up by one Q16 unit.
        let value=ax_min(137438953471,ax_q16(gpu_f32_unpack(bits)));
        if value<=0 {return 0;}
        ax_xyz(p,x+(i>>6),y+((i>>3)&7),z+(i&7));store64(p+24,value);
        let j=0;while j<24 {
            let v=load64(p+j);
            if v<load64(c+48+j) {store64(c+48+j,v);}
            if v>load64(c+72+j) {store64(c+72+j,v);}
            j=j+8;
        }
        store64(c+32,p+32);i=avr_next(mask,512,i+1);
    }
    return 1;
}
fn avr_tree(c,g,out) {
    let roots=load64(g+24);let previous=0;
    store64(c,load64(g+32));store64(c+8,load64(g+40));
    store64(c+16,load64(g+40));store64(c+24,load64(g+48));
    store64(c+32,out);store64(c+40,out+32*load64(g+16));
    ax_xyz(c+48,2147483647,2147483647,2147483647);
    ax_xyz(c+72,-2147483648,-2147483648,-2147483648);
    while roots {
        let p=avr_take(c,12);
        if !p || (previous && !avr_ordered(previous,p)) {return 0;}
        previous=p;let x=avr_int(p);let y=avr_int(p+4);let z=avr_int(p+8);
        if (x|y|z)&4095 {return 0;}
        let upper=avr_node(c,4096);if !upper {return 0;}
        let a=avr_next(upper,32768,0);if a==32768 {return 0;}
        while a<32768 {
            let lower=avr_node(c,512);if !lower {return 0;}
            let b=avr_next(lower,4096,0);if b==4096 {return 0;}
            let u=x+((a>>10)<<7);let v=y+(((a>>5)&31)<<7);let w=z+((a&31)<<7);
            while b<4096 {
                if !avr_leaf(c,u+((b>>8)<<3),v+(((b>>4)&15)<<3),w+((b&15)<<3)) {return 0;}
                b=avr_next(lower,4096,b+1);
            }
            a=avr_next(upper,32768,a+1);
        }
        roots=roots-1;
    }
    return load64(c)==load64(c+8) && load64(c+16)==load64(c+24) && load64(c+32)==load64(c+40) &&
        (!load64(g+16) || (ax_equal3(c+48,g+56) && ax_equal3(c+72,g+80)));
}
// Samples are borrowed from the reader. A present, empty field has a
// nonzero pointer and zero active count. A failed tree stays unavailable.
fn asset_vdb_samples(r,name) {
    let g=avr_find(r,name);if !g {return 0;}
    let old=load64(g+104);if old<0 {return 0;}if old {return old;}
    store64(g+104,-1);
    let data=ax_take(load64(r),ax_max(8,load64(g+16)*32));let c=ax_take(load64(r),96);
    if !data || !c || !avr_tree(c,g,data) {return 0;}
    store64(g+104,data);return data;
}
// Fill a caller-owned asset_vdb_grid descriptor. Require an exact scale and
// enough room for every active site. A failed read leaves the array intact.
fn asset_vdb_read(r,grid) {
    if !grid || !av_valid(grid) {return 0;}
    let g=avr_find(r,load64(grid));if !g || load64(g+8)!=load64(grid+64) {return 0;}
    let n=load64(g+16);let i=0;
    while n && i<24 {
        let lo=load64(grid+40+i);let end=lo+load64(grid+16+i);
        if load64(g+56+i)<lo || load64(g+80+i)>=end {return 0;}i=i+8;
    }
    let src=asset_vdb_samples(r,load64(grid));if !src {return 0;}
    let data=load64(grid+8);let nx=load64(grid+16);let ny=load64(grid+24);
    let size=nx*ny*load64(grid+32)*8;i=0;
    while i<size {store64(data+i,0);i=i+8;}
    i=0;while i<n {
        let p=src+i*32;
        let x=load64(p)-load64(grid+40);let y=load64(p+8)-load64(grid+48);let z=load64(p+16)-load64(grid+56);
        store64(data+8*(x+nx*(y+ny*z)),load64(p+24));i=i+1;
    }
    return 1;
}
