// Shared shaded preview geometry for headless capture and native viewers.
import "appearance.flex";
import "project-data.flex";
import "render";

fn cad_preview_mesh(project) {
    let saved=pc_circle_smooth_render;
    let mark=m_mark();
    pc_circle_smooth_render=1;
    let mesh=cad_project_mesh(project);
    // Viewport-only circle subdivision can push an otherwise editable
    // assembly over its mesh budget. Retry the authored geometry with the
    // original limits. Any failure of that geometry still reaches recovery.
    let why=j_string(mesh,"error");
    if ((m_len(why)>=16 && m_eq(m_slice(why,16),"Preview exceeds "))
        || m_eq(why,"Geometry polygon/vertex limit exceeded"))
        && m_eq(j_string(cad_project_item(project),"type"),"assembly") {
        m_reset(mark);
        pc_circle_smooth_render=0;
        mesh=cad_project_mesh(project);
    }
    pc_circle_smooth_render=saved;
    return mesh;
}

fn cad_view_rgb(value,fallback) {
    if !cg_color(value) {return fallback;}
    let rgb=0;let i=1;while i<7 {rgb=rgb*16+j_hex(load8(value+i));i=i+1;}return rgb;
}

fn cad_view_color(vertex,rgb,mat_id) {
    let a=255-cad_clamp_int(mat_id,0,15);
    store8(vertex+12,rgb>>16);store8(vertex+13,rgb>>8);store8(vertex+14,rgb);store8(vertex+15,a);
}

fn cad_view_group_root(parent,x) {
    let r=x;
    while load64(parent+r*8)!=r {r=load64(parent+r*8);}
    while load64(parent+x*8)!=r {
        let next=load64(parent+x*8);store64(parent+x*8,r);x=next;
    }
    return r;
}
fn cad_view_edge_add(buckets,mask,edges,ecount_ptr,a,b,part_idx,tri) {
    if a>b {let tmp=a;a=b;b=tmp;}
    let h=((a*73856093)^(b*19349663)^(part_idx*83492791))&mask;
    let idx=load64(buckets+h*8);
    while idx>=0 {
        let e=edges+idx*56;
        if load64(e)==a && load64(e+8)==b && load64(e+16)==part_idx {
            if load64(e+32)<0 {store64(e+32,tri);}
            else {store64(e+40,1);}
            return 1;
        }
        idx=load64(e+48);
    }
    let cur=load64(ecount_ptr);
    let e=edges+cur*56;
    store64(e,a);store64(e+8,b);store64(e+16,part_idx);
    store64(e+24,tri);store64(e+32,-1);store64(e+40,0);
    store64(e+48,load64(buckets+h*8));
    store64(buckets+h*8,cur);
    store64(ecount_ptr,cur+1);
    return 1;
}

// Build the face adjacency in mesh order. Indices must stay local to their
// occurrence, even when two bodies have coincident edges. Each row holds
// three vertex indices, its normal, the part index, group and output slot.
fn cad_view_triangles(mesh,buf,count,tbuf,capacity) {
    let tcount=0;let raw_idx=0;let part_idx=0;let part=pc_first(j_get(mesh,"parts"));
    while part {
        let id=pc_first(j_get(part,"triangles"));
        while id {
            if raw_idx>=capacity || !load64(id+24) || !load64(load64(id+24)+24) {
                return cg_fail("Invalid CAD preview face count");
            }
            let a=j_value(id);id=load64(id+24);
            let b=j_value(id);id=load64(id+24);
            let c=j_value(id);id=load64(id+24);
            if a<0 || a>=count || b<0 || b>=count || c<0 || c>=count {
                return cg_fail("Invalid CAD preview vertex index");
            }
            let v0=buf+a*24;let v1=buf+b*24;let v2=buf+c*24;
            let e1=cg_v((load64(v1)-load64(v0))/1000,(load64(v1+8)-load64(v0+8))/1000,(load64(v1+16)-load64(v0+16))/1000);
            let e2=cg_v((load64(v2)-load64(v0))/1000,(load64(v2+8)-load64(v0+8))/1000,(load64(v2+16)-load64(v0+16))/1000);
            let n=cg_normal(cg_cross(e1,e2));
            if n {
                let row=tbuf+tcount*72;
                store64(row,a);store64(row+8,b);store64(row+16,c);
                m_copy(row+24,n,24);store64(row+48,part_idx);
                store64(row+56,tcount);store64(row+64,raw_idx);tcount=tcount+1;
            }
            raw_idx=raw_idx+1;
        }
        part=load64(part+24);part_idx=part_idx+1;
    }
    if raw_idx!=capacity {return cg_fail("Incomplete CAD preview mesh");}
    return tcount;
}

