// OpenVDB FloatGrid fog export, file format 225. Native little-endian
// Tree_float_5_4_3 topology, uniform scale, active-mask compression only.
// Z varies fastest inside a node. Empty tiles have the zero background.
import "output.flex";
import "topology.flex";

fn av_u64(w,v) {store64(w+48,v);return ae_bytes(w,w+48,8);}
fn av_name(w,s) {ae_u32(w,ax_len(s));return ae_text(w,s);}
fn av_vec3i(w,p) {ae_u32(w,load64(p));ae_u32(w,load64(p+8));return ae_u32(w,load64(p+16));}
fn av_meta_text(w,key,text) {av_name(w,key);av_name(w,"string");return av_name(w,text);}
fn av_uuid(w) {
    let p=w+48;if syscall(318,p,16,0,0,0,0)!=16 {return 0;}
    store8(p+6,64|(load8(p+6)&15));store8(p+8,128|(load8(p+8)&63));
    let hex="0123456789ABCDEF";let k=0;
    while k<16 {
        if k==4 || k==6 || k==8 || k==10 {ae_char(w,45);}
        let c=load8(p+k);ae_char(w,load8(hex+(c>>4)));ae_char(w,load8(hex+(c&15)));k=k+1;
    }
    return 1;
}
fn av_scale(w,voxel) {
    av_name(w,"UniformScaleMap");
    let scale=ax_from_q16(voxel);let inverse=f64_div(0x3ff0000000000000,scale);
    let i=0;while i<5 {
        let v=scale;
        if i==2 {v=inverse;}if i==3 {v=f64_mul(inverse,inverse);}
        if i==4 {v=f64_mul(inverse,0x3fe0000000000000);}
        av_u64(w,v);av_u64(w,v);av_u64(w,v);i=i+1;
    }
    return 1;
}
fn av_bit(mask,i) {return (load8(mask+(i>>3))>>(i&7))&1;}
fn av_mark(mask,i) {
    let q=mask+(i>>3);store8(q,load8(q)|(1<<(i&7)));return 1;
}
fn av_inside(x) {return x>= -2147483648 && x<=2147483647;}
// Export record: pool, leaf map, active count, min, max, voxel size,
// ordered leaf pointers, root count, reusable mask, writer.
fn av_add(c,x,y,z,density) {
    if density<0 || !ax_coord(density) || !av_inside(x) || !av_inside(y) || !av_inside(z) {return 0;}
    if !density {return 1;}
    let leaf=aw_entry(load64(c+8),x>>3,y>>3,z>>3,0,1);if !leaf {return 0;}
    let index=((x&7)<<6)|((y&7)<<3)|(z&7);if av_bit(leaf+56,index) {return 0;}
    av_mark(leaf+56,index);
    gpu_store_u32(leaf+120+index*4,gpu_f32_pack(ax_from_q16(density)));
    if !load64(c+16) {ax_xyz(c+24,x,y,z);ax_xyz(c+48,x,y,z);}else {
        ax_xyz(c+24,ax_min(x,load64(c+24)),ax_min(y,load64(c+32)),ax_min(z,load64(c+40)));
        ax_xyz(c+48,ax_max(x,load64(c+48)),ax_max(y,load64(c+56)),ax_max(z,load64(c+64)));
    }
    store64(c+16,load64(c+16)+1);return 1;
}
fn av_upper(v) {return (((load64(v)>>4)&31)<<10)|(((load64(v+8)>>4)&31)<<5)|((load64(v+16)>>4)&31);}
fn av_lower(v) {return ((load64(v)&15)<<8)|((load64(v+8)&15)<<4)|(load64(v+16)&15);}
fn av_same_root(a,b) {
    return (load64(a)>>9)==(load64(b)>>9) && (load64(a+8)>>9)==(load64(b+8)>>9) &&
        (load64(a+16)>>9)==(load64(b+16)>>9);
}
fn av_before(a,b) {
    let k=0;while k<24 {
        let x=load64(a+k)>>9;let y=load64(b+k)>>9;if x!=y {return x<y;}k=k+8;
    }
    if av_upper(a)!=av_upper(b) {return av_upper(a)<av_upper(b);}return av_lower(a)<av_lower(b);
}
fn av_sort(c) {
    let table=load64(c+8);let n=load64(table+24);if !n {return 1;}
    let src=ax_take(load64(c),n*8);let dst=ax_take(load64(c),n*8);if !src || !dst {return 0;}
    let v=load64(table+16);let i=0;
    while v {store64(src+i*8,v);v=load64(v+40);i=i+1;}
    let width=1;
    while width<n {
        i=0;while i<n {
            let a=i;let mid=ax_min(i+width,n);let b=mid;let end=ax_min(i+width*2,n);
            while i<end {
                if b==end || (a<mid && av_before(load64(src+a*8),load64(src+b*8))) {
                    store64(dst+i*8,load64(src+a*8));a=a+1;
                }else {store64(dst+i*8,load64(src+b*8));b=b+1;}
                i=i+1;
            }
        }
        let tmp=src;src=dst;dst=tmp;width=width*2;
    }
    store64(c+80,src);let roots=1;i=1;
    while i<n {
        if !av_same_root(load64(src+8*i),load64(src+8*i-8)) {roots=roots+1;}i=i+1;
    }
    if roots>8192 {return 0;}store64(c+88,roots);return 1;
}
fn av_header(w,count) {
    av_u64(w,0x56444220);ae_u32(w,225);ae_u32(w,13);ae_u32(w,0);ae_char(w,1);
    if !av_uuid(w) {return 0;}
    ae_u32(w,0);return ae_u32(w,count);
}
fn av_preamble(c,w,name) {
    av_name(w,name);av_name(w,"Tree_float_5_4_3");av_name(w,"");
    let offsets=load64(w+32);av_u64(w,0);av_u64(w,0);av_u64(w,0);
    ae_u32(w,2);ae_u32(w,4+2*(load64(c+16)>0));
    av_meta_text(w,"class","fog volume");av_meta_text(w,"name",name);
    av_meta_text(w,"file_compression","active values");
    av_name(w,"file_voxel_count");av_name(w,"int64");ae_u32(w,8);av_u64(w,load64(c+16));
    if load64(c+16) {
        av_name(w,"file_bbox_min");av_name(w,"vec3i");ae_u32(w,12);av_vec3i(w,c+24);
        av_name(w,"file_bbox_max");av_name(w,"vec3i");ae_u32(w,12);av_vec3i(w,c+48);
    }
    av_scale(w,load64(c+72));
    ae_u32(w,1);ae_u32(w,0);ae_u32(w,0);ae_u32(w,load64(c+88));return offsets;
}
fn av_mask(w,mask,bytes) {
    // All non-child internal tiles have inactive background values. The mask
    // metadata byte 0 means no inactive values need to be stored explicitly.
    if !ae_bytes(w,mask,bytes) {return 0;}
    let i=0;while i<bytes {store64(mask+i,0);i=i+8;}
    return ae_bytes(w,mask,bytes) && ae_char(w,0);
}
fn av_topology(c,w) {
    let list=load64(c+80);let n=load64(load64(c+8)+24);let mask=load64(c+96);
    let i=0;while i<n {
        let root=load64(list+i*8);let k=0;
        while k<24 {ae_u32(w,(load64(root+k)>>9)<<12);k=k+8;}
        let limit=i;
        while limit<n && av_same_root(root,load64(list+8*limit)) {
            av_mark(mask,av_upper(load64(list+8*limit)));limit=limit+1;
        }
        if !av_mask(w,mask,4096) {return 0;}
        while i<limit {
            let group=av_upper(load64(list+8*i));let end=i;
            while end<limit && av_upper(load64(list+8*end))==group {
                av_mark(mask,av_lower(load64(list+8*end)));end=end+1;
            }
            if !av_mask(w,mask,512) {return 0;}
            while i<end {if !ae_bytes(w,load64(list+8*i)+56,64) {return 0;}i=i+1;}
        }
    }
    return 1;
}
fn av_payload(c,w,name) {
    let offsets=av_preamble(c,w,name);if !offsets || !av_topology(c,w) {return 0;}
    let blocks=load64(w+32);let list=load64(c+80);let n=load64(load64(c+8)+24);
    let i=0;while i<n {
        let leaf=load64(list+8*i);let mask=leaf+56;
        ae_bytes(w,mask,64);ae_char(w,0);
        let k=0;while k<512 {
            if av_bit(mask,k) && !ae_bytes(w,leaf+120+4*k,4) {return 0;}k=k+1;
        }
        i=i+1;
    }
    if !ae_flush(w) {return 0;}
    let tmp=load64(c+96);ax_xyz(tmp,offsets+24,blocks,load64(w+32));
    return syscall(18,load64(w),tmp,24,offsets,0,0)==24;
}
fn av_create(pool,voxel) {
    if voxel<1 || !ax_coord(voxel) {return 0;}
    let c=ax_take(pool,104);let table=aw_table(pool,32768,2112);let mask=ax_take(pool,4096);
    if !c || !table || !mask {return 0;}
    store64(c,pool);store64(c+8,table);store64(c+72,voxel);store64(c+96,mask);return c;
}
fn av_finish(c,path) {
    let pool=load64(c);if !av_sort(c) {return ax_release(pool);}
    let w=ae_open(pool,path);let ok=w && ae_close(w,av_header(w,1) && av_payload(c,w,"density"));
    ax_release(pool);return ok;
}
// Four signed words per sample: integer lattice X,Y,Z and Q16 density.
fn asset_vdb_write(path,samples,count,voxel) {
    if count<0 || count>16777216 || (count && !samples) {return 0;}
    let pool=ax_pool();if !pool {return 0;}let c=av_create(pool,voxel);if !c {return ax_release(pool);}
    let i=0;while i<count {
        let p=samples+32*i;
        if !av_add(c,load64(p),load64(p+8),load64(p+16),load64(p+24)) {return ax_release(pool);}
        i=i+1;
    }
    return av_finish(c,path);
}
// Build and release one sparse tree at a time. Grids can have disjoint
// active sets, including completely empty grids before a source ignites.
fn av_dense(w,name,data,nx,ny,nz,ox,oy,oz,voxel) {
    let pool=ax_pool();if !pool {return 0;}let c=av_create(pool,voxel);if !c {return ax_release(pool);}
    let i=0;while i<nx*ny*nz {
        if !av_add(c,ox+i%nx,oy+(i/nx)%ny,oz+i/(nx*ny),load64(data+i*8)) {return ax_release(pool);}
        i=i+1;
    }
    let ok=av_sort(c) && av_payload(c,w,name);ax_release(pool);return ok;
}
// Each 72-byte descriptor borrows its name and dense X-fastest Q16 array.
// A file can combine raw solver cells with a more finely sampled field.
fn asset_vdb_grid(p,name,data,nx,ny,nz,ox,oy,oz,voxel) {
    if !p {return 0;}
    ax_xyz(p,name,data,nx);ax_xyz(p+24,ny,nz,ox);ax_xyz(p+48,oy,oz,voxel);return p;
}
fn av_valid(p) {
    let nx=load64(p+16);let ny=load64(p+24);let nz=load64(p+32);
    let ox=load64(p+40);let oy=load64(p+48);let oz=load64(p+56);let voxel=load64(p+64);
    let n=ax_len(load64(p));
    return n && n<=255 && load64(p+8) && nx>0 && ny>0 && nz>0 && nx<=65536 && ny<=65536 && nz<=65536 &&
        nx*ny*nz<=16777216 && av_inside(ox) && av_inside(oy) && av_inside(oz) &&
        av_inside(ox+nx-1) && av_inside(oy+ny-1) && av_inside(oz+nz-1) && voxel>0 && ax_coord(voxel);
}
fn asset_vdb_write_grids(path,grids,count) {
    if !grids || count<1 || count>256 {return 0;}
    let i=0;
    while i<count {
        let p=grids+72*i;if !av_valid(p) {return 0;}
        let j=0;while j<i {if ax_same(load64(p),load64(grids+72*j)) {return 0;}j=j+1;}
        i=i+1;
    }
    let pool=ax_pool();if !pool {return 0;}
    let w=ae_open(pool,path);if !w {return ax_release(pool);}
    let ok=av_header(w,count);i=0;
    while ok && i<count {
        let p=grids+72*i;
        ok=av_dense(w,load64(p),load64(p+8),load64(p+16),load64(p+24),load64(p+32),
            load64(p+40),load64(p+48),load64(p+56),load64(p+64));i=i+1;
    }
    ok=ae_close(w,ok);ax_release(pool);return ok;
}
// Convenience form for a common lattice and a list of name/data pairs.
fn asset_vdb_write_fields(path,fields,count,nx,ny,nz,ox,oy,oz,voxel) {
    if !fields || count<1 || count>256 {return 0;}
    let grids=alloc(72*count);if grids<=0 {return 0;}
    let i=0;while i<count {
        let p=fields+16*i;
        asset_vdb_grid(grids+72*i,load64(p),load64(p+8),nx,ny,nz,ox,oy,oz,voxel);i=i+1;
    }
    let ok=asset_vdb_write_grids(path,grids,count);ax_drop(grids,72*count);return ok;
}
fn asset_vdb_write_dense(path,data,nx,ny,nz,ox,oy,oz,voxel) {
    let grid=alloc(72);if grid<=0 {return 0;}
    asset_vdb_grid(grid,"density",data,nx,ny,nz,ox,oy,oz,voxel);
    let ok=asset_vdb_write_grids(path,grid,1);ax_drop(grid,72);return ok;
}
