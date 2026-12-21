// Nondestructive world-space mesh operations. Derived assets own their arrays.
// Source node metadata remains a record of the imported hierarchy.
import "surface.flex";

fn aw_transformed(a,m,p) {
    if !ax_affine(m) {return 0;}
    let cof=m+128;let sign=ax_cofactor(cof,m);if sign== -2 {return 0;}
    let out=ax_derive(a,asset_count(a));if !out {return 0;}
    let i=0;
    while i<asset_count(a) {
        let flags=asset_attributes(a,i);if !sign {flags=flags&5;}
        let j=0;while j<3 {
            let from=j;if j && sign<0 {from=3-j;}
            let q=ax_get_layers(p+80*j,a,i,from);
            if !ax_point64(q,m,ax_from_q16(load64(q)),ax_from_q16(load64(q+8)),ax_from_q16(load64(q+16))) {
                return asset_free(out);
            }
            if flags&2 && !ax_normal64(q+40,cof,ax_from_q16(load64(q+40)),ax_from_q16(load64(q+48)),
                ax_from_q16(load64(q+56))) {return asset_free(out);}
            j=j+1;
        }
        if !ax_emit(out,p,p+80,p+160,load64(asset_triangle(a,i)+72),asset_source_node(a,i),flags) {
            return asset_free(out);
        }
        i=i+1;
    }
    return out;
}
fn asset_transform(a,matrix) {
    if !a || !matrix {return 0;}
    let m=alloc(496);if m<=0 {return 0;}
    let k=0;while k<128 {
        let v=load64(matrix+k);if !ax_coord(v) {return ax_drop(m,496);}
        store64(m+k,ax_from_q16(v));k=k+8;
    }
    let out=aw_transformed(a,m,m+256);ax_drop(m,496);return out;
}
fn asset_translate(a,x,y,z) {
    if !a || !ax_coord(x) || !ax_coord(y) || !ax_coord(z) {return 0;}
    let b=asset_clone(a);if !b {return 0;}
    let i=0;while i<asset_count(b) {
        let j=0;while j<72 {
            let q=asset_triangle(b,i)+j;let u=load64(q)+x;let v=load64(q+8)+y;let w=load64(q+16)+z;
            if !ax_coord(u) || !ax_coord(v) || !ax_coord(w) {return asset_free(b);}
            ax_xyz(q,u,v,w);j=j+24;
        }
        i=i+1;
    }
    return b;
}
fn aw_copy_image(pool,seen,source) {
    let entry=aw_entry(seen,source,0,0,0,1);if !entry {return 0;}
    if load64(entry+56) {return load64(entry+56);}
    let n=load64(source+8);let dst=ax_take(pool,32+n);if !dst {return 0;}
    let mime=ax_string(pool,load64(source+16));let uri=ax_string(pool,load64(source+24));
    if !mime || !uri {return 0;}
    ax_xyz(dst,dst+32,n,mime);store64(dst+24,uri);ax_copy(dst+32,load64(source),n);
    store64(entry+56,dst);return dst;
}
// Copy all factors and maps. Stage the 160-byte core and 24-byte optics
// record first, so an allocation failure leaves the live binding intact.
fn aw_copy_material(out,dst,a,src,seen,tmp) {
    let pool=load64(out+64);
    ax_copy(tmp,asset_material(a,src),160);ax_copy(tmp+160,ax_optics(a,src),24);
    let name=ax_string(pool,load64(tmp+104));if !name {return 0;}store64(tmp+104,name);
    let k=0;
    while k<6 {
        let t=asset_material_texture(a,src,k);
        if t {
            let binding=ax_take(pool,96);let image=aw_copy_image(pool,seen,load64(t));
            if !binding || !image {return 0;}
            ax_copy(binding,t,96);store64(binding,image);
            let ref=tmp+112+8*k;if k==5 {ref=tmp+176;}
            store64(ref,binding);
        }
        k=k+1;
    }
    ax_copy(asset_material(out,dst),tmp,160);ax_copy(ax_optics(out,dst),tmp+160,24);
    return 1;
}
fn asset_copy_material(out,dst,a,src) {
    if !asset_material(out,dst) || !asset_material(a,src) {return 0;}
    let temp=ax_pool();if !temp {return 0;}
    let seen=aw_table(temp,6,8);let tmp=ax_take(temp,184);
    let ok=seen && tmp && aw_copy_material(out,dst,a,src,seen,tmp);
    ax_release(temp);return ok;
}
fn aw_copy_part(out,a,matOffset,nodeOffset,seen) {
    let pool=load64(out+64);let i=1;
    let tmp=ax_take(load64(seen),184);if !tmp {return 0;}
    while i<=asset_material_count(a) {
        if !aw_copy_material(out,i+matOffset,a,i,seen,tmp) {return 0;}
        i=i+1;
    }
    i=0;while i<asset_node_count(a) {
        let node=ax_node(out,nodeOffset+i);ax_copy(node,ax_node(a,i),160);
        if load64(node)>=0 {store64(node,load64(node)+nodeOffset);}
        let name=ax_string(pool,load64(node+16));if !name {return 0;}store64(node+16,name);i=i+1;
    }
    let count=asset_count(a);let first=asset_count(out);
    ax_copy(asset_triangles(out)+first*80,asset_triangles(a),count*80);
    ax_copy(asset_uvs(out)+first*48,asset_uvs(a),count*48);
    if !ax_copy_uv1(out,a,first) {return 0;}
    ax_copy(asset_normals(out)+first*72,asset_normals(a),count*72);
    ax_copy(load64(out+56)+first*16,load64(a+56),count*16);store64(out+16,first+count);
    i=first;while i<first+count {
        let p=asset_triangle(out,i)+72;store64(p,load64(p)+matOffset);
        let tag=load64(out+56)+16*i;if load64(tag)>=0 {store64(tag,load64(tag)+nodeOffset);}i=i+1;
    }
    return 1;
}
fn asset_join(a,b) {
    if !a || !b {return 0;}
    let out=asset_create(asset_count(a)+asset_count(b),asset_material_count(a)+asset_material_count(b));
    if !out {return 0;}let pool=load64(out+64);
    let count=asset_node_count(a)+asset_node_count(b);
    if count {
        let nodes=ax_take(pool,160*count);if !nodes {return asset_free(out);}
        store64(out+72,count);store64(out+80,nodes);
    }
    let temp=ax_pool();if !temp {return asset_free(out);}
    let seen=aw_table(temp,asset_material_count(out),8);
    let ok=seen && aw_copy_part(out,a,0,0,seen) &&
        aw_copy_part(out,b,asset_material_count(a),asset_node_count(a),seen);
    ax_release(temp);if !ok {return asset_free(out);}return out;
}
fn aw_lerp(a,b,t) {return a+ax_round((b-a)*t,65536);}
fn aw_bilinear(samples,w,h,u,v) {
    let x=ax_clamp(u,0,65536)*(w-1);let y=ax_clamp(v,0,65536)*(h-1);
    let a=samples+8*((y>>16)*w+(x>>16));let b=a;let d=0;
    if (y>>16)+1<h {b=b+8*w;}if (x>>16)+1<w {d=8;}
    let s=aw_lerp(load64(a),load64(a+d),x&65535);
    let t=aw_lerp(load64(b),load64(b+d),x&65535);
    return aw_lerp(s,t,y&65535);
}
// Signed Q16 sample grid, scale and bias. Deliberately displace corners at
// discontinuous UVs/normals independently. Recompute shading normals after.
fn asset_displace(a,samples,w,h,scale,bias) {
    if !asset_count(a) || !samples || w<1 || w>16384 || h<1 || h>16384 || w*h>16777216 ||
        scale< -1073741824 || scale>1073741824 || !ax_coord(bias) {return 0;}
    let i=0;while i<w*h {
        let v=load64(samples+8*i);if v< -1073741824 || v>1073741824 {return 0;}i=i+1;
    }
    let b=asset_clone(a);if !b {return 0;}
    i=0;while i<asset_count(a) {
        if !(asset_attributes(a,i)&1) {return asset_free(b);}
        let c=0;while c<3 {
            let uv=asset_uv(a,i,c);let normal=asset_normal(a,i,c);
            let d=bias+ax_round(scale*aw_bilinear(samples,w,h,load64(uv),load64(uv+8)),65536);
            if !ax_coord(d) {return asset_free(b);}
            let k=0;while k<24 {
                let p=asset_triangle(b,i)+24*c+k;
                let v=load64(p)+ax_round(load64(normal+k)*d,65536);if !ax_coord(v) {return asset_free(b);}
                store64(p,v);k=k+8;
            }
            c=c+1;
        }
        i=i+1;
    }
    asset_flat_normals(b);return b;
}
