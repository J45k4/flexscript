// v4 references a straight run by its endpoints and two outward normals.
// Split polygon boundaries at welded T-junctions before looking up adjacency.
import "profile.flex";

fn pc_edge_normals(a,b,c,d) {
    return (cg_dot(a,c)>999900000 && cg_dot(b,d)>999900000) || (cg_dot(a,d)>999900000 && cg_dot(b,c)>999900000);
}
fn pc_edge_segment(bins,segments,a,b,normal) {
    let left=cg_welded_index(a);let right=cg_welded_index(b);if left==right {return 0;}
    if left>right {let tmp=left;left=right;right=tmp;}
    let slot=bins+((left*73856093+right*19349663)&4095)*8;let seg=load64(slot);
    while seg && (load64(seg)!=left || load64(seg+8)!=right) {seg=load64(seg+64);}
    let dir=cg_normal(cg_sub(b,a));if !dir {return 0;}
    let inward=cg_normal(cg_cross(normal,dir));
    if !seg {
        seg=m_take(72);store64(seg,left);store64(seg+8,right);store64(seg+16,normal);store64(seg+24,0);
        store64(seg+32,inward);store64(seg+40,0);store64(seg+48,dir);store64(seg+56,0);
        store64(seg+64,load64(slot));store64(slot,seg);cg_push(segments,seg);
    }else {store64(seg+24,normal);store64(seg+40,inward);}
    return 1;
}
// Store the end of the collinear run and return its smooth continuation, if any.
fn pc_edge_walk(links,end,seed,point) {
    let extend=1;
    while extend && !cg_error {
        extend=0;let link=load64(links+end*8);let curved=0;
        while link && !extend {
            if !cg_step() {return 0;}
            let seg=load64(link);
            if seg!=seed {
                let dot=cg_abs(cg_dot(load64(seed+48),load64(seg+48)));
                if dot>999990000 && pc_edge_normals(load64(seg+16),load64(seg+24),load64(seed+16),load64(seed+24)) {
                    if !load64(seg+56) {store64(seg+56,1);end=load64(link+8);extend=1;}
                }else if dot>939692621 {curved=link;}
            }
            link=load64(link+16);
        }
        if !extend {store64(point,cg_at(cg_mesh_vertices,end));return curved;}
    }
    return 0;
}
// An end chord has a smooth neighbour on only one side. Compare its turn
// with the next turn along the rim. A tangent line turns by half a chord
// angle, so its 1 - cos(angle) is about a quarter of the rim's.
fn pc_edge_end_chord(links,seed,link) {
    let neighbour=load64(link);let dir=load64(neighbour+48);
    let turn=1000000000-cg_abs(cg_dot(load64(seed+48),dir));
    let next=load64(links+load64(link+8)*8);
    while next {
        if !cg_step() {return 0;}
        let seg=load64(next);
        if seg!=neighbour {
            let dot=cg_abs(cg_dot(dir,load64(seg+48)));let bend=1000000000-dot;
            if dot>939692621 && bend>0 && turn*5>=bend*2 && bend*5>=turn*2 {return 1;}
        }
        next=load64(next+16);
    }
    return 0;
}
// Edge records hold A, B, normal pair, inward pair and a straight flag.
fn pc_body_edges(shape) {
    cg_vertex_index(4096);let bins=cg_zero_words(4096);let i=0;
    let faces=cg_array();i=0;
    while i<cg_count(shape) && !cg_error {
        let verts=load64(cg_at(shape,i));let canonical=cg_array();let j=0;
        while j<cg_count(verts) && !cg_error {cg_push(canonical,cg_at(cg_mesh_vertices,cg_vertex(cg_at(verts,j))));j=j+1;}
        cg_push(faces,canonical);i=i+1;
    }
    let keys=cg_array();cg_join(keys,cg_mesh_vertices);cg_boundary_tree=cg_kd_build(keys,0,cg_count(keys)-1,0);
    let segments=cg_array();i=0;
    while i<cg_count(faces) && !cg_error {
        let verts=cg_edges(cg_at(faces,i));let n=cg_count(verts);let j=0;
        while j<n && !cg_error {pc_edge_segment(bins,segments,cg_at(verts,j),cg_at(verts,(j+1)%n),load64(cg_at(shape,i)+8));j=j+1;}
        i=i+1;
    }
    let links=m_take(cg_count(keys)*8);i=0;while i<cg_count(keys) {store64(links+i*8,0);i=i+1;}
    let sharp=cg_array();i=0;
    while i<cg_count(segments) && !cg_error {
        let seg=cg_at(segments,i);
        if load64(seg+24) && cg_dot(load64(seg+16),load64(seg+24))<939692621 {
            cg_push(sharp,seg);let j=0;
            while j<2 {let slot=links+load64(seg+j*8)*8;store64(slot,cg_v(seg,load64(seg+(1-j)*8),load64(slot)));j=j+1;}
        }
        i=i+1;
    }
    let edges=cg_array();i=0;
    while i<cg_count(sharp) && !cg_error {
        let seg=cg_at(sharp,i);
        if !load64(seg+56) {
            store64(seg+56,1);let edge=m_take(56);
            let a=pc_edge_walk(links,load64(seg),seg,edge);let b=pc_edge_walk(links,load64(seg+8),seg,edge+8);
            let curved=(a && b) || (a && pc_edge_end_chord(links,seg,a)) || (b && pc_edge_end_chord(links,seg,b));
            if cg_error {return edges;}
            store64(edge+48,!curved);
            m_copy(edge+16,seg+16,32);cg_push(edges,edge);
        }
        i=i+1;
    }
    return edges;
}
fn pc_edge_vector(row) {
    if j_kind(row)!=3 || cg_j_count(row)!=3 {return cg_fail("Invalid edge reference vector");}
    let value=pc_first(row);let result=cg_v(0,0,0);let k=0;
    while k<24 {store64(result+k,pc_pose_number(value));value=load64(value+24);k=k+8;}
    return result;
}
fn pc_edge_reference(ref) {
    let row=j_get(ref,"normals");if j_kind(row)!=3 || cg_j_count(row)!=2 {return cg_fail("Invalid edge reference normals");}
    let a=pc_edge_vector(j_get(ref,"a"));let b=pc_edge_vector(j_get(ref,"b"));
    let n=pc_edge_vector(pc_first(row));let m=pc_edge_vector(load64(pc_first(row)+24));
    if cg_error {return 0;}
    n=cg_normal(n);m=cg_normal(m);if !n || !m || !cg_distance2(a,b) {return cg_fail("Degenerate edge reference");}
    let out=m_take(32);store64(out,a);store64(out+8,b);store64(out+16,n);store64(out+24,m);return out;
}
fn pc_edge_off_line(point,start,axis,tol) {
    let delta=cg_sub(point,start);let projected=pcl_along(start,axis,cg_dot(axis,delta),1000000000);
    return cg_distance2(point,projected)>tol*tol;
}
fn pc_match_edge(shape,ref) {
    let bounds=ca_bounds(shape);let tol=cg_sqrt(cg_distance2(bounds,bounds+24))/10000;if tol<100 {tol=100;}
    let list=pc_body_edges(shape);let i=0;let best=0;let length=0;
    while i<cg_count(list) && !cg_error {
        let e=cg_at(list,i);let a=load64(e);let b=load64(e+8);let p=load64(ref);let q=load64(ref+8);
        if (cg_distance2(a,p)<=tol*tol && cg_distance2(b,q)<=tol*tol)
            || (cg_distance2(a,q)<=tol*tol && cg_distance2(b,p)<=tol*tol) {return e;}
        let size=cg_distance2(a,b);
        if size>length && pc_edge_normals(load64(e+16),load64(e+24),load64(ref+16),load64(ref+24)) {
            let axis=cg_normal(cg_sub(b,a));
            if !pc_edge_off_line(p,a,axis,tol*10) && !pc_edge_off_line(q,a,axis,tol*10) {length=size;best=e;}
        }
        i=i+1;
    }
    return best;
}
fn pc_edge_finish_shape(shape,edge,size,rounded) {
    if !load64(edge+48) {return cg_fail("Only straight edges between planar faces can be finished");}
    let a=load64(edge);let b=load64(edge+8);let n=load64(edge+16);let m=load64(edge+24);
    let w=load64(edge+32);let v=load64(edge+40);let axis=cg_normal(cg_sub(b,a));
    let y=cg_normal(cg_cross(axis,n));if !y {return cg_fail("Edge normal is degenerate");}
    let cosine=cg_dot(n,m);let sine=cg_dot(y,m);if 1000000000+cosine<50000000 {return cg_fail("Edge is too sharp to finish");}
    let sign=1;if cg_dot(w,m)>=0 {sign=-1;}
    let eps=sign*(size/20+1000);let by=sine*1000000000/(1000000000+cosine);
    let section=cg_array();cg_push(section,cg_v(eps,eps*by/1000000000,0));
    let x1=size*cg_dot(w,n)/1000000000;let y1=size*cg_dot(w,y)/1000000000;
    let x2=size*cg_dot(v,n)/1000000000;let y2=size*cg_dot(v,y)/1000000000;
    if rounded {
        x1=0;y1=-sign*size*by/1000000000;
        x2=sign*size*(cosine-1000000000)/1000000000;y2=sign*size*(sine-by)/1000000000;
    }
    cg_push(section,cg_v(x1+eps,y1,0));cg_push(section,cg_v(x1,y1,0));
    if rounded {
        let angle=f64_atan2(f64_from_i64(sine),f64_from_i64(cosine));
        let degrees=f64_to_i64_round(f64_mul(f64_div(angle,0x400921fb54442d18),f64_from_i64(180000000)));
        let steps=(cg_abs(degrees)*16+89999999)/90000000;if steps<2 {steps=2;}
        let i=1;while i<steps {
            let rad=f64_div(f64_mul(angle,f64_from_i64(i)),f64_from_i64(steps));
            let r=f64_from_i64(sign*size);
            cg_push(section,cg_v(f64_to_i64_round(f64_mul(r,f64_cos(rad)))-sign*size,
                f64_to_i64_round(f64_mul(r,f64_sin(rad)))+y1,0));i=i+1;
        }
    }
    cg_push(section,cg_v(x2,y2,0));cg_push(section,cg_v(x2+eps*cosine/1000000000,y2+eps*sine/1000000000,0));
    let profile=pc_orient_contour(section);if !profile {return 0;}
    let length=cg_sqrt(cg_distance2(a,b));let extension=length;if size>extension {extension=size;}
    extension=extension/1000;
    // The disposable cutter extends past the ends of the edge, including a
    // model on the 5000 mm boundary. Authored geometry keeps the document limit.
    let tool=pc_prism_in_range(profile,pc_frame(a,n,y,axis,0),-extension,length+2*extension,1000000000);
    if cg_error {return 0;}
    let op="subtract";if sign<0 {op="union";}
    let result=cg_boolean(shape,tool,op);
    if !cg_count(result) {return cg_fail("Edge finish leaves no valid solid");}return result;
}
fn pc_edge_field(node) {
    if m_eq(j_string(node,"kind"),"fillet") {return "radius";}return "distance";
}
fn pc_ce_uf_find(parent,x) {
    let r=x;
    while load64(parent+r*8)!=r {r=load64(parent+r*8);}
    while load64(parent+x*8)!=r {
        let next=load64(parent+x*8);store64(parent+x*8,r);x=next;
    }
    return r;
}
fn pc_ce_add(a,b) {
    return cg_v(load64(a)+load64(b),load64(a+8)+load64(b+8),load64(a+16)+load64(b+16));
}
fn pc_ce_perp(v,axis) {
    let d=cg_dot(v,axis);
    return cg_v(load64(v)-load64(axis)*d/1000000000,
                load64(v+8)-load64(axis+8)*d/1000000000,
                load64(v+16)-load64(axis+16)*d/1000000000);
}
fn pc_ce_seg_add(bins,segments,a,b,fidx,normal) {
    let left=cg_welded_index(a);let right=cg_welded_index(b);if left==right {return 0;}
    if left>right {let tmp=left;left=right;right=tmp;}
    let slot=bins+((left*73856093+right*19349663)&4095)*8;let seg=load64(slot);
    while seg && (load64(seg)!=left || load64(seg+8)!=right) {seg=load64(seg+80);}
    let dir=cg_normal(cg_sub(b,a));if !dir {return 0;}
    let inward=cg_normal(cg_cross(normal,dir));
    if !seg {
        // left(0),right(8),n0(16),n1(24),in0(32),in1(40),f0(48),f1(56),multi(64),used(72),next(80)
        seg=m_take(88);
        store64(seg,left);store64(seg+8,right);store64(seg+16,normal);store64(seg+24,0);
        store64(seg+32,inward);store64(seg+40,0);store64(seg+48,fidx);store64(seg+56,-1);
        store64(seg+64,0);store64(seg+72,0);store64(seg+80,load64(slot));
        store64(slot,seg);cg_push(segments,seg);
    }else if load64(seg+56)<0 {
        store64(seg+24,normal);store64(seg+40,inward);store64(seg+56,fidx);
    }else {
        store64(seg+64,1);
    }
    return 1;
}
fn pc_ce_next(verts,sharp,sgrp0,sgrp1,shead,adj,used,v,cur) {
    let g0=load64(sgrp0+cur*8);let g1=load64(sgrp1+cur*8);
    let sc=cg_at(sharp,cur);
    let ov_c=load64(sc);if ov_c==v {ov_c=load64(sc+8);}
    let d_c=cg_normal(cg_sub(cg_at(verts,ov_c),cg_at(verts,v)));if !d_c {return -1;}
    let best=-1;let count=0;let node=load64(shead+v*8);
    while node>=0 {
        let a=adj+node*24;let ne=load64(a);
        if ne!=cur && load64(sgrp0+ne*8)==g0 && load64(sgrp1+ne*8)==g1 {
            count=count+1;
            if !load8(used+ne) {
                let ov_n=load64(a+8);
                let d_n=cg_normal(cg_sub(cg_at(verts,ov_n),cg_at(verts,v)));
                if d_n && cg_dot(d_c,d_n)<= -906307787 {best=ne;}
            }
        }
        node=load64(a+16);
    }
    if count!=1 {return -1;}
    return best;
}
fn pc_body_curved_edges(shape) {
    cg_vertex_index(4096);let bins=cg_zero_words(4096);let i=0;
    let faces=cg_array();let fcount=cg_count(shape);i=0;
    while i<fcount && !cg_error {
        let verts=load64(cg_at(shape,i));let canonical=cg_array();let j=0;
        while j<cg_count(verts) && !cg_error {cg_push(canonical,cg_at(cg_mesh_vertices,cg_vertex(cg_at(verts,j))));j=j+1;}
        cg_push(faces,canonical);i=i+1;
    }
    if cg_error || !fcount {return cg_array();}
    let keys=cg_array();cg_join(keys,cg_mesh_vertices);cg_boundary_tree=cg_kd_build(keys,0,cg_count(keys)-1,0);
    let segments=cg_array();i=0;
    while i<fcount && !cg_error {
        let verts=cg_edges(cg_at(faces,i));let n=cg_count(verts);let j=0;
        while j<n && !cg_error {pc_ce_seg_add(bins,segments,cg_at(verts,j),cg_at(verts,(j+1)%n),i,load64(cg_at(shape,i)+8));j=j+1;}
        i=i+1;
    }
    if cg_error {return cg_array();}
    let scount=cg_count(segments);
    let cparent=m_take(fcount*8);i=0;while i<fcount {store64(cparent+i*8,i);i=i+1;}
    i=0;while i<scount {
        let seg=cg_at(segments,i);let f0=load64(seg+48);let f1=load64(seg+56);
        if f1>=0 && !load64(seg+64) {
            if 1000000000-cg_dot(load64(seg+16),load64(seg+24))<500000 {
                let ra=pc_ce_uf_find(cparent,f0);let rb=pc_ce_uf_find(cparent,f1);
                if ra!=rb {store64(cparent+rb*8,ra);}
            }
        }
        i=i+1;
    }
    let max_smooth=m_take(fcount*8);i=0;while i<fcount {store64(max_smooth+i*8,0);i=i+1;}
    i=0;while i<scount {
        let seg=cg_at(segments,i);let f0=load64(seg+48);let f1=load64(seg+56);
        if f1>=0 && !load64(seg+64) {
            let dot=cg_dot(load64(seg+16),load64(seg+24));let d=1000000000-dot;
            if d>=500000 && dot>=906307787 {
                let c0=pc_ce_uf_find(cparent,f0);let c1=pc_ce_uf_find(cparent,f1);
                if d>load64(max_smooth+c0*8) {store64(max_smooth+c0*8,d);}
                if d>load64(max_smooth+c1*8) {store64(max_smooth+c1*8,d);}
            }
        }
        i=i+1;
    }
    let parent=m_take(fcount*8);i=0;while i<fcount {store64(parent+i*8,pc_ce_uf_find(cparent,i));i=i+1;}
    i=0;while i<scount {
        let seg=cg_at(segments,i);let f0=load64(seg+48);let f1=load64(seg+56);
        if f1>=0 && !load64(seg+64) {
            let dot=cg_dot(load64(seg+16),load64(seg+24));let d=1000000000-dot;
            if d>=500000 && dot>=906307787 {
                let c0=pc_ce_uf_find(cparent,f0);let c1=pc_ce_uf_find(cparent,f1);
                if d*5>=load64(max_smooth+c0*8)*2 && d*5>=load64(max_smooth+c1*8)*2 {
                    let ra=pc_ce_uf_find(parent,f0);let rb=pc_ce_uf_find(parent,f1);
                    if ra!=rb {store64(parent+rb*8,ra);}
                }
            }
        }
        i=i+1;
    }
    let sharp=cg_array();
    i=0;while i<scount {
        let seg=cg_at(segments,i);let f1=load64(seg+56);
        if f1>=0 && !load64(seg+64) && cg_dot(load64(seg+16),load64(seg+24))<906307787 {
            cg_push(sharp,seg);
        }
        i=i+1;
    }
    let nsharp=cg_count(sharp);if !nsharp {return cg_array();}
    let vcount=cg_count(cg_mesh_vertices);
    let sgrp0=m_take(nsharp*8);let sgrp1=m_take(nsharp*8);
    let shead=m_take(vcount*8);i=0;while i<vcount {store64(shead+i*8,-1);i=i+1;}
    let adj=m_take(nsharp*2*24);let acount=0;
    i=0;while i<nsharp {
        let seg=cg_at(sharp,i);let a=load64(seg);let b=load64(seg+8);
        let g0=pc_ce_uf_find(parent,load64(seg+48));let g1=pc_ce_uf_find(parent,load64(seg+56));
        if g0>g1 {let t=g0;g0=g1;g1=t;}
        store64(sgrp0+i*8,g0);store64(sgrp1+i*8,g1);
        let n0=adj+acount*24;store64(n0,i);store64(n0+8,b);store64(n0+16,load64(shead+a*8));
        store64(shead+a*8,acount);acount=acount+1;
        let n1=adj+acount*24;store64(n1,i);store64(n1+8,a);store64(n1+16,load64(shead+b*8));
        store64(shead+b*8,acount);acount=acount+1;
        i=i+1;
    }
    let used=m_take(nsharp);i=0;while i<nsharp {store8(used+i,0);i=i+1;}
    let back_e=m_take(nsharp*8);let back_v=m_take(nsharp*8);
    let fwd_e=m_take(nsharp*8);let fwd_v=m_take(nsharp*8);
    let chains=cg_array();i=0;
    while i<nsharp && !cg_error {
        if !load8(used+i) {
            store8(used+i,1);
            let s0=cg_at(sharp,i);let va=load64(s0);let vb=load64(s0+8);
            let cur_v=va;let cur_e=i;let bn=0;let step=1;
            while step {
                let ne=pc_ce_next(cg_mesh_vertices,sharp,sgrp0,sgrp1,shead,adj,used,cur_v,cur_e);
                if ne>=0 {
                    store8(used+ne,1);
                    let sn=cg_at(sharp,ne);let nv=load64(sn);if nv==cur_v {nv=load64(sn+8);}
                    store64(back_e+bn*8,ne);store64(back_v+bn*8,nv);bn=bn+1;
                    cur_v=nv;cur_e=ne;
                    if cur_v==vb {step=0;}
                }else {step=0;}
            }
            let start_v=cur_v;let end_v=vb;let fn_cnt=0;
            if start_v!=vb {
                cur_v=vb;cur_e=i;step=1;
                while step {
                    let ne=pc_ce_next(cg_mesh_vertices,sharp,sgrp0,sgrp1,shead,adj,used,cur_v,cur_e);
                    if ne>=0 {
                        store8(used+ne,1);
                        let sn=cg_at(sharp,ne);let nv=load64(sn);if nv==cur_v {nv=load64(sn+8);}
                        store64(fwd_e+fn_cnt*8,ne);store64(fwd_v+fn_cnt*8,nv);fn_cnt=fn_cnt+1;
                        cur_v=nv;cur_e=ne;
                        if cur_v==start_v {step=0;}
                    }else {step=0;}
                }
                end_v=cur_v;
            }
            let pts=cg_array();let seg_list=cg_array();
            cg_push(pts,cg_at(cg_mesh_vertices,start_v));
            let k=bn;while k>0 {
                k=k-1;cg_push(seg_list,cg_at(sharp,load64(back_e+k*8)));
                let next_v=va;if k>0 {next_v=load64(back_v+(k-1)*8);}
                cg_push(pts,cg_at(cg_mesh_vertices,next_v));
            }
            cg_push(seg_list,s0);cg_push(pts,cg_at(cg_mesh_vertices,vb));
            k=0;while k<fn_cnt {
                cg_push(seg_list,cg_at(sharp,load64(fwd_e+k*8)));
                cg_push(pts,cg_at(cg_mesh_vertices,load64(fwd_v+k*8)));
                k=k+1;
            }
            let nlist=cg_array();let mlist=cg_array();let nsegs=cg_count(seg_list);
            let first_s=cg_at(seg_list,0);
            let pn=load64(first_s+16);let pm=load64(first_s+24);
            let sign=1;if cg_dot(load64(first_s+32),pm)>=0 {sign=-1;}
            cg_push(nlist,pn);cg_push(mlist,pm);
            let closed=start_v==end_v;let straight=!closed;
            let d0=cg_normal(cg_sub(cg_at(pts,1),cg_at(pts,0)));
            k=1;while k<nsegs {
                let sk=cg_at(seg_list,k);let sn=load64(sk+16);let sm=load64(sk+24);
                let same=cg_dot(sn,pn)+cg_dot(sm,pm);let swap=cg_dot(sn,pm)+cg_dot(sm,pn);
                if swap>same {let t=sn;sn=sm;sm=t;}
                cg_push(nlist,sn);cg_push(mlist,sm);pn=sn;pm=sm;
                let dk=cg_normal(cg_sub(cg_at(pts,k+1),cg_at(pts,k)));
                if dk && d0 && cg_abs(cg_dot(dk,d0))<999900000 {straight=0;}
                k=k+1;
            }
            let ch=m_take(56);
            store64(ch,pts);store64(ch+8,nlist);store64(ch+16,mlist);
            store64(ch+24,sign);store64(ch+32,closed);store64(ch+40,straight);store64(ch+48,nsegs/2);
            cg_push(chains,ch);
        }
        i=i+1;
    }
    return chains;
}
fn pc_curved_edge_reference(ref) {
    let row=j_get(ref,"normals");if j_kind(row)!=3 || cg_j_count(row)!=2 {return cg_fail("Invalid edge reference normals");}
    let a=pc_edge_vector(j_get(ref,"a"));let b=pc_edge_vector(j_get(ref,"b"));
    let mid=0;
    if j_get(ref,"mid") {mid=pc_edge_vector(j_get(ref,"mid"));}
    else if a && b {mid=cg_v((load64(a)+load64(b))/2,(load64(a+8)+load64(b+8))/2,(load64(a+16)+load64(b+16))/2);}
    let n=pc_edge_vector(pc_first(row));let m=pc_edge_vector(load64(pc_first(row)+24));
    if cg_error {return 0;}
    n=cg_normal(n);m=cg_normal(m);if !n || !m || !mid {return cg_fail("Degenerate edge reference");}
    let out=m_take(40);store64(out,a);store64(out+8,b);store64(out+16,n);store64(out+24,m);store64(out+32,mid);return out;
}
fn pc_ce_point_seg_dist2_um(p,a,b) {
    let ax=(load64(b)-load64(a))/1000;let ay=(load64(b+8)-load64(a+8))/1000;let az=(load64(b+16)-load64(a+16))/1000;
    let px=(load64(p)-load64(a))/1000;let py=(load64(p+8)-load64(a+8))/1000;let pz=(load64(p+16)-load64(a+16))/1000;
    let len2=ax*ax+ay*ay+az*az;let t=0;
    if len2>0 {
        let dot=px*ax+py*ay+pz*az;
        if dot>=len2 {t=1000000;}
        else if dot>0 {t=f64_to_i64_round(f64_mul(f64_div(f64_from_i64(dot),f64_from_i64(len2)),f64_from_i64(1000000)));}
    }
    let dx=px-ax*t/1000000;let dy=py-ay*t/1000000;let dz=pz-az*t/1000000;
    return dx*dx+dy*dy+dz*dz;
}
fn pc_match_curved_edge(shape,target) {
    let bounds=ca_bounds(shape);let tol=cg_sqrt(cg_distance2(bounds,bounds+24))/2000;if tol<500 {tol=500;}
    let limit2=(tol/1000)*(tol/1000);if limit2<2500 {limit2=2500;}
    let chains=pc_body_curved_edges(shape);
    let mid=load64(target+32);let tn=load64(target+16);let tm=load64(target+24);
    let best=0;let best_d2=limit2+1;let i=0;
    while i<cg_count(chains) && !cg_error {
        let ch=cg_at(chains,i);let pts=load64(ch);let nlist=load64(ch+8);let mlist=load64(ch+16);
        let nsegs=cg_count(nlist);let j=0;
        while j<nsegs {
            let d2=pc_ce_point_seg_dist2_um(mid,cg_at(pts,j),cg_at(pts,j+1));
            if d2<best_d2 {
                let sn=cg_at(nlist,j);let sm=cg_at(mlist,j);
                let ok=(cg_dot(sn,tn)>900000000 && cg_dot(sm,tm)>900000000)
                    || (cg_dot(sn,tm)>900000000 && cg_dot(sm,tn)>900000000);
                if ok {best=ch;best_d2=d2;}
            }
            j=j+1;
        }
        i=i+1;
    }
    return best;
}
// Subtract convex vertex loop `hole_vs` (CCW around +plane_n) from coplanar convex polygon `poly`.
fn pc_ce_poly_sub_convex(poly,hole_vs,plane_n,out) {
    let hn=cg_count(hole_vs);let rem=poly;let i=0;
    while i<hn && rem && !cg_error {
        let u=cg_at(hole_vs,i);let v=cg_at(hole_vs,(i+1)%hn);
        let en=cg_normal(cg_cross(cg_sub(v,u),plane_n));
        if en {
            let pl=m_take(24);store64(pl,0);store64(pl+8,en);store64(pl+16,cg_dot(en,u));
            let cf=cg_array();let cb=cg_array();let fr=cg_array();let bk=cg_array();
            cg_split(pl,rem,cf,cb,fr,bk);
            let k=0;while k<cg_count(fr) {let fp=cg_at(fr,k);if fp {cg_push(out,fp);}k=k+1;}
            if cg_count(bk) {rem=cg_at(bk,0);}else {rem=0;}
        }
        i=i+1;
    }
    return 0;
}
fn pc_ce_split_open(body,n,d,keep_out,rest_out) {
    let pl=m_take(24);store64(pl,0);store64(pl+8,n);store64(pl+16,d);
    let i=0;
    while i<cg_count(body) && !cg_error {
        let cf=cg_array();let cb=cg_array();let fr=cg_array();let bk=cg_array();
        cg_split(pl,cg_at(body,i),cf,cb,fr,bk);
        let k=0;while k<cg_count(bk) {cg_push(keep_out,cg_at(bk,k));k=k+1;}
        k=0;while k<cg_count(cf) {cg_push(keep_out,cg_at(cf,k));k=k+1;}
        k=0;while k<cg_count(fr) {cg_push(rest_out,cg_at(fr,k));k=k+1;}
        k=0;while k<cg_count(cb) {cg_push(rest_out,cg_at(cb,k));k=k+1;}
        i=i+1;
    }
    return 0;
}
fn pc_ce_keep_component(open_polys,seed_pt,other_out) {
    let n=cg_count(open_polys);if !n {return cg_array();}
    let mark=m_take(n);let i=0;while i<n {store8(mark+i,0);i=i+1;}
    let queue=cg_array();i=0;
    while i<n && !cg_error {
        let vs=load64(cg_at(open_polys,i));let k=0;let hit=0;
        while k<cg_count(vs) && !hit {
            if cc_close(cg_at(vs,k),seed_pt,5000) {hit=1;}
            k=k+1;
        }
        if hit {store8(mark+i,1);cg_push(queue,i);}
        i=i+1;
    }
    let qi=0;
    while qi<cg_count(queue) && !cg_error {
        let pi=cg_at(queue,qi);let pvs=load64(cg_at(open_polys,pi));let j=0;
        while j<n && !cg_error {
            if !load8(mark+j) {
                let qvs=load64(cg_at(open_polys,j));let a=0;let shared=0;
                while a<cg_count(pvs) && !shared {
                    let va=cg_at(pvs,a);let b=0;
                    while b<cg_count(qvs) && !shared {
                        if !cg_step() {return cg_array();}
                        if cc_close(va,cg_at(qvs,b),500) {shared=1;}
                        b=b+1;
                    }
                    a=a+1;
                }
                if shared {store8(mark+j,1);cg_push(queue,j);}
            }
            j=j+1;
        }
        qi=qi+1;
    }
    let out=cg_array();i=0;
    while i<n {
        if load8(mark+i) {cg_push(out,cg_at(open_polys,i));}
        else {cg_push(other_out,cg_at(open_polys,i));}
        i=i+1;
    }
    return out;
}
fn pc_ce_make_cap(keep,n,d) {
    let pts=cc_on_plane(keep,n,d);
    if cg_count(pts)<3 {return 0;}
    let cap=cc_cap(pts,n);
    if cg_error {cg_error=0;return 0;}
    return cap;
}
fn pc_ce_is_convex(shape) {
    let n=cg_count(shape);if n<4 {return 0;}
    let i=0;
    while i<n && !cg_error {
        let p=cg_at(shape,i);let pn=load64(p+8);let pd=load64(p+16);let j=0;
        while j<n && !cg_error {
            let vs=load64(cg_at(shape,j));let k=0;
            while k<cg_count(vs) {
                if !cg_step() {return 0;}
                if cg_dot(pn,cg_at(vs,k))-pd>500 {return 0;}
                k=k+1;
            }
            j=j+1;
        }
        i=i+1;
    }
    return !cg_error;
}
fn pc_ce_stitch(a_fin,b_open,n,d,orig_cap) {
    let a_caps=cg_array();let out=cg_array();let i=0;
    while i<cg_count(a_fin) {
        let p=cg_at(a_fin,i);
        if cc_close(load64(p+8),n,50000) && cg_abs(load64(p+16)-d)<=10000 {cg_push(a_caps,p);}
        else {cg_push(out,p);}
        i=i+1;
    }
    i=0;while i<cg_count(b_open) {cg_push(out,cg_at(b_open,i));i=i+1;}
    if orig_cap {
        let fvs=cg_array();let ovs=load64(orig_cap);let k=cg_count(ovs);
        while k>0 {k=k-1;cg_push(fvs,cg_at(ovs,k));}
        let neg_n=cg_v(-load64(n),-load64(n+8),-load64(n+16));
        let pieces=cg_array();cg_push(pieces,cg_v(fvs,neg_n,-d));
        let c=0;
        while c<cg_count(a_caps) && !cg_error {
            let hvs=load64(cg_at(a_caps,c));let next_pieces=cg_array();let j=0;
            while j<cg_count(pieces) && !cg_error {
                pc_ce_poly_sub_convex(cg_at(pieces,j),hvs,n,next_pieces);
                j=j+1;
            }
            pieces=next_pieces;c=c+1;
        }
        let j=0;while j<cg_count(pieces) {cg_push(out,cg_at(pieces,j));j=j+1;}
    }
    return out;
}
fn pc_ce_list_planar(nlist) {
    let n0=cg_at(nlist,0);let i=1;
    while i<cg_count(nlist) {
        if cg_dot(n0,cg_at(nlist,i))<999900000 {return 0;}
        i=i+1;
    }
    return 1;
}
fn pc_ce_endpoint_normal(shape,chain,planar_n,is_end) {
    let pts=load64(chain);let k=cg_count(load64(chain+8));
    let ep=cg_at(pts,0);let adj=cg_at(pts,1);
    if is_end {ep=cg_at(pts,k);adj=cg_at(pts,k-1);}
    let def=cg_normal(cg_sub(ep,adj));if !def {return 0;}
    if planar_n {
        let d_face=cg_dot(planar_n,ep);let best=0;let best_dot=900000000;let i=0;
        while i<cg_count(shape) {
            let poly=cg_at(shape,i);
            if cc_close(load64(poly+8),planar_n,50000) && cg_abs(load64(poly+16)-d_face)<=10000 {
                let vs=load64(poly);let nv=cg_count(vs);let j=0;
                while j<nv {
                    let va=cg_at(vs,j);
                    if cc_close(va,ep,1000) {
                        let nb0=cg_at(vs,(j+1)%nv);let nb1=cg_at(vs,(j+nv-1)%nv);
                        let u0=cg_normal(cg_sub(nb0,va));
                        if u0 && !cc_close(nb0,adj,1000) {
                            let d0=cg_dot(u0,def);if d0>best_dot {best_dot=d0;best=u0;}
                        }
                        let u1=cg_normal(cg_sub(nb1,va));
                        if u1 && !cc_close(nb1,adj,1000) {
                            let d1=cg_dot(u1,def);if d1>best_dot {best_dot=d1;best=u1;}
                        }
                    }
                    j=j+1;
                }
            }
            i=i+1;
        }
        if best {return best;}
    }
    return def;
}
fn pc_ce_plane_valid_cut(shape,pts,n,d) {
    let i=0;
    while i<cg_count(pts) {
        if cg_dot(n,cg_at(pts,i))>d+50000 {return 0;}
        i=i+1;
    }
    i=0;
    while i<cg_count(shape) {
        let vs=load64(cg_at(shape,i));let j=0;
        while j<cg_count(vs) {
            if cg_dot(n,cg_at(vs,j))>d+50000 {return 1;}
            j=j+1;
        }
        i=i+1;
    }
    return 0;
}
fn pc_ce_bevel_convex(shape,chain,size,rounded) {
    let pts=load64(chain);let nlist=load64(chain+8);let mlist=load64(chain+16);
    let k=cg_count(nlist);let steps=5;if k<=16 {steps=6;}
    let out=shape;let i=0;
    while i<k && !cg_error {
        let p=cg_at(pts,i);let n=cg_at(nlist,i);let m=cg_at(mlist,i);
        let cosine=cg_dot(n,m);
        if 1000000000+cosine<50000000 {return cg_fail("Edge is too sharp to finish");}
        let sine=cg_sqrt(1000000000000000000-cosine*cosine);
        let a=cg_v(0,n,cg_dot(n,p));let b=cg_v(0,m,cg_dot(m,p));
        if !rounded {
            let setback=size*sine/1000000000;
            let pl=cet_slice_plane(a,b,500000000,500000000,setback,0);
            out=cc_clip(out,load64(pl),load64(pl+8));
        }else {
            let s=1;
            while s<steps && !cg_error {
                let w=s*1000000000/steps;
                let pl=cet_slice_plane(a,b,1000000000-w,w,0,size);
                out=cc_clip(out,load64(pl),load64(pl+8));
                s=s+1;
            }
        }
        if !cg_error && !cg_count(out) {return cg_fail("Edge finish size is too large for this edge");}
        i=i+1;
    }
    return out;
}
fn pc_ce_finish_local_convex(shape,chain,size,rounded) {
    let pts=load64(chain);let nlist=load64(chain+8);let mlist=load64(chain+16);
    let closed=load64(chain+32);let k=cg_count(nlist);let seed=cg_at(pts,k/2);
    let cut_ns=cg_array();let cut_ds=cg_array();
    let planar_n=0;
    if pc_ce_list_planar(nlist) {planar_n=cg_at(nlist,0);}
    else if pc_ce_list_planar(mlist) {planar_n=cg_at(mlist,0);}
    if planar_n {
        let max_sb=size;let i=0;
        while i<k {
            let c=cg_dot(cg_at(nlist,i),cg_at(mlist,i));
            if 1000000000+c>=50000000 {
                let s=cg_sqrt(1000000000000000000-c*c);
                let sb=size;
                if rounded {sb=size*s/(1000000000+c);}
                if sb>max_sb {max_sb=sb;}
            }
            i=i+1;
        }
        let pad=max_sb/4;if pad<500000 {pad=500000;}
        let d_face=cg_dot(planar_n,cg_at(pts,0));
        let dn=cg_v(-load64(planar_n),-load64(planar_n+8),-load64(planar_n+16));
        let dd=-(d_face-max_sb-pad);
        if pc_ce_plane_valid_cut(shape,pts,dn,dd) {cg_push(cut_ns,dn);cg_push(cut_ds,dd);}
    }
    if !closed {
        let n_s=pc_ce_endpoint_normal(shape,chain,planar_n,0);
        if n_s {
            let d_s=cg_dot(n_s,cg_at(pts,0));
            if pc_ce_plane_valid_cut(shape,pts,n_s,d_s) {cg_push(cut_ns,n_s);cg_push(cut_ds,d_s);}
        }
        let n_e=pc_ce_endpoint_normal(shape,chain,planar_n,1);
        if n_e {
            let d_e=cg_dot(n_e,cg_at(pts,k));
            if pc_ce_plane_valid_cut(shape,pts,n_e,d_e) {cg_push(cut_ns,n_e);cg_push(cut_ds,d_e);}
        }
    }
    let ncuts=cg_count(cut_ns);let rests=cg_array();let orig_caps=cg_array();
    let cur=shape;let c=0;
    while c<ncuts && !cg_error {
        let cn=cg_at(cut_ns,c);let cd=cg_at(cut_ds,c);
        let k_open=cg_array();let r_open=cg_array();
        pc_ce_split_open(cur,cn,cd,k_open,r_open);
        k_open=pc_ce_keep_component(k_open,seed,r_open);
        let cap=pc_ce_make_cap(k_open,cn,cd);
        if cap {cg_push(k_open,cap);}
        cg_push(rests,r_open);cg_push(orig_caps,cap);
        cur=k_open;c=c+1;
    }
    if cg_error {return 0;}
    if !pc_ce_is_convex(cur) {return 0;}
    cur=pc_ce_bevel_convex(cur,chain,size,rounded);
    if cg_error || !cur || !cg_count(cur) {return 0;}
    c=ncuts;
    while c>0 && !cg_error {
        c=c-1;
        cur=pc_ce_stitch(cur,cg_at(rests,c),cg_at(cut_ns,c),cg_at(cut_ds,c),cg_at(orig_caps,c));
    }
    return cur;
}
fn pc_ce_offset_loop(pts,wall,pn,sign,dist_nm,dz_nm) {
    let k=cg_count(wall);let out=cg_array();let i=0;
    while i<k {
        let prev=(i+k-1)%k;let p=cg_at(pts,i);
        let w0=cg_at(wall,prev);let w1=cg_at(wall,i);
        // For convex hole rim (sign>0), outward onto planar face is -wall;
        // for concave boss base (sign<0), outward onto planar face is +wall.
        let s=-sign;
        let u0=cg_v(s*load64(w0),s*load64(w0+8),s*load64(w0+16));
        let u1=cg_v(s*load64(w1),s*load64(w1+8),s*load64(w1+16));
        let bis=cg_normal(pc_ce_add(u0,u1));if !bis {bis=u1;}
        let denom=cg_dot(bis,u1);let scale=dist_nm;
        if denom>100000000 {
            scale=f64_to_i64_round(f64_div(f64_mul(f64_from_i64(dist_nm),f64_from_i64(1000000000)),f64_from_i64(denom)));
        }
        cg_push(out,cg_v(
            load64(p)+load64(bis)*scale/1000000000+load64(pn)*dz_nm/1000000000,
            load64(p+8)+load64(bis+8)*scale/1000000000+load64(pn+8)*dz_nm/1000000000,
            load64(p+16)+load64(bis+16)*scale/1000000000+load64(pn+16)*dz_nm/1000000000));
        i=i+1;
    }
    return out;
}
fn pc_ce_point_in_face(pt,face_polys,pn) {
    let i=0;
    while i<cg_count(face_polys) {
        let vs=load64(cg_at(face_polys,i));let nv=cg_count(vs);let inside=1;let j=0;
        while j<nv && inside {
            let u=cg_at(vs,j);let v=cg_at(vs,(j+1)%nv);
            let en=cg_normal(cg_cross(cg_sub(v,u),pn));
            if en && cg_dot(en,cg_sub(pt,u))>5000 {inside=0;}
            j=j+1;
        }
        if inside {return 1;}
        i=i+1;
    }
    return 0;
}
fn pc_ce_finish_planar_loop(shape,chain,size,rounded) {
    let pts=load64(chain);let nlist=load64(chain+8);let mlist=load64(chain+16);
    let sign=load64(chain+24);let closed=load64(chain+32);let k=cg_count(nlist);
    if !closed || k<3 {return 0;}
    let pn=0;let wall=0;
    if pc_ce_list_planar(nlist) {pn=cg_at(nlist,0);wall=mlist;}
    else if pc_ce_list_planar(mlist) {pn=cg_at(mlist,0);wall=nlist;}
    else {return 0;}
    let i=0;
    while i<k {
        if cg_abs(cg_dot(pn,cg_at(wall,i)))>10000000 {return 0;}
        i=i+1;
    }
    let d_face=cg_dot(pn,cg_at(pts,0));
    let p0=cg_at(pts,0);let area2=0;i=1;
    while i+1<k {
        let a=cg_sub(cg_at(pts,i),p0);let b=cg_sub(cg_at(pts,i+1),p0);
        let av=cg_v(load64(a)/1000,load64(a+8)/1000,load64(a+16)/1000);
        let bv=cg_v(load64(b)/1000,load64(b+8)/1000,load64(b+16)/1000);
        area2=area2+cg_dot(cg_cross(av,bv),pn);i=i+1;
    }
    let loop_pts=cg_array();let loop_wall=cg_array();
    if area2>=0 {
        i=0;while i<k {cg_push(loop_pts,cg_at(pts,i));cg_push(loop_wall,cg_at(wall,i));i=i+1;}
    }else {
        i=k;while i>0 {i=i-1;cg_push(loop_pts,cg_at(pts,(i+1)%k));cg_push(loop_wall,cg_at(wall,i));}
    }
    // Verify loop is convex in plane pn (every turn has the same sign as CCW).
    i=0;
    while i<k {
        let u=cg_at(loop_pts,i);let v=cg_at(loop_pts,(i+1)%k);let w=cg_at(loop_pts,(i+2)%k);
        let e1=cg_v((load64(v)-load64(u))/1000,(load64(v+8)-load64(u+8))/1000,(load64(v+16)-load64(u+16))/1000);
        let e2=cg_v((load64(w)-load64(v))/1000,(load64(w+8)-load64(v+8))/1000,(load64(w+16)-load64(v+16))/1000);
        if cg_dot(cg_cross(e1,e2),pn)<=0 {return 0;}
        i=i+1;
    }
    let face_polys=cg_array();i=0;
    while i<cg_count(shape) {
        let poly=cg_at(shape,i);
        if cc_close(load64(poly+8),pn,50000) && cg_abs(load64(poly+16)-d_face)<=10000 {cg_push(face_polys,poly);}
        i=i+1;
    }
    let steps=1;if rounded {steps=5;}
    let rings=cg_array();let s=0;
    while s<=steps {
        let dist=0;let dz=0;
        if !rounded {
            if s==0 {dist=0;dz=-sign*size;}else {dist=size;dz=0;}
        }else {
            let theta=f64_div(f64_mul(0x3ff921fb54442d18,f64_from_i64(s)),f64_from_i64(steps));
            dist=f64_to_i64_round(f64_mul(f64_from_i64(size),f64_sub(f64_from_i64(1),f64_cos(theta))));
            dz=f64_to_i64_round(f64_mul(f64_from_i64(-sign*size),f64_sub(f64_from_i64(1),f64_sin(theta))));
        }
        cg_push(rings,pc_ce_offset_loop(loop_pts,loop_wall,pn,sign,dist,dz));
        s=s+1;
    }
    let top_ring=cg_at(rings,steps);
    // Validate that the expanded loop stays inside the planar face.
    i=0;
    while i<k {
        if !pc_ce_point_in_face(cg_at(top_ring,i),face_polys,pn) {
            return cg_fail("Edge finish size is too large for this face");
        }
        i=i+1;
    }
    let wall_pl=m_take(24);store64(wall_pl,0);store64(wall_pl+8,pn);store64(wall_pl+16,d_face-sign*size);
    let out=cg_array();i=0;
    while i<cg_count(shape) && !cg_error {
        let poly=cg_at(shape,i);
        if cc_close(load64(poly+8),pn,50000) && cg_abs(load64(poly+16)-d_face)<=10000 {
            pc_ce_poly_sub_convex(poly,top_ring,pn,out);
        }else {
            let vs=load64(poly);let touches=0;let v=0;
            while v<cg_count(vs) && !touches {
                let pt=cg_at(vs,v);
                if cg_abs(cg_dot(pn,pt)-d_face)<=1000 {
                    let j=0;
                    while j<k && !touches {if cc_close(pt,cg_at(loop_pts,j),1000) {touches=1;}j=j+1;}
                }
                v=v+1;
            }
            if touches {
                let cf=cg_array();let cb=cg_array();let fr=cg_array();let bk=cg_array();
                cg_split(wall_pl,poly,cf,cb,fr,bk);
                let kept=bk;if sign<0 {kept=fr;}
                if !cg_count(kept) {return cg_fail("Edge finish size is too large for this wall");}
                let b=0;while b<cg_count(kept) {cg_push(out,cg_at(kept,b));b=b+1;}
            }else {cg_push(out,poly);}
        }
        i=i+1;
    }
    if cg_error {return 0;}
    s=0;
    while s<steps && !cg_error {
        let r0=cg_at(rings,s);let r1=cg_at(rings,s+1);let j=0;
        while j<k {
            let jn=(j+1)%k;let qvs=cg_array();
            cg_push(qvs,cg_at(r0,j));cg_push(qvs,cg_at(r1,j));cg_push(qvs,cg_at(r1,jn));cg_push(qvs,cg_at(r0,jn));
            let qp=cg_poly(qvs);if qp {cg_push(out,qp);}
            j=j+1;
        }
        s=s+1;
    }
    return out;
}
fn pc_curved_edge_finish_shape(shape,chain,size,rounded) {
    let nlist=load64(chain+8);let sign=load64(chain+24);let closed=load64(chain+32);
    let k=cg_count(nlist);if k<1 || (closed && k<3) {return cg_fail("Edge is degenerate");}
    let result=0;
    if sign>0 {
        result=pc_ce_finish_local_convex(shape,chain,size,rounded);
        if cg_error {return 0;}
    }
    if !result {
        result=pc_ce_finish_planar_loop(shape,chain,size,rounded);
        if cg_error {return 0;}
    }
    if !result || !cg_count(result) {return cg_fail("This curved edge cannot be finished at the requested size");}
    return result;
}
fn pc_apply_edge_finish(bodies,node) {
    let kind=j_string(node,"kind");let rounded=m_eq(kind,"fillet");
    if !rounded && !m_eq(kind,"chamfer") {return cg_fail("Unknown edge finish kind");}
    let size=pc_pose_number(j_get(node,pc_edge_field(node)));if cg_error || size<=0 {return cg_fail("Edge finish size must be positive");}
    let ref=pc_first(j_get(node,"edges"));if !ref {return cg_fail("Select at least one edge");}
    let body=0;let shape=0;
    while ref && !cg_error {
        let is_curved=j_get(ref,"curved")!=0;
        if is_curved {
            let target=pc_curved_edge_reference(ref);if !target {return 0;}
            let chain=0;
            if body {chain=pc_match_curved_edge(shape,target);}
            else {
                let i=cg_count(bodies)-1;
                while i>=0 && !chain && !cg_error {
                    let candidate=cg_at(bodies,i);shape=load64(candidate+24);chain=pc_match_curved_edge(shape,target);
                    if chain {body=candidate;}i=i-1;
                }
            }
            if !chain {return cg_fail("Finished edge no longer exists");}
            shape=pc_curved_edge_finish_shape(shape,chain,size,rounded);
        }else {
            let target=pc_edge_reference(ref);if !target {return 0;}
            let edge=0;
            if body {
                edge=pc_match_edge(shape,target);
                // A neighbouring round trims a previously straight edge and can
                // leave a tangent arc at its endpoint. Resolve its original support.
                if edge && !load64(edge+48) {
                    let before=pc_match_edge(load64(body+24),target);
                    if before && load64(before+48) && pc_edge_normals(load64(before+16),load64(before+24),load64(edge+16),load64(edge+24)) {
                        store64(edge+48,1);
                    }
                }
            }
            else {
                let i=cg_count(bodies)-1;
                while i>=0 && !edge && !cg_error {
                    let candidate=cg_at(bodies,i);shape=load64(candidate+24);edge=pc_match_edge(shape,target);
                    if edge {body=candidate;}i=i-1;
                }
            }
            if !edge {return cg_fail("Finished edge no longer exists");}
            shape=pc_edge_finish_shape(shape,edge,size,rounded);
        }
        ref=load64(ref+24);
    }
    if cg_error {return 0;}store64(body+24,shape);return 1;
}
