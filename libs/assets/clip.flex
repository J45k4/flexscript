// Q16 half-space clipping and closed Voronoi cells. Every intersection is
// evaluated in a canonical endpoint order so adjacent faces share identical
// quantized points even when they traverse the edge in opposite directions.
import "surface.flex";
import "polygon.flex";

fn ac_distance(plane,p) {return 2*aw_dot(plane,p)-load64(plane+24);}
fn ac_before(a,b) {
    let k=0;while k<24 {
        if load64(a+k)!=load64(b+k) {return load64(a+k)<load64(b+k);}k=k+8;
    }
    return 0;
}
fn ac_interpolate(dst,p,q,dp,dq) {
    if !ac_before(p,q) {let tmp=p;p=q;q=tmp;tmp=dp;dp=dq;dq=tmp;}
    let t=f64_div(f64_from_i64(dp),f64_from_i64(dp-dq));let k=0;
    while k<80 {
        let v=f64_add(f64_from_i64(load64(p+k)),f64_mul(t,f64_from_i64(load64(q+k)-load64(p+k))));
        store64(dst+k,f64_to_i64_round(v));k=k+8;
    }
    if !ax_normalize(dst+40) {ax_copy(dst+40,p+40,24);}return dst;
}
fn ac_face(a,i,plane,out,tmp) {
    let count=0;let list=tmp+240;let j=0;
    while j<3 {ax_get_layers(tmp+80*j,a,i,j);j=j+1;}
    j=0;while j<3 {
        let p=tmp+j*80;let q=tmp+((j+1)%3)*80;
        let dp=ac_distance(plane,p);let dq=ac_distance(plane,q);
        if dp<=0 && (!count || !ax_equal3(list+(count-1)*80,p)) {ax_copy(list+count*80,p,80);count=count+1;}
        if (dp<0 && dq>0) || (dp>0 && dq<0) {
            let v=ac_interpolate(list+count*80,p,q,dp,dq);
            if !count || !ax_equal3(list+(count-1)*80,v) {count=count+1;}
        }
        j=j+1;
    }
    if count>2 && ax_equal3(list,list+(count-1)*80) {count=count-1;}
    j=1;while j+1<count {
        let p=list+j*80;let q=p+80;
        if ax_face(tmp,list,p,q) {
            if !ax_emit(out,list,p,q,load64(asset_triangle(a,i)+72),asset_source_node(a,i),asset_attributes(a,i)) {return 0;}
        }
        j=j+1;
    }
    return 1;
}
fn ac_shell(a,plane,pool,solid) {
    let i=0;let needed=0;let positive=0;let negative=0;
    while i<asset_count(a) {
        let t=asset_triangle(a,i);let j=0;let outside=0;let on=0;
        while j<3 {
            let d=ac_distance(plane,t+j*24);
            if d>0 {outside=outside+1;positive=1;}else if d<0 {negative=1;}else {on=on+1;}
            j=j+1;
        }
        if outside<3 {needed=needed+1+(outside==1 && !on);}i=i+1;
    }
    if !positive {return asset_clone(a);}
    if solid && !negative {return ax_derive(a,0);}
    let tmp=ax_take(pool,560);if !tmp {return 0;}
    let b=ax_derive(a,needed);if !b {return 0;}
    i=0;while i<asset_count(a) {
        if !ac_face(a,i,plane,b,tmp) {return asset_free(b);}i=i+1;
    }
    return b;
}
// Recover unmatched directed edges from the clipped shell. A cap must use
// each boundary edge in the opposite direction. Reject branching cuts.
fn ac_boundaries(a,pool,vertices) {
    let edges=aw_table(pool,asset_count(a)*2,16);let temp=ax_take(pool,24);
    if !edges || !temp {return -1;}
    let i=0;while i<asset_count(a) {
        let t=asset_triangle(a,i);let k=0;while k<3 {
            let v=aw_position(vertices,t+24*k,0);if !v {return -1;}store64(temp+k*8,v);k=k+1;
        }
        k=0;while k<3 {
            let v=load64(temp+k*8);let w=load64(temp+((k+1)%3)*8);
            let e=aw_edge(edges,v,w);if !e || v==w || load64(e+64)>=2 || load64(e+56)==v {return -1;}
            store64(e+56,v);store64(e+64,load64(e+64)+1);k=k+1;
        }
        i=i+1;
    }
    let count=0;let e=load64(edges+16);
    while e {
        if load64(e+64)==1 {
            let dst=load64(e+56);let src=load64(e);if src==dst {src=load64(e+8);}
            if load64(src+56) || load64(dst+64) {return -1;}
            store64(src+56,dst);store64(dst+64,src);count=count+1;
        }
        e=load64(e+40);
    }
    return count;
}
// A central fan keeps all the edge samples of a convex cut. In particular
// it avoids near-collinear ears when a plane cuts through many triangles of
// the same face and their intersections have been rounded onto the Q16 grid.
fn ac_fan(out,corners,n,normal,material,center,scratch) {
    if n<4 {return 0;}
    let k=0;
    while k<40 {
        let sum=0;let j=0;while j<n {sum=sum+load64(corners+j*64+k);j=j+1;}
        store64(center+k,ax_round(sum,n));k=k+8;
    }
    ax_copy(center+40,normal,24);
    let i=0;
    while i<n {
        let p=corners+i*64;let q=corners+((i+1)%n)*64;
        if !ax_face(scratch,center,p,q) || aw_dot(scratch,normal)<=0 {return 0;}
        i=i+1;
    }
    i=0;
    while i<n {
        ax_emit(out,center,corners+i*64,corners+((i+1)%n)*64,material,-1,3);i=i+1;
    }
    return 1;
}
fn ac_cap(out,start,normal,material,corners,work,scratch,budget) {
    let n=0;let p=start;let done=0;
    while !done {
        if !p || load64(p+72) || n>=1024 {return 0;}
        let q=corners+n*64;ax_copy(q,p,24);ax_copy(q+40,normal,24);store64(p+72,1);
        if !n {ax_copy(scratch,p,24);ax_copy(scratch+24,p,24);}else {
            let k=0;while k<24 {
                store64(scratch+k,ax_min(load64(scratch+k),load64(p+k)));
                store64(scratch+24+k,ax_max(load64(scratch+24+k),load64(p+k)));k=k+8;
            }
        }
        p=load64(p+56);done=p==start;n=n+1;
    }
    let axis=0;
    if ax_abs(load64(normal+8))>ax_abs(load64(normal)) {axis=8;}
    if ax_abs(load64(normal+16))>ax_abs(load64(normal+axis)) {axis=16;}
    let i=0;while i<n {
        let q=corners+64*i;let u=aw_project(q,scratch,(axis+8)%24);
        if load64(normal+axis)<0 {u=65536-u;}
        store64(q+24,u);store64(q+32,aw_project(q,scratch,(axis+16)%24));i=i+1;
    }
    if ac_fan(out,corners,n,normal,material,work,scratch) {return n;}
    let size=ax_polygon_axis(corners,64,n,work,budget,axis);if !size {return 0;}
    i=0;while i<size {
        let index=work+24*i;
        let a=corners+64*load64(index);let b=corners+64*load64(index+8);let c=corners+64*load64(index+16);
        // An inward loop is a hole. Filling it would add material to a void.
        if !ax_face(scratch,a,b,c) || aw_dot(scratch,normal)<=0 || !ax_emit(out,a,b,c,material,-1,3) {return 0;}
        i=i+1;
    }
    return n;
}
fn ac_seal(shell,plane,pool,material) {
    let n=asset_count(shell);let vertices=aw_table(pool,n,24);if !vertices {return 0;}
    let border=ac_boundaries(shell,pool,vertices);if border<0 {return 0;}
    if !border {return asset_clone(shell);}
    let count=ax_min(border,1024);let corners=ax_take(pool,64*count);let work=ax_take(pool,48*count);
    let temp=ax_take(pool,80);if !corners || !work || !temp {return 0;}
    ax_copy(temp,plane,24);ax_normalize(temp);store64(temp+72,134217728);
    let out=ax_derive(shell,n+border);if !out {return 0;}
    ax_copy(asset_triangles(out),asset_triangles(shell),80*n);ax_copy(asset_uvs(out),asset_uvs(shell),48*n);
    ax_copy(asset_normals(out),asset_normals(shell),72*n);ax_copy(load64(out+56),load64(shell+56),16*n);store64(out+16,n);
    if !ax_copy_uv1(out,shell,0) {return asset_free(out);}
    let v=load64(vertices+16);
    while v {
        if load64(v+56) && !load64(v+72) {
            let used=ac_cap(out,v,temp,material,corners,work,temp+24,temp+72);
            if !used {return asset_free(out);}border=border-used;
        }
        v=load64(v+40);
    }
    if border {return asset_free(out);}return out;
}
fn ac_clip(a,plane,cap) {
    if !a || cap<0 || cap>asset_material_count(a) {return 0;}
    let pool=ax_pool();if !pool {return 0;}
    let shell=ac_shell(a,plane,pool,cap);let out=shell;
    if cap && asset_count(shell) {out=ac_seal(shell,plane,pool,cap);asset_free(shell);}
    ax_release(pool);
    if cap && asset_count(out) && !asset_is_closed(out) {return asset_free(out);}return out;
}
fn ac_public(a,x,y,z,d,cap) {
    if !a || !ax_coord(d) || x< -65536 || x>65536 || y< -65536 || y>65536 ||
        z< -65536 || z>65536 || (!x && !y && !z) {return 0;}
    let plane=alloc(32);if plane<=0 {return 0;}
    ax_xyz(plane,x,y,z);store64(plane+24,d*131072);
    let out=ac_clip(a,plane,cap);ax_drop(plane,32);return out;
}
// Keep n dot position <= d. All four plane inputs are Q16.
fn asset_clip(a,nx,ny,nz,d) {return ac_public(a,nx,ny,nz,d,0);}
fn asset_clip_solid(a,nx,ny,nz,d,capMaterial) {
    if !asset_material(a,capMaterial) || !asset_is_closed(a) {return 0;}
    return ac_public(a,nx,ny,nz,d,capMaterial);
}
fn ac_distance2(p,q) {
    let k=0;let d=0;
    while k<24 {
        let v=f64_from_i64(load64(q+k)-load64(p+k));
        d=f64_add(d,f64_mul(v,v));k=k+8;
    }
    return d;
}
fn ac_intersects(a,plane) {
    let i=0;
    while i<asset_count(a) {
        let t=asset_triangle(a,i);
        if ac_distance(plane,t)>0 || ac_distance(plane,t+24)>0 || ac_distance(plane,t+48)>0 {return 1;}
        i=i+1;
    }
    return 0;
}
fn ac_cell(a,p,order,n,cap,plane,first) {
    let out=asset_clone(a);let i=0;
    while i<n && out && asset_count(out) {
        let q=load64(order+16*((first+i)%n));
        ax_unit(plane,load64(q)-load64(p),load64(q+8)-load64(p+8),load64(q+16)-load64(p+16));
        store64(plane+24,aw_dot(plane,p)+aw_dot(plane,q));
        if ac_intersects(out,plane) {
            let next=ac_clip(out,plane,cap);asset_free(out);out=next;
        }
        i=i+1;
    }
    return out;
}
// A cell is the original solid intersected with the half-space nearer the
// selected site than each of its neighbors. Site records are Q16 XYZ triples.
fn asset_voronoi_cell(a,sites,count,index,capMaterial) {
    if !sites || count<1 || count>128 || index<0 || index>=count ||
        !asset_material(a,capMaterial) || !asset_is_closed(a) {return 0;}
    let i=0;while i<count*3 {if !ax_coord(load64(sites+i*8)) {return 0;}i=i+1;}
    let plane=alloc(32+16*count);if plane<=0 {return 0;}
    let p=sites+24*index;let order=plane+32;let n=0;i=0;
    // Near bisectors first often eliminate distant cuts entirely. An
    // equivalent order can avoid an intermediate sub-grid sliver.
    while i<count {
        if i!=index {
            let q=sites+24*i;let d=ac_distance2(p,q);if !d {return ax_drop(plane,32+16*count);}
            let k=n;
            while k>0 && load64(order+16*k-8)>d {
                ax_copy(order+16*k,order+16*k-16,16);k=k-1;
            }
            store64(order+16*k,q);store64(order+16*k+8,d);n=n+1;
        }
        i=i+1;
    }
    let out=ac_cell(a,p,order,n,capMaterial,plane,0);let retry=1;
    while !out && retry<n && retry<3 {
        out=ac_cell(a,p,order,n,capMaterial,plane,retry);retry=retry+1;
    }
    ax_drop(plane,32+16*count);return out;
}