// Join coplanar faces, then smooth only shallow creases within each part.
fn cad_view_groups(tbuf,tcount,edges) {
    let i=0;
    let size=4096;while size<tcount {size=size*2;}
    let buckets=m_take(size*8);i=0;while i<size {store64(buckets+i*8,-1);i=i+1;}
    let ecount_ptr=m_take(8);store64(ecount_ptr,0);
    i=0;while i<tcount {
        let row=tbuf+i*72;let pid=load64(row+48);
        let a=load64(row);let b=load64(row+8);let c=load64(row+16);
        cad_view_edge_add(buckets,size-1,edges,ecount_ptr,a,b,pid,i);
        cad_view_edge_add(buckets,size-1,edges,ecount_ptr,b,c,pid,i);
        cad_view_edge_add(buckets,size-1,edges,ecount_ptr,c,a,pid,i);
        i=i+1;
    }
    let ecount=load64(ecount_ptr);
    let cparent=m_take(tcount*8);i=0;while i<tcount {store64(cparent+i*8,i);i=i+1;}
    i=0;while i<ecount {
        let e=edges+i*56;let t0=load64(e+24);let t1=load64(e+32);
        if t1>=0 && !load64(e+40) {
            if 1000000000-cg_dot(tbuf+t0*72+24,tbuf+t1*72+24)<500000 {
                let ra=cad_view_group_root(cparent,t0);let rb=cad_view_group_root(cparent,t1);
                if ra!=rb {store64(cparent+rb*8,ra);}
            }
        }
        i=i+1;
    }
    let max_smooth=m_take(tcount*8);cad_clear_bytes(max_smooth,tcount*8);
    i=0;while i<ecount {
        let e=edges+i*56;let t0=load64(e+24);let t1=load64(e+32);
        if t1>=0 && !load64(e+40) {
            let dot=cg_dot(tbuf+t0*72+24,tbuf+t1*72+24);
            let d=1000000000-dot;
            if d>=500000 && dot>=906307787 {
                let c0=cad_view_group_root(cparent,t0);let c1=cad_view_group_root(cparent,t1);
                if d>load64(max_smooth+c0*8) {store64(max_smooth+c0*8,d);}
                if d>load64(max_smooth+c1*8) {store64(max_smooth+c1*8,d);}
            }
        }
        i=i+1;
    }
    let parent=m_take(tcount*8);i=0;while i<tcount {store64(parent+i*8,cad_view_group_root(cparent,i));i=i+1;}
    i=0;while i<ecount {
        let e=edges+i*56;
        let t0=load64(e+24);let t1=load64(e+32);let multi=load64(e+40);
        if t1>=0 && !multi {
            let dot=cg_dot(tbuf+t0*72+24,tbuf+t1*72+24);
            if dot>=906307787 {
                let d=1000000000-dot;
                let c0=cad_view_group_root(cparent,t0);let c1=cad_view_group_root(cparent,t1);
                // Keep tangent flat-to-fillet seams separate (half-step 1-cos is 4x smaller than strip step).
                if d>=500000 && d*5>=load64(max_smooth+c0*8)*2 && d*5>=load64(max_smooth+c1*8)*2 {
                    let ra=cad_view_group_root(parent,t0);let rb=cad_view_group_root(parent,t1);
                    if ra!=rb {store64(parent+rb*8,ra);}
                }
            }
        }
        i=i+1;
    }
    i=0;while i<tcount {
        store64(tbuf+i*72+56,cad_view_group_root(parent,i));
        i=i+1;
    }
    return 1;
}

