// Camera-independent visibility for diffuse sky light and finite emitters.
// Rasterize the scene, including offscreen geometry, into a small
// world-aligned opacity field. A ceiling and a tabletop can occupy the same
// column. Neither the camera depth nor the sun depth can represent that.
//
// The 128^3 base has four coverage samples per cell. Keep a separate hit
// count so removing one surface never erases overlapping geometry. Mips
// approximate projected coverage, not the average density of solid matter.
// All backends consume the same R8 levels and world-to-grid transform.
import "visibility.flex";

global en_vol_side=128;
global en_vol_levels=6;
global en_vol_bytes=2396736; // sum of edge^3 for edges 128,64,...,4
global en_vol_slot=264;
// Header: XYZ lower corner and cell size (mm), allocation bytes, high slot,
// ambient reach (mm) and gain, dirty bounds [min,max), scene bounds,
// 176 active hit cache, 256 six level descriptors (ptr, side, x,y,z,
// width,height,depth), 640 vertex scratch. Level data starts at 1024,
// followed by 32-bit hit counts with a guard word, then caster slots.
fn en_vol_counts(g) {return g+1024+en_vol_bytes;}
fn en_vol_slots(g) {return en_vol_counts(g)+en_vol_side*en_vol_side*en_vol_side*4+8;}
fn en_vol_create(e) {
    let bytes=en_vol_slots(0)+(load64(e)+1)*en_vol_slot;
    let g=en_alloc(bytes);if !g {return 0;}
    store64(e+7136,g);store64(g+32,bytes);store64(e+7144,1);
    // An edit can move the bounds without refitting the grid. Restore
    // the same sampling positions when effects return. en_vol_collect
    // below still checks that the current scene fits before using them.
    en_copy(g,e+8144,32);
    en_vec(g+64,en_vol_side,en_vol_side,en_vol_side);
    let at=g+1024;let level=0;let w=en_vol_side;
    while level<en_vol_levels {
        let d=g+256+level*64;store64(d,at);store64(d+8,w);
        at=at+w*w*w;w=w/2;level=level+1;
    }
    return g;
}
// Each slot stores the old mesh, cutout and affine transform (120 bytes),
// the desired mesh and cutout, cached world bounds, node revision (184)
// and up to eight coverage hits (192..263) for incremental removal.
fn en_vol_collect(e,g) {
    let root=load64(e+64);let n=load64(root+16);let slots=en_vol_slots(g);
    let count=0;let box=g+112;
    while n {
        if load64(n+320) && en_casts(e,n) {
            let index=load64(n)&65535;let s=slots+index*en_vol_slot;
            let mesh=en_mesh(e,load64(n+40));let mat=en_mat(e,load64(n+48));
            if load64(mat+80)<=0 {mat=0;}
            store64(g+40,en_max(load64(g+40),index));
            store64(s+120,mesh);store64(s+128,mat);
            // Mesh edits and inherited transforms both advance the node
            // revision. Avoid comparing 13 pose words for each static caster.
            if load64(s+184)!=load64(n+232) {en_mesh_extent(s+136,n,mesh);}
            let k=0;
            while k<24 {
                let lo=load64(s+136+k);let hi=load64(s+160+k);
                if !count || lo<load64(box+k) {store64(box+k,lo);}
                if !count || hi>load64(box+24+k) {store64(box+24+k,hi);}
                k=k+8;
            }
            count=count+1;
        }
        if load64(n+320) && load64(n+16) {n=load64(n+16);}else {n=en_after(n,root);}
    }
    if !count {return 0;}
    // Leave room to move before refitting. Keep the lattice fixed across
    // small edits and every camera, sun, material colour or focus change.
    let cell=load64(g+24);let span=0;let refit=!cell;let k=0;
    while k<24 {
        let lo=load64(box+k);let hi=load64(box+24+k);
        span=en_max(span,hi-lo);
        if lo<load64(g+k)+cell || hi>load64(g+k)+(en_vol_side-1)*cell {refit=1;}
        k=k+8;
    }
    if !refit && (cell<=1 || span>=cell*48) {return 1;}
    cell=(span+115)/116;store64(g+24,cell);k=0;
    while k<24 {
        store64(g+k,(load64(box+k)+load64(box+24+k))/2-cell*(en_vol_side/2));k=k+8;
    }
    return 2;
}
fn en_vol_hit(g,x,y,z,delta) {
    let cache=load64(g+176);
    if cache {
        let hits=load64(cache)+1;store64(cache,hits);
        if hits<=8 {store64(cache+hits*8,x|(y<<8)|(z<<16));}
        else {store64(g+176,0);}
    }
    let index=x+(y+z*en_vol_side)*en_vol_side;
    let count=en_vol_counts(g)+index*4;
    // Unaligned little-endian load with a padded final word. Preserve the
    // neighbouring count when updating the low half.
    let pair=load64(count);let total=(pair&0xffffffff)+delta;
    store64(count,(pair& ~0xffffffff)|(total&0xffffffff));
    let value=en_min(255,total*64);let p=g+1024+index;
    if load8(p)==value {return 1;}
    store8(p,value);
    if x<load64(g+64) {store64(g+64,x);}
    if y<load64(g+72) {store64(g+72,y);}
    if z<load64(g+80) {store64(g+80,z);}
    if x>=load64(g+88) {store64(g+88,x+1);}
    if y>=load64(g+96) {store64(g+96,y+1);}
    if z>=load64(g+104) {store64(g+104,z+1);}
    return 1;
}
fn en_vol_edge(a,b,x,y) {
    return (load64(b)-load64(a))*(y-load64(a+8))-(load64(b+8)-load64(a+8))*(x-load64(a));
}
fn en_vol_bias(a,b) {
    return load64(a+8)<load64(b+8) || (load64(a+8)==load64(b+8) && load64(a)>load64(b));
}
fn en_vol_uv(a,b,c,pa,pb,area) {
    let x=render_load_f32(a,1000000);let y=render_load_f32(b,1000000);let z=render_load_f32(c,1000000);
    return z+((x-z)*(pa*65536/area)+(y-z)*(pb*65536/area))/65536;
}
fn en_vol_covered(m,a,b,c,pa,pb,area) {
    let u=en_vol_uv(a+24,b+24,c+24,pa,pb,area);
    let v=en_vol_uv(a+28,b+28,c+28,pa,pb,area);
    return load8(en_texel(load64(m+56),m,u,v)+3)>=load64(m+80);
}
// Project onto the largest face of the area vector. Positions are in
// 1/256 cells. A half-open edge rule counts shared triangle edges once.
fn en_vol_triangle(g,a,b,c,src,mat,delta) {
    let axis=0;let area=en_vol_edge(a,b,load64(c),load64(c+8));let k=8;
    while k<24 {
        let q=en_vol_edge(a+k,b+k,load64(c+k),load64(c+k+8));
        if render__abs(q)>render__abs(area) {axis=k;area=q;}
        k=k+8;
    }
    if !area {return 0;}
    a=a+axis;b=b+axis;c=c+axis;
    let sb=src+32;let sc=src+64;
    if area<0 {let tmp=c;c=b;b=tmp;tmp=sb;sb=sc;sc=tmp;area= -area;}
    let x0=(en_min(load64(a),en_min(load64(b),load64(c)))+63)/128;
    let x1=(en_max(load64(a),en_max(load64(b),load64(c)))-64)/128;
    let y=(en_min(load64(a+8),en_min(load64(b+8),load64(c+8)))+63)/128;
    let y1=(en_max(load64(a+8),en_max(load64(b+8),load64(c+8)))-64)/128;
    if x0>x1 || y>y1 {return 0;}
    let da=(load64(b+8)-load64(c+8))*128;let db=(load64(c+8)-load64(a+8))*128;
    let fa=en_vol_bias(b,c);let fb=en_vol_bias(c,a);let fc=en_vol_bias(a,b);
    while y<=y1 {
        let pa=en_vol_edge(b,c,x0*128+64,y*128+64);let pb=en_vol_edge(c,a,x0*128+64,y*128+64);
        let x=x0;
        while x<=x1 {
            let pc=area-pa-pb;
            if pa>=fa && pb>=fb && pc>=fc && (!mat || en_vol_covered(mat,src,sb,sc,pa,pb,area)) {
                let z=(load64(a+16)*pa+load64(b+16)*pb+load64(c+16)*pc)/(area*256);
                if !axis {en_vol_hit(g,x/2,y/2,z,delta);}
                else if axis==8 {en_vol_hit(g,z,x/2,y/2,delta);}
                else {en_vol_hit(g,y/2,z,x/2,delta);}
            }
            pa=pa+da;pb=pb+db;x=x+1;
        }
        y=y+1;
    }
    return 1;
}
fn en_vol_vertex(g,pose,dst,x,y,z,scale,pitch) {
    let k=0;
    while k<24 {
        let d=(load64(pose+k)-load64(g+k))*1000+en_axis(pose+24+k,x,y,z)*scale/1000;
        let q=render__limit(d*256/pitch,0,en_vol_side*256-1);
        store64(dst+k,q);store64(dst+k+24,q);k=k+8;
    }
    return 1;
}
// en_box duplicates corners for normals and UVs. Opaque boxes need just
// eight position transforms. Match the diagonals and winding of en_box.
fn en_vol_box(g,pose,src,scale,pitch,delta) {
    let x=render_load_f32(src,1000000);let y= -render_load_f32(src+4,1000000);
    let z= -render_load_f32(src+8,1000000);let v=g+640;let i=0;
    while i<8 {
        en_vol_vertex(g,pose,v+i*48,x*((i&1)*2-1),y*((i&2)-1),z*(((i>>1)&2)-1),scale,pitch);
        i=i+1;
    }
    let axis=1;let u=2;let t=4;
    while axis<=4 {
        let a=v+axis*48;let b=a+u*48;let c=b+t*48;let d=a+t*48;
        en_vol_triangle(g,a,b,c,0,0,delta);en_vol_triangle(g,a,c,d,0,0,delta);
        a=v+u*48;c=v+t*48;
        en_vol_triangle(g,a,v,c,0,0,delta);en_vol_triangle(g,a,c,c+u*48,0,0,delta);
        let next=t;t=axis;axis=axis*2;u=next;
    }
    return 1;
}
fn en_vol_draw(g,pose,mesh,mat,delta) {
    let src=load64(mesh);let end=src+load64(mesh+8);let scale=load64(pose+96);
    let pitch=load64(g+24)*1000;
    if !mat && load64(mesh+120) && load64(mesh+16)==36 && !load64(mesh+48) {
        return en_vol_box(g,pose,src,scale,pitch,delta);
    }
    while src<end {
        let i=0;
        while i<3 {
            let v=src+i*32;let dst=g+640+i*48;
            let x=render_load_f32(v,1000000);let y=render_load_f32(v+4,1000000);
            en_vol_vertex(g,pose,dst,x,y,render_load_f32(v+8,1000000),scale,pitch);
            i=i+1;
        }
        en_vol_triangle(g,g+640,g+688,g+736,src,mat,delta);src=src+96;
    }
    return 1;
}
// A cell has two samples per axis. Use this fixed world-space footprint
// for solid primitive LOD, independent of the camera and direct shadows.
// Keep the original bounds for grid fitting and the exact UVs for masks.
fn en_vol_mesh(e,mesh,scale,cell) {
    let diameter=4*load64(mesh+64)*scale;
    while load64(mesh+120) && load64(mesh+72) && diameter<load64(mesh+80)*cell*1000 {
        let next=en_mesh(e,load64(mesh+72));
        // A user-supplied LOD can have an entirely different shape. Only
        // substitute concentric primitives with identical axial extents.
        if !load64(next+120) || load64(next+24)!=load64(mesh+24) ||
           !en_equal(next+40,mesh+40,24) {return mesh;}
        mesh=next;
    }
    return mesh;
}
// Every triangle projects onto two axes. If fewer than two axes of the
// conservative bounds contain a sample centre, no triangle can contribute.
fn en_vol_sampled(g,box) {
    let cell=load64(g+24);let k=0;let axes=0;
    while k<24 {
        // Raster vertices round down to 1/256 cell before projection.
        let lo=load64(box+k)-load64(g+k)-(cell+255)/256;
        let hi=load64(box+24+k)-load64(g+k);
        if (4*lo+cell-1)/(2*cell)<=(4*hi-cell)/(2*cell) {axes=axes+1;}
        k=k+8;
    }
    return axes>=2;
}
fn en_vol_erase(g,s) {
    // Overflow means no complete list was retained. Replay the old pose.
    let n=load64(s+192);
    if n>8 {return en_vol_draw(g,s+16,load64(s),load64(s+8),-1);}
    while n {
        let xyz=load64(s+192+n*8);
        en_vol_hit(g,xyz&255,(xyz>>8)&255,xyz>>16,-1);n=n-1;
    }
    return 1;
}
// An in-place vertex edit keeps the mesh pointer and can leave the pose
// unchanged. Retire each old contribution while its vertices still exist.
fn en_vol_before_mesh_edit(e,mesh) {
    let g=load64(e+7136);let slots=en_vol_slots(g);let i=1;
    while i<=load64(g+40) {
        let s=slots+i*en_vol_slot;
        if load64(s)==mesh {
            en_vol_erase(g,s);store64(s,0);store64(s+184,0);store64(e+7144,1);
        }
        i=i+1;
    }
    return 1;
}
fn en_vol_edit(e,g) {
    let mode=en_vol_collect(e,g);
    if !mode {return 0;}
    let slots=en_vol_slots(g);
    if mode==2 {
        let p=g+1024;
        while p<slots {store64(p,0);p=p+8;}
        en_vec(g+64,0,0,0);en_vec(g+88,en_vol_side,en_vol_side,en_vol_side);
    }
    let i=1;
    while i<=load64(g+40) {
        let s=slots+i*en_vol_slot;let mesh=load64(s+120);let mat=load64(s+128);
        let node=load64(e+64)+i*en_node_bytes;let pose=node+128;
        let revision=load64(node+232);
        if mesh && !mat {mesh=en_vol_mesh(e,mesh,load64(pose+96),load64(g+24));}
        // A tint can advance the revision without moving the caster.
        if mode==2 || mesh!=load64(s) || mat!=load64(s+8) ||
           (mesh && revision!=load64(s+184) && !en_equal(s+16,pose,104)) {
            if mode!=2 && load64(s) {en_vol_erase(g,s);}
            if mesh {
                store64(s+192,0);
                if en_vol_sampled(g,s+136) {
                    store64(g+176,s+192);en_vol_draw(g,pose,mesh,mat,1);store64(g+176,0);
                }
                en_copy(s+16,pose,104);
            }
            store64(s,mesh);store64(s+8,mat);
        }
        if mesh {store64(s+184,revision);}
        store64(s+120,0);store64(s+128,0);i=i+1;
    }
    store64(e+7144,0);return 1;
}
fn en_vol_sum(p,w) {return load8(p)+load8(p+1)+load8(p+w)+load8(p+w+1);}
fn en_vol_filter(d,src) {
    let dst=load64(d);let w=load64(d+8);let stride=w*2;
    let z=load64(d+32);let end=z+load64(d+56);
    while z<end {
        let y=load64(d+24);
        while y<load64(d+24)+load64(d+48) {
            let at=load64(d+16)+(y+z*w)*w;
            let p=src+(load64(d+16)+(y+z*stride)*stride)*2;
            let stop=at+load64(d+40);
            while at<stop {
                // Bias towards surface area (divide by four) over volume
                // (divide by eight) so a thin sheet survives at a distance.
                let sum=en_vol_sum(p,stride)+en_vol_sum(p+stride*stride,stride);
                store8(dst+at,en_min(255,(sum*14+32)/64));
                at=at+1;p=p+2;
            }
            y=y+1;
        }
        z=z+1;
    }
    return 1;
}
fn en_vol_levels_dirty(g,upload_all) {
    let changed=load64(g+88)>load64(g+64);
    if !changed && !upload_all {return 0;}
    let level=0;let bytes=0;
    while level<en_vol_levels {
        let d=g+256+level*64;let k=0;
        while k<24 {
            let begin=load64(g+64+k)>>level;let end=(load64(g+88+k)+(1<<level)-1)>>level;
            if upload_all {begin=0;end=load64(d+8);}
            store64(d+16+k,begin);store64(d+40+k,end-begin);k=k+8;
        }
        if level && changed {en_vol_filter(d,load64(d-64));}
        bytes=bytes+load64(d+40)*load64(d+48)*load64(d+56);level=level+1;
    }
    return bytes;
}
fn en_vol_wanted(e) {
    let flags=load64(e+168);let count=load64(load64(e+64)+320);
    if !(flags&ENGINE_SHADOW) || (!(flags&ENGINE_POST) && !load64(e+7080)) ||
       engine_backend(e)==ENGINE_RDNA || !count || load64(e+7144)==2 ||
       (!load64(e+280) && !load64(e+296)) {return 0;}
    // A lone SDK box, rounded box or sphere has no other receiver and
    // cannot shadow itself. A single imported mesh can contain a room.
    if count>1 {
        if load64(e+7136) {return 1;}
        // Avoid allocating the grid for a transparent/overlay-only scene.
        // A later pose, flag, mesh or opacity edit clears the empty mark.
        let root=load64(e+64);let item=load64(root+16);
        while item {
            if load64(item+320) && en_casts(e,item) {return 1;}
            if load64(item+320) && load64(item+16) {item=load64(item+16);}else {item=en_after(item,root);}
        }
        store64(e+7144,2);return 0;
    }
    if !load64(engine_packet(e)+144) {return 0;}
    let n=load64(load64(e+416));
    return en_casts(e,n) && !load64(en_mesh(e,load64(n+40))+120);
}
// Changes to the camera, light settings and lens jitter never voxelize a
// mesh. Only the six small dirty boxes cross the device boundary on edits.
fn en_vol_plan(e) {
    let p=engine_packet(e);let g=load64(e+7136);let u=e+7168;
    let fresh=!(load64(p+152)&2048);let gpu=engine_backend(e)>=ENGINE_GL && engine_backend(e)<=ENGINE_WEBGPU;
    let active=en_scene_quality(e)==ENGINE_FULL && en_vol_wanted(e);
    render__view_zero(u,32);
    if active {
        if !g {g=en_vol_create(e);fresh=1;}
        if !g {return 0;}
        store64(e+7136,g);
        if load64(e+7144) && !en_vol_edit(e,g) {store64(e+7144,2);active=0;}
    }
    if g && !active {
        en_copy(e+8144,g,32);en_release(g,load64(g+32));
        store64(e+7136,0);g=0;
    }
    if g {
        let bytes=en_vol_levels_dirty(g,fresh);
        // Mesh edits between frames also contribute to the next dirty box.
        en_vec(g+64,en_vol_side,en_vol_side,en_vol_side);en_vec(g+88,0,0,0);
        if bytes && gpu {
            en_inc(e,ENGINE_TEXTURE_BYTES,bytes);store64(p+128,load64(p+128)|4096);
        }
        let cell=load64(g+24);let reach=load64(e+7080);let strength=load64(e+7088);
        if !reach {reach=cell*18;strength=1050;}
        store64(g+48,reach);store64(g+56,strength);
        en_f4(u,load64(g),load64(g+8),load64(g+16),cell,1000);
        render_float(u+16,reach,cell);render_float(u+20,strength,1000);
        render_float(u+24,en_vol_side,1);render_float(u+28,en_vol_levels-1,1);
    }
    if fresh || !en_equal(u,e+7104,32) {
        en_copy(e+7104,u,32);
        if gpu {
            en_inc(e,ENGINE_UNIFORM_BYTES,32);store64(p+128,load64(p+128)|2048);
        }
        store64(p+152,load64(p+152)|2048);
    }
    return 1;
}
