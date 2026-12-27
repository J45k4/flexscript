// Sampled implicit solids. A scalar field is data, never executable code.
// Nodes are stored with X varying fastest. Values below the requested level
// are inside. Six consistent tetrahedra share the same face diagonals across
// each grid boundary, avoiding ambiguous marching-cubes saddles.
import "refine.flex";
import "compute.flex";

fn cg_field(lo,hi,nx,ny,nz) {
    if nx<1 || ny<1 || nz<1 || nx>64 || ny>64 || nz>64 {
        return cg_fail("An implicit grid needs 1 to 64 cells along each axis");
    }
    if !hg_in_range(lo) || !hg_in_range(hi) || load64(hi)-load64(lo)<1000*nx
        || load64(hi+8)-load64(lo+8)<1000*ny || load64(hi+16)-load64(lo+16)<1000*nz {
        return cg_fail("Grid bounds must be ordered with at least 0.001 mm between samples");
    }
    let count=(nx+1)*(ny+1)*(nz+1);let field=m_take(48);let samples=m_take(count*8);
    store64(field,nx);store64(field+8,ny);store64(field+16,nz);
    store64(field+24,lo);store64(field+32,hi);store64(field+40,samples);
    let i=0;while i<count {store64(samples+i*8,1000000000001);i=i+1;}
    return field;
}
fn im_index(field,x,y,z) {
    if !field || x<0 || y<0 || z<0 || x>load64(field) || y>load64(field+8) || z>load64(field+16) {
        return cg_fail("Implicit sample outside the grid");
    }
    return load64(field+40)+((z*(load64(field+8)+1)+y)*(load64(field)+1)+x)*8;
}
fn im_position(field,x,y,z) {
    let a=load64(field+24);let b=load64(field+32);
    return cg_v(load64(a)+(load64(b)-load64(a))*x/load64(field),
        load64(a+8)+(load64(b+8)-load64(a+8))*y/load64(field+8),
        load64(a+16)+(load64(b+16)-load64(a+16))*z/load64(field+16));
}
fn cg_field_point(field,x,y,z) {
    if !im_index(field,x,y,z) {return 0;}
    return im_position(field,x,y,z);
}
fn cg_field_set(field,x,y,z,value) {
    let addr=im_index(field,x,y,z);if !addr || !cg_step() {return 0;}
    if value< -1000000000000 || value>1000000000000 {return cg_fail("Implicit sample out of range");}
    store64(addr,value);return 1;
}
// Each of the 256 possible sign patterns uses the same oriented sections
// for every occurrence. Keep distinct crossing edges in first-use order
// followed by triples of indices into that list. A cube has 12 edges,
// 6 face diagonals, one body diagonal and at most 12 output triangles.
fn im_edge(pattern,a,b) {
    let slot=pattern+640+(a*8+b)*8;let id=load64(slot);
    if id {return id-8;}
    let offset=load64(pattern);
    store64(pattern+16+offset*2,a);store64(pattern+24+offset*2,b);
    store64(pattern,offset+8);store64(slot,offset+8);return offset;
}
fn im_emit(pattern,a,b,c,reverse) {
    if reverse {let swap=b;b=c;c=swap;}
    let offset=load64(pattern+8);let dst=pattern+336+offset;
    store64(dst,a);store64(dst+8,b);store64(dst+16,c);store64(pattern+8,offset+24);
    return 1;
}
fn im_tetra(pattern,mask,a,b,c,d) {
    // All six tetrahedra have positive orientation. Group the inside
    // corners first and reverse winding for each odd permutation.
    let odd=0;
    if !(mask&(1<<a)) && mask&(1<<b) {let t=a;a=b;b=t;odd=1;}
    if !(mask&(1<<c)) && mask&(1<<d) {let t=c;c=d;d=t;odd=1-odd;}
    if !(mask&(1<<a)) && mask&(1<<c) {let t=a;a=c;c=t;odd=1-odd;}
    if !(mask&(1<<b)) && mask&(1<<d) {let t=b;b=d;d=t;odd=1-odd;}
    if !(mask&(1<<b)) && mask&(1<<c) {let t=b;b=c;c=t;odd=1-odd;}
    if !(mask&(1<<a)) || mask&(1<<d) {return 0;}
    let p=im_edge(pattern,a,d);
    if !(mask&(1<<b)) {return im_emit(pattern,p,im_edge(pattern,a,b),im_edge(pattern,a,c),odd);}
    let q=im_edge(pattern,b,d);
    if mask&(1<<c) {return im_emit(pattern,p,q,im_edge(pattern,c,d),odd);}
    let r=im_edge(pattern,b,c);let s=im_edge(pattern,a,c);
    im_emit(pattern,p,q,r,odd);return im_emit(pattern,p,r,s,odd);
}
// Every tetrahedral edge connects comparable corners (a subset of
// +X,+Y,+Z). The first incident cell in XYZ scan order has corner 7
// as its high endpoint. A cut cannot lie on the outside boundary, so
// that cell always exists. Its seven slots are shared with later cells.
// Convert the local corner pairs to relative slot offsets once per case.
fn im_slot(a,b,nx,ny) {
    let delta=7-(a|b);
    let back=(delta&1)+((delta>>1)&1)*nx+(delta>>2)*nx*ny;
    return ((a^b)-1)*8-back*56;
}
fn im_compile(pattern,nx,ny) {
    let count=load64(pattern);let offsets=pattern+640;
    let i=0;let owned=0;
    while i<count {
        let a=load64(pattern+16+i*2);let b=load64(pattern+24+i*2);
        let slot=im_slot(a,b,nx,ny);
        store64(offsets+i,slot);
        if (a|b)==7 {
            store64(pattern+800+owned,a);store64(pattern+808+owned,b);store64(pattern+816+owned,slot);
            owned=owned+24;
        }
        i=i+8;
    }
    store64(pattern,owned);
    let at=pattern+336;let end=at+load64(pattern+8);
    while at<end {store64(at,load64(offsets+load64(at)));at=at+8;}
    return 0;
}
fn im_pattern(patterns,mask,nx,ny) {
    let slot=patterns+mask*8;let template=load64(slot);
    if !template {
        template=cg_zero_words(144);store64(slot,template);
        im_tetra(template,mask,0,1,3,7);im_tetra(template,mask,0,3,2,7);
        im_tetra(template,mask,0,2,6,7);im_tetra(template,mask,0,6,4,7);
        im_tetra(template,mask,0,4,5,7);im_tetra(template,mask,0,5,1,7);
        im_compile(template,nx,ny);
    }
    return template;
}
// Retain the exact coordinates from im_position. Consecutive cells
// share all three axis tables, including the last sample on each axis.
fn im_axes(field) {
    let axes=m_take(3*65*8);let k=0;
    while k<24 {
        let n=load64(field+k);let a=load64(load64(field+24)+k);
        let b=load64(load64(field+32)+k);let i=0;
        while i<=n {store64(axes+65*k+i*8,a+(b-a)*i/n);i=i+1;}
        k=k+8;
    }
    return axes;
}
fn im_cell(mesh,axes,x,y,z,offsets,level,point,first,slots,stats,pattern) {
    if !cg_charge(24) {return 0;}
    let edge=pattern+800;let stop=edge+load64(pattern);
    let px=axes+x*8;let py=axes+520+y*8;let pz=axes+1040+z*8;
    while edge<stop {
        cp_crossing(point,px,py,pz,first,offsets,level,edge);
        let count=load64(cg_mesh_vertices);
        let v=cg_weld(point);if !v {return 0;}
        if load64(cg_mesh_vertices)==count {store64(stats,1);}
        store64(slots+load64(edge+16),v);
        edge=edge+24;
    }
    let at=pattern+336;let end=at+load64(pattern+8);
    while at<end && !cg_error {
        let a=load64(slots+load64(at));let b=load64(slots+load64(at+8));let c=load64(slots+load64(at+16));
        if a!=b && b!=c && c!=a {ct_triangle(mesh,a,b,c);}
        at=at+24;
    }
    return !cg_error;
}
// For medium grids, record active cells and prefix offsets. Workers
// fill disjoint coordinate spans. The weld and final emission keep XYZ
// traversal order even when crossings coincide at the requested level.
// The same two rolling slabs and pattern offsets serve both paths.
fn im_batch(field,level,masks,axes,offsets,patterns,cache,stats) {
    let nx=load64(field);let ny=load64(field+8);let nz=load64(field+16);
    let cells=nx*ny*nz;
    if cells<2048 || cells>65536 || cg_work+32*cells>cg_work_limit {return 0;}
    let mark=m_mark();let rows=m_take(40*cells);let row=rows;
    let bytes=0;let size=0;let dy=(nx+1)*8;let dz=(ny+1)*dy;let z=0;
    while z<nz {
        let slots=cache+(z&1)*nx*ny*56;let stride= -ny;if z&1 {stride=ny;}
        let cases=patterns+(z&1)*2048;let y=0;
        while y<ny {
            let first=load64(field+40)+z*dz+y*dy;let x=0;
            while x<nx {
                let mask=0;
                if masks {mask=load64(masks);masks=masks+8;}
                else {mask=cg_cell_mask(first,dy,dz,level);}
                if mask && mask!=255 {
                    let pattern=im_pattern(cases,mask,nx,stride);
                    store64(row,pattern);store64(row+8,x|(y<<8)|(z<<16));store64(row+16,first);
                    store64(row+24,bytes);store64(row+32,slots);row=row+40;
                    bytes=bytes+load64(pattern);size=size+load64(pattern+8);
                }
                first=first+8;slots=slots+56;x=x+1;
            }
            y=y+1;
        }
        z=z+1;
    }
    // Bound a declined preflight as well as a successful batch.
    // The fallback streaming pass accounts for the cell work itself.
    if !cg_batch_in_time() {return 0;}
    let n=bytes/24;let active=(row-rows)/40;
    if !n || n>cg_vertex_limit || n>65536 || size>cg_triangle_limit*24 || size>2400000 {
        // The streaming path can still fit if coincident crossings weld.
        m_reset(mark);let j=0;
        while j<4096 {store64(patterns+j,0);j=j+8;}
        return 0;
    }
    if !cg_charge(cells*8+24*active) {return 0;}
    let points=m_take(bytes);let ctx=m_take(40);
    store64(ctx,rows);store64(ctx+8,axes);store64(ctx+16,offsets);store64(ctx+24,level);store64(ctx+32,points);
    cp_run(cp_field_job,ctx,active,512);
    let aliases=m_take(n*8);if !ct_weld_batch(points,n,aliases) {return 0;}
    store64(stats,cg_count(cg_mesh_vertices)!=n);
    let mesh=ct_mesh(size/24,0);let out=load64(mesh+16);let src=aliases;
    while rows<row {
        let pattern=load64(rows);let slots=load64(rows+32);
        let edge=pattern+800;let stop=edge+load64(pattern);
        while edge<stop {
            store64(slots+load64(edge+16),load64(src));src=src+8;edge=edge+24;
        }
        let at=pattern+336;let end=at+load64(pattern+8);
        while at<end {
            let a=load64(slots+load64(at));let b=load64(slots+load64(at+8));let c=load64(slots+load64(at+16));
            if a!=b && b!=c && c!=a {
                store64(out,a);store64(out+8,b);store64(out+16,c);out=out+24;
            }
            at=at+24;
        }
        rows=rows+40;
    }
    store64(mesh,(out-load64(mesh+16))/24);return mesh;
}
fn im_masks(field,level) {return im_grid_masks(field,level,0);}
// Medium-sized grids can be sampled and classified in host memory
// on a wide worker team. Avoid queue and staging costs in auto mode.
fn im_grid_masks(field,level,dual) {
    let nx=load64(field);let ny=load64(field+8);let nz=load64(field+16);
    let bytes=(nx+1)*(ny+1)*(nz+1)*8;
    if cg_compute_mode==1 && cp_width>=6 && nx*ny*nz<=65536 {cg_compute_cpu=cg_compute_cpu+1;return 0;}
    let job=cg_compute_prepare(cg_task_cells,nx*ny*nz,bytes,nx*ny*nz*8);
    if !job {return 0;}
    let words=cg_zero_words(8);store64(words,nx);store64(words+8,ny);store64(words+16,level);
    cg_compute_copy(load64(job),load64(field+40),bytes);
    store64(words+24,dual);
    let result=cg_compute_run(job,nx,ny,nz,words);
    if dual && result && !(load64(result)&65536) {
        return im_old_kernel("Cell kernel lacks dual masks");
    }
    return result;
}
fn im_old_kernel(why) {
    // Older v1 modules ignore the additional launch words. Their jobs
    // completed, but the result needs to be recomputed by the host.
    cg_compute_fallbacks=cg_compute_fallbacks+1;cg_compute_cpu=cg_compute_cpu+1;
    cg_compute_reason=why;return 0;
}
fn cg_isosurface(field,level) {
    if !field || level< -1000000000000 || level>1000000000000 {return cg_fail("Invalid implicit field or level");}
    let nx=load64(field);let ny=load64(field+8);let nz=load64(field+16);let z=0;
    let data=load64(field+40);
    while z<=nz && !cg_error {
        let y=0;
        while y<=ny && cg_charge(nx+1) {
            let x=0;
            while x<=nx {
                let v=load64(data);
                if v>1000000000000 {return cg_fail("Missing scalar sample in implicit grid");}
                if v<level && (!x || !y || !z || x==nx || y==ny || z==nz) {
                    return cg_fail("Implicit solid reaches the grid boundary; extend its bounds");
                }
                data=data+8;x=x+1;
            }
            y=y+1;
        }
        z=z+1;
    }
    if cg_error {return 0;}
    let offsets=m_take(64);let point=m_take(24);let patterns=cg_zero_words(512);let axes=im_axes(field);let i=0;
    while i<8 {
        store64(offsets+i*8,im_index(field,i&1,(i>>1)&1,i>>2)-load64(field+40));i=i+1;
    }
    let row=(nx+1)*8;let slab=(ny+1)*row;
    // Only the current and previous Z slabs can own a crossing.
    // Negate the slab stride on even passes to address the upper half
    // as the previous plane. Cache one set of offsets per parity.
    let cache=m_take(nx*ny*2*56);
    let masks=im_masks(field,level);
    let stats=cg_zero_words(1);let mesh=im_batch(field,level,masks,axes,offsets,patterns,cache,stats);
    if cg_error {return 0;}
    if !mesh {
        let capacity=nx*ny*nz;
        if capacity>cg_vertex_limit {capacity=cg_vertex_limit;}
        if capacity>65536 {capacity=65536;}
        cg_vertex_index(cg_table_size(capacity*2));cg_mesh_vertices=cg_reserve(capacity);
        mesh=ct_mesh(capacity*2,0);z=0;
        while z<nz && !cg_error {
            let slots=cache+(z&1)*nx*ny*56;let stride= -ny;if z&1 {stride=ny;}
            let cases=patterns+(z&1)*2048;
            let y=0;
            while y<ny && cg_charge(nx*8) {
                let x=0;
                while x<nx && !cg_error {
                    let offset=y*row+x*8;let first=load64(field+40)+z*slab+offset;
                    let mask=0;
                    if masks {mask=load64(masks);masks=masks+8;}
                    else {mask=cg_cell_mask(first,row,slab,level);}
                    if mask && mask!=255 {
                        im_cell(mesh,axes,x,y,z,offsets,level,point,first,slots,stats,im_pattern(cases,mask,nx,stride));
                    }
                    slots=slots+56;x=x+1;
                }
                y=y+1;
            }
            z=z+1;
        }
    }
    return im_finish(mesh,load64(stats));
}
fn im_finish(mesh,merged) {
    if cg_error {return 0;}
    if !load64(mesh) {return cg_fail("No surface crosses the sampled level");}
    // Tetrahedra and box caps use the same diagonals and shared cuts.
    // The oriented sections give exactly one fan around each crossing
    // unless different points were welded. Recheck those fans explicitly.
    if !merged || cm_paired(mesh) {
        store64(mesh+24,1);
        let result=cm_dense_surface(mesh,0,0);
        if result || cg_error {return result;}
    }
    return cm_finish(mesh,-1);
}
fn cg_implicit_sphere(center,radius,cells) {
    if radius<10000 || radius>5000000000 || cells<3 || cells>64 {
        return cg_fail("Implicit sphere needs a positive radius and 3 to 64 cells");
    }
    let r=radius+radius/10;let margin=cg_v(r,r,r);
    let field=cg_field(cg_sub(center,margin),hg_plus(center,margin),cells,cells,cells);
    if !field {return 0;}
    let z=0;
    while z<=cells && !cg_error {
        let y=0;
        while y<=cells && !cg_error {
            let x=0;
            while x<=cells && !cg_error {
                let p=im_position(field,x,y,z);
                cg_field_set(field,x,y,z,cg_distance(p,center)-radius);x=x+1;
            }
            y=y+1;
        }
        z=z+1;
    }
    return cg_isosurface(field,0);
}
// A finite sheet between the two gyroid isovalues +/-band (scale 10^6).
// Include a half-cell of exterior on every side. Strictly positive outer
// samples avoid pinched fans at intersections with the clipping planes.
fn cg_gyroid(size,period,band,cells) {
    if period<10000 || period>5000000000 || band<=0 || band>=1500000 || cells<4 || cells>64 {
        return cg_fail("Gyroid needs a positive period, band between 0 and 1.5, and 4 to 64 cells");
    }
    if !hg_in_range(size) || load64(size)<=0 || load64(size+8)<=0 || load64(size+16)<=0 {
        return cg_fail("Gyroid size must be positive and within the CAD workspace");
    }
    let h=2*(cells-1);let pad=cg_v(load64(size)/h,load64(size+8)/h,load64(size+16)/h);
    let field=cg_field(hg_negative(pad),hg_plus(size,pad),cells,cells,cells);
    if !field {return 0;}
    let trig=m_take((cells+1)*48);let i=0;
    while i<=cells {
        let k=0;
        while k<24 {
            let coord=load64(size+k)*(2*i-1)/h;
            let angle=(coord*360000/period)%360000;
            store64(trig+i*48+k,cg_sin(angle));store64(trig+i*48+24+k,cg_cos(angle));k=k+8;
        }
        i=i+1;
    }
    if !im_gyroid_samples(field,trig,band) {return 0;}
    return cg_isosurface(field,0);
}
// Treat the two isovalues separately. Applying abs before interpolation
// loses both crossings when an edge goes all the way through a thin wall.
// Include the negative faces in the scan. Each level has its own pair
// of rolling slabs. A cut at a lower boundary belongs to its box face,
// the other cuts are produced in the interior by the usual im_cell.
fn im_band_vertex(ctx,a,b,level) {
    let offsets=load64(ctx+16);let slot=0;
    if level {
        slot=load64(ctx+40)+im_slot(a,b,load64(ctx+152),load64(ctx+160));
        if level<0 {slot=slot+load64(ctx+144);}
    }else {slot=load64(ctx+136)+load64(offsets+a*8);}
    let v=load64(slot);if v {return v;}
    let point=load64(ctx+8);let px=load64(ctx+48);let py=load64(ctx+56);let pz=load64(ctx+64);
    if level {
        store64(ctx+72,a);store64(ctx+80,b);
        cp_crossing(point,px,py,pz,load64(ctx+32),offsets,level,ctx+72);
    }else {
        store64(point,load64(px+(a&1)*8));store64(point+8,load64(py+(a&2)*4));
        store64(point+16,load64(pz+(a&4)*2));
    }
    let count=load64(cg_mesh_vertices);
    v=cg_weld(point);
    if load64(cg_mesh_vertices)==count {store64(ctx+168,1);}
    store64(slot,v);return v;
}
// Walk one oriented box triangle. Append an interior corner, then the
// entering and leaving intersections in traversal order. On a scalar
// edge at most two points are added. Each clipped polygon is convex.
fn im_band_side(ctx,a,b,out) {
    let first=load64(ctx+32);let offsets=load64(ctx+16);let band=load64(ctx+24);
    let u=load64(first+load64(offsets+a*8));let v=load64(first+load64(offsets+b*8));
    if u>=band {
        if v>=band {return out;}
        store64(out,im_band_vertex(ctx,b,a,band));
    }else if u<= -band {
        if v<= -band {return out;}
        store64(out,im_band_vertex(ctx,b,a,-band));
    }else {store64(out,im_band_vertex(ctx,a,a,0));}
    out=out+8;
    if v>=band {store64(out,im_band_vertex(ctx,a,b,band));out=out+8;}
    else if v<= -band {store64(out,im_band_vertex(ctx,a,b,-band));out=out+8;}
    return out;
}
fn im_band_cap(ctx,a,b,c) {
    if !cg_charge(8) {return 0;}
    let ring=ctx+88;let end=im_band_side(ctx,a,b,ring);
    end=im_band_side(ctx,b,c,end);end=im_band_side(ctx,c,a,end);
    let p=ring+16;
    while p<end && !cg_error {
        let u=load64(ring);let v=load64(p-8);let w=load64(p);
        if u!=v && v!=w && w!=u {ct_triangle(load64(ctx),u,v,w);}
        p=p+8;
    }
    return !cg_error;
}
fn im_band_face(ctx,a,b,c,d) {
    im_band_cap(ctx,a,b,c);return im_band_cap(ctx,a,c,d);
}
fn im_clear_border(layer,n) {
    let end=layer+n*56;let p=layer;
    while p<end {store64(p,0);p=p+8;}
    let y=1;
    while y<n {
        p=layer+y*n*56;let stop=p+56;
        while p<stop {store64(p,0);p=p+8;}
        y=y+1;
    }
    return 0;
}
fn im_band(field,band) {
    let n=load64(field);let data=load64(field+40);let w=n+1;
    let row=w*8;let slab=w*row;let depth=slab*7;
    let cache=cg_zero_words(depth/2);let corners=cg_zero_words(w*w*w);
    let patterns=cg_zero_words(512);let offsets=m_take(64);let axes=im_axes(field);
    let i=0;
    while i<8 {
        store64(offsets+i*8,im_index(field,i&1,(i>>1)&1,i>>2)-data);i=i+1;
    }
    let capacity=n*n*n;if capacity>cg_vertex_limit {capacity=cg_vertex_limit;}
    if capacity>65536 {capacity=65536;}
    cg_vertex_index(cg_table_size(capacity*2));cg_mesh_vertices=cg_reserve(capacity);
    let mesh=ct_mesh(capacity*2,0);let point=m_take(24);
    // Cell context, temporary edge, six ring slots, strides and weld flag.
    let ctx=cg_zero_words(22);store64(ctx,mesh);store64(ctx+8,point);
    store64(ctx+16,offsets);store64(ctx+24,band);store64(ctx+144,depth*2);store64(ctx+152,w);
    let masks=im_grid_masks(field,band,1);let z=0;
    while z<n && !cg_error {
        let y=0;store64(ctx+64,axes+1040+z*8);
        let layer=cache+((z+1)&1)*depth;let stride=w;if z&1 {stride= -w;}
        let cases=patterns+(z&1)*2048;store64(ctx+160,stride);
        // Only the two leading borders need clearing when a slab is
        // reused. The interior overwrites every required slot first.
        if z {im_clear_border(layer,w);im_clear_border(layer+2*depth,w);}
        while y<n && cg_charge(n*16) {
            let x=0;let offset=z*slab+y*row;store64(ctx+56,axes+520+y*8);
            let slots=layer+((y+1)*w+1)*56;
            while x<n && !cg_error {
                let both=0;let first=data+offset;
                if masks {both=load64(masks);masks=masks+8;}
                else {both=cg_band_masks(first,row,slab,band);}
                let hi=both&255;let lo=(both>>8)&255;
                let border= !x || !y || !z || x==n-1 || y==n-1 || z==n-1;
                if border {
                    store64(ctx+32,first);store64(ctx+40,slots);store64(ctx+48,axes+x*8);
                    store64(ctx+136,corners+offset);
                    // Each quad uses its low-to-high diagonal as in im_tetra.
                    if !x {im_band_face(ctx,0,4,6,2);}
                    if !y {im_band_face(ctx,0,1,5,4);}
                    if !z {im_band_face(ctx,0,2,3,1);}
                }
                if hi && hi!=255 {
                    im_cell(mesh,axes,x,y,z,offsets,band,point,first,slots,ctx+168,im_pattern(cases,hi,w,stride));
                }
                if lo && lo!=255 {
                    im_cell(mesh,axes,x,y,z,offsets,-band,point,first,slots+depth*2,ctx+168,im_pattern(cases,lo,w,stride));
                }
                if border {
                    if x==n-1 {im_band_face(ctx,1,3,7,5);}
                    if y==n-1 {im_band_face(ctx,2,6,7,3);}
                    if z==n-1 {im_band_face(ctx,4,5,7,6);}
                }
                x=x+1;offset=offset+8;slots=slots+56;
            }
            y=y+1;
        }
        z=z+1;
    }
    return im_finish(mesh,load64(ctx+168));
}
// Sample both signed isovalues on the actual box, including its faces.
fn cg_gyroid_clipped(size,period,band,cells) {
    if !size || !hg_in_range(size) || period<10000 || period>5000000000
        || band<=0 || band>=1500000 || cells<4 || cells>64 {
        return cg_fail("Clipped gyroid needs a positive period, band between 0 and 1.5, and 4 to 64 cells");
    }
    let k=0;
    while k<24 {
        let span=load64(size+k);
        if span<=0 || 8*span>period*cells {return cg_fail("Clipped gyroid needs at least eight intervals per period");}
        k=k+8;
    }
    let trig=m_take((cells+2)*48);let scale=trig+(cells+1)*48;k=0;
    while k<24 {
        let span=load64(size+k);let next=load64(size+(k+8)%24);
        // For linear interpolation on the six tetrahedra, the mean
        // barycentric covariance is h_i^2/6 on the diagonal and h_i*h_j/12
        // off it (the mean of min(x,y)-xy on the unit square). Subtract
        // half its contraction with the Hessian of sin(x)cos(y). The
        // diagonal terms scale sin(x)cos(y), the mixed term adds cos(x)sin(y).
        // Angular steps are in 1e-8 rad, coefficients in billionths.
        let dx=span*628318531/(period*cells);let dy=next*628318531/(period*cells);
        store64(scale+k,1000000000+(dx*dx+dy*dy+60000000)/120000000);
        store64(scale+24+k,(dx*dy+60000000)/120000000);
        let i=0;
        while i<=cells {
            let phase=(span*i*360000+period*cells/2)/(period*cells);
            let slot=trig+i*48+k;
            store64(slot,cg_sin(phase%360000));store64(slot+24,cg_cos(phase%360000));i=i+1;
        }
        k=k+8;
    }
    let field=cg_field(cg_v(0,0,0),size,cells,cells,cells);
    if !field || !im_sample_grid(field,trig,band,1) {return 0;}
    return im_band(field,band);
}
fn im_gyroid_samples(field,trig,band) {return im_sample_grid(field,trig,band,0);}
fn im_sample_grid(field,trig,band,clip) {
    let n=load64(field)+1;let count=n*n*n;let data=load64(field+40);
    if !cg_charge(count) {return 0;}
    let job=0;
    if cg_compute_mode==1 && cp_width>=6 && count<=65536 {cg_compute_cpu=cg_compute_cpu+1;}
    else {job=cg_compute_prepare(cg_task_gyroid,count,(n+clip)*48,count*8);}
    if job {
        let words=cg_zero_words(8);store64(words,n);store64(words+8,band);
        store64(words+16,clip);cg_compute_copy(load64(job),trig,(n+clip)*48);
        let samples=cg_compute_run(job,n,n,n,words);
        if samples {
            // At the origin the signed field is zero. A v1 half-cell sampler writes band.
            if !clip || !load64(samples) {cg_compute_copy(data,samples,count*8);return 1;}
            im_old_kernel("Gyroid kernel lacks box clipping");
        }
    }
    let z=0;
    while z<n {
        let y=0;let w=trig+z*48;
        while y<n {
            let x=0;let v=trig+y*48;
            while x<n {
                let value=band;
                if clip {value=cg_gyroid_adjusted(trig+x*48,v,w,trig+n*48);}
                else if x && y && z && x<n-1 && y<n-1 && z<n-1 {
                    value=cg_gyroid_value(trig+x*48,v,w,band);
                }
                store64(data,value);data=data+8;x=x+1;
            }
            y=y+1;
        }
        z=z+1;
    }
    return 1;
}