// Accumulate smooth per-corner normals directly into the 28-byte shaded
// vertex stream. Keeping the original slot also handles degenerate faces.
fn cad_view_normals(count,tcount,tbuf,nodes,stream) {
    let i=0;
    let vhead=m_take(count*8);i=0;while i<count {store64(vhead+i*8,-1);i=i+1;}
    let ncount=0;
    i=0;while i<tcount {
        let row=tbuf+i*72;let grp=load64(row+56);
        let nx=load64(row+24)/1000;let ny=load64(row+32)/1000;let nz=load64(row+40)/1000;
        let c=0;while c<3 {
            let v=load64(row+c*8);
            let cur=load64(vhead+v*8);let found=-1;
            while cur>=0 && found<0 {
                let nd=nodes+cur*40;
                if load64(nd)==grp {found=cur;}
                else {cur=load64(nd+32);}
            }
            if found>=0 {
                let nd=nodes+found*40;
                store64(nd+8,load64(nd+8)+nx);
                store64(nd+16,load64(nd+16)+ny);
                store64(nd+24,load64(nd+24)+nz);
            }else {
                let nd=nodes+ncount*40;
                store64(nd,grp);store64(nd+8,nx);store64(nd+16,ny);store64(nd+24,nz);
                store64(nd+32,load64(vhead+v*8));
                store64(vhead+v*8,ncount);ncount=ncount+1;
            }
            c=c+1;
        }
        i=i+1;
    }
    i=0;while i<ncount {
        let nd=nodes+i*40;
        let u=cg_normal(cg_v(load64(nd+8),load64(nd+16),load64(nd+24)));
        if u {store64(nd+8,load64(u));store64(nd+16,load64(u+8));store64(nd+24,load64(u+16));}
        else {store64(nd+8,0);store64(nd+16,0);store64(nd+24,0);}
        i=i+1;
    }
    i=0;while i<tcount {
        let row=tbuf+i*72;let grp=load64(row+56);let ridx=load64(row+64);
        let c=0;while c<3 {
            let v=load64(row+c*8);let cur=load64(vhead+v*8);
            let dst=stream+ridx*84+c*28+16;
            while cur>=0 {
                let nd=nodes+cur*40;
                if load64(nd)==grp {
                    render_float(dst,load64(nd+8),1000000000);
                    render_float(dst+4,load64(nd+16),1000000000);
                    render_float(dst+8,load64(nd+24),1000000000);
                    cur=-1;
                }else {cur=load64(nd+32);}
            }
            c=c+1;
        }
        i=i+1;
    }
    return 1;
}

fn cad_view_shade(mesh,buf,count,stream,triangles) {
    // At XL scale these tables can each exceed the per-allocation arena
    // limit. Free them before uploading the completed vertex stream.
    let tbuf=alloc(triangles*72);
    if tbuf<=0 {return cg_fail("Cannot allocate the triangle table");}
    let n=cad_view_triangles(mesh,buf,count,tbuf,triangles);let ok=0;
    if n && !cg_error {
        let edges=alloc(n*3*56);
        if edges>0 {
            let mark=m_mark();
            cad_view_groups(tbuf,n,edges);m_reset(mark);
            syscall(11,edges,n*3*56,0,0,0,0);
            let nodes=alloc(n*3*40);
            if nodes>0 {
                ok=cad_view_normals(count,n,tbuf,nodes,stream);
                syscall(11,nodes,n*3*40,0,0,0,0);
            }
        }
    }
    syscall(11,tbuf,triangles*72,0,0,0,0);
    if !ok {return cg_fail("Cannot compute CAD shading normals");}
    return 1;
}

fn cad_view_vertices(mesh,count,low,high) {
    let buf=m_take(count*24);let p=pc_first(j_get(mesh,"vertices"));let i=0;
    while p {
        let point=cg_vector(p,0);if !point || cg_error {return 0;}
        let k=0;
        while k<24 {
            let n=load64(point+k);
            if !i || n<load64(low+k) {store64(low+k,n);}
            if !i || n>load64(high+k) {store64(high+k,n);}
            k=k+8;
        }
        m_copy(buf+i*24,point,24);p=load64(p+24);i=i+1;
    }
    return buf;
}

fn cad_view_upload(project,mesh,surface,orbit) {
    let count=cg_j_count(j_get(mesh,"vertices"));let triangles=j_integer(mesh,"triangles");
    if count<3 || count>524288 || triangles<1 || triangles>1048576 {
        return cg_fail("CAD mesh outside the preview budget");
    }
    let low=cg_zero_words(3);let high=cg_zero_words(3);
    let buf=cad_view_vertices(mesh,count,low,high);if !buf {return 0;}
    render_orbit_frame_bounds(orbit,low,high);
    let parts=j_get(mesh,"parts");let style=cad_project_styles(project,parts);
    let bytes=triangles*84;let stream=alloc(bytes);
    if stream<=0 {return cg_fail("Cannot allocate the shaded CAD mesh");}
    let ok=cad_view_shade(mesh,buf,count,stream,triangles);
    if ok {
        let part=pc_first(parts);let out=stream;
        while part {
            let rgb=cad_view_rgb(load64(style),0x66ad94);let mat_id=load64(style+8);
            let id=pc_first(j_get(part,"triangles"));
            while id {
                let xyz=buf+j_value(id)*24;
                render_float(out,load64(xyz),1000000000);
                render_float(out+4,load64(xyz+8),1000000000);
                render_float(out+8,load64(xyz+16),1000000000);
                cad_view_color(out,rgb,mat_id);
                out=out+28;id=load64(id+24);
            }
            part=load64(part+24);style=style+24;
        }
        ok=render_mesh_upload(surface,stream,triangles*3,0x88e4);
    }
    syscall(11,stream,bytes,0,0,0,0);
    if !ok {return cg_fail("Cannot upload the CAD preview");}
    return triangles*3;
}
