// Cut a closed triangle mesh at mid-layer. Link the directed crossings by
// *mesh edge*, before rounding to micrometres. This also handles a plane
// through a vertex or along a horizontal edge without spuriously joining
// separate islands. Half-open Z intervals assign each vertex to one side.
fn sl_crossing(table,v,lo,hi,z) {
    let key=lo*8388608+hi;
    let slot=table+(((lo/24)*73856093^(hi/24)*19349663)&4095)*8;
    let node=load64(slot);
    while node && load64(node+24)!=key {node=load64(node+32);}
    if node {return node;}
    let a=v+lo;let b=v+hi;let dz=load64(b+16)-load64(a+16);
    node=m_take(48);let k=0;
    while k<16 {
        let start=sl_coord_um(a+k);let end=sl_coord_um(b+k);
        store64(node+k,start+(end-start)*(z-load64(a+16))/dz);k=k+8;
    }
    store64(node+16,0);store64(node+24,key);store64(node+32,load64(slot));store64(node+40,0);
    store64(slot,node);
    return node;
}

fn sl_collinear(a,b,c) {
    let dx=load64(b)-load64(a);let dy=load64(b+8)-load64(a+8);
    let ex=load64(c)-load64(b);let ey=load64(c+8)-load64(b+8);
    // Near a layer boundary the diagonal of a triangulated face can
    // intersect just a micron from a real corner. Keep sharp turns even
    // when the shorter leg is within the line simplification tolerance.
    let cross=cg_abs(dx*ey-dy*ex);
    return dx*ex+dy*ey>=cross && cross<=2*sl_max(cg_abs(dx+ex),cg_abs(dy+ey));
}

// A directed segment holds its endpoints, unit tangent in millionths and
// length. Winding leaves material on the left around both shells and holes.
fn sl_segment(a,b) {
    let dx=load64(b)-load64(a);let dy=load64(b+8)-load64(a+8);
    let length=f64_sqrt(f64_from_i64(dx*dx+dy*dy));
    let um=f64_to_i64_round(length);
    if !um {return 0;}
    let e=m_take(56);store64(e,load64(a));store64(e+8,load64(a+8));
    store64(e+16,load64(b));store64(e+24,load64(b+8));
    store64(e+32,f64_to_i64_round(f64_div(f64_from_i64(dx*1000000),length)));
    store64(e+40,f64_to_i64_round(f64_div(f64_from_i64(dy*1000000),length)));
    store64(e+48,um);
    return e;
}

fn sl_loop(start,edges,loops,layer) {
    let points=cg_array();let cur=start;
    while cur && !load64(cur+40) && !cg_error {
        store64(cur+40,1);
        let n=cg_count(points);let prev=cg_at(points,n-1);
        if !prev || load64(prev)!=load64(cur) || load64(prev+8)!=load64(cur+8) {
            while n>=2 && sl_collinear(cg_at(points,n-2),cg_at(points,n-1),cur) {n=n-1;}
            store64(points,n);cg_push(points,cur);
        }
        cur=load64(cur+16);
    }
    if cur!=start || cg_error {return cg_fail("Open contour in slice");}
    let end=cg_count(points);let first=0;
    while end-first>=3 && sl_collinear(cg_at(points,end-2),cg_at(points,end-1),cg_at(points,first)) {end=end-1;}
    while end-first>=3 && sl_collinear(cg_at(points,end-1),cg_at(points,first),cg_at(points,first+1)) {first=first+1;}
    if end-first<3 {return 1;}
    let begin=cg_count(edges);let area=0;let i=first;
    while i<end && !cg_error {
        let next=i+1;if next==end {next=first;}
        let e=sl_segment(cg_at(points,i),cg_at(points,next));
        if e {cg_push(edges,e);area=area+load64(e)*load64(e+24)-load64(e+8)*load64(e+16);}
        i=i+1;
    }
    if !area {store64(edges,begin);return 1;}
    cg_push(loops,cg_v(begin,cg_count(edges),area));
    store64(layer+8,load64(layer+8)+area);
    store64(layer+16,load64(layer+16)+1);
    if area<0 {store64(layer+24,load64(layer+24)+1);}
    return !cg_error;
}

// Pack the signed position and event kind in a single sortable integer.
// 0/1 enter/leave solid, 2/3 edge clearance, 4/5 projected skin.
fn sl_event(events,n,x,kind) {
    store64(events+n*8,x*8+kind);
    return n+1;
}

fn sl_sorted(events,n) {
    let dest=events+n*8;let step=1;
    while step<n {
        let start=0;
        while start<n {
            let mid=sl_min(start+step,n);let end=sl_min(mid+step,n);
            let left=start;let right=mid;
            while start<end {
                if right>=end || (left<mid && load64(events+left*8)<=load64(events+right*8)) {
                    store64(dest+start*8,load64(events+left*8));left=left+1;
                }else {store64(dest+start*8,load64(events+right*8));right=right+1;}
                start=start+1;
            }
        }
        let temp=dest;dest=events;events=temp;step=step*2;
    }
    return events;
}

// Exact line/capsule intersection in the path's own frame. Include both
// round ends and the tangencies on the two straight sides. Clipping against
// every boundary keeps narrow ribs, pockets and inside corners out of infill.
fn sl_band(events,n,x,y,u,v,r) {
    let lo=1000000000;let hi=-lo;
    if cg_abs(y)<r {
        let d=cg_sqrt(r*r-y*y);lo=x-d;hi=x+d;
    }
    if cg_abs(v)<r {
        let d=cg_sqrt(r*r-v*v);lo=sl_min(lo,u-d);hi=sl_max(hi,u+d);
    }
    let dx=u-x;let dy=v-y;
    if dy {
        let length=cg_sqrt(dx*dx+dy*dy);
        let side=-1;
        while side<=1 {
            let at=side*r*dx/length;
            if at>=sl_min(y,v) && at<=sl_max(y,v) {
                let hit=x+(side*r*length-y*dx)/dy;
                lo=sl_min(lo,hit);hi=sl_max(hi,hit);
            }
            side=side+2;
        }
    }
    if hi>lo {
        n=sl_event(events,n,lo,2);n=sl_event(events,n,hi,3);
    }
    return n;
}

// Path roles: outer, inner, infill, skin, support and support interface.
fn sl_path(layer,x,y,u,v,role) {
    let dx=u-x;let dy=v-y;
    if !dx && !dy {return 1;}
    let p=m_take(40);store64(p,x);store64(p+8,y);store64(p+16,u);store64(p+24,v);store64(p+32,role);
    if !cg_push(load64(layer),p) {return 0;}
    let pos=layer+32+role*8;
    store64(pos,load64(pos)+cg_sqrt(dx*dx+dy*dy));
    return 1;
}

// Clip a candidate wall or fill stroke to solid intervals, subtracting
// the union of edge bands. This avoids tracing inverted inset polygons
// after an offset collapses. Centre lines are approximate, not G-code.
fn sl_stroke(layer,edges,events,x,y,ux,uy,left,right,r,role,skins) {
    if right<=left {return 1;}
    let budget=load64(layer+80)-cg_count(edges)-cg_count(skins);
    if budget<0 {return cg_fail("Slice too complex. Select a smaller part");}
    store64(layer+80,budget);
    let n=0;let i=0;
    while i<cg_count(edges) {
        let e=cg_at(edges,i);
        let ax=load64(e)-x;let ay=load64(e+8)-y;
        let bx=load64(e+16)-x;let by=load64(e+24)-y;
        let a=(ay*ux-ax*uy)/1000000;let b=(by*ux-bx*uy)/1000000;
        if sl_min(a,b)<=r && sl_max(a,b)>=-r {
            let u=(ax*ux+ay*uy)/1000000;let v=(bx*ux+by*uy)/1000000;
            if (a<=0 && b>0) || (b<=0 && a>0) {
                n=sl_event(events,n,u+(v-u)*a/(a-b),b>a);
            }
            if sl_min(a,b)<r && sl_max(a,b)>-r {n=sl_band(events,n,u,a,v,b,r);}
        }
        i=i+1;
    }
    if skins {n=sl_skin_events(events,n,skins,x,y,ux,uy);}
    events=sl_sorted(events,n);
    let winding=0;let bands=0;let skin=0;let from=left;let drawing=0;i=0;
    while i<n {
        let pos=load64(events+i*8)& -8;let at=pos/8;
        while i<n && (load64(events+i*8)& -8)==pos {
            let kind=load64(events+i*8)&7;let d=1-2*(kind&1);
            if kind<2 {winding=winding+d;}
            else if kind<4 {bands=bands+d;}
            else {skin=skin+d;}
            i=i+1;
        }
        let inside=at<right && winding>0 && !bands && (!skins || (skin>0)==(role==3));
        if inside && !drawing {from=sl_max(left,at);}
        if drawing && !inside {
            let to=sl_min(at,right);
            if to>from && !sl_path(layer,x+ux*from/1000000,y+uy*from/1000000,x+ux*to/1000000,y+uy*to/1000000,role) {return 0;}
        }
        if at>=right {return 1;}
        drawing=inside;
    }
    return 1;
}

fn sl_join(a,b,dist) {
    let cross=load64(a+32)*load64(b+40)-load64(a+40)*load64(b+32);
    let den=1000000000000+load64(a+32)*load64(b+32)+load64(a+40)*load64(b+40);
    if den<=0 {return 0;}
    return cad_clamp_int(dist*cross/den,-2*dist,2*dist);
}

fn sl_toolpaths(job,layer,edges,loops,index,first_face,last_face,masks) {
    let settings=load64(job+40);let width=j_integer(settings,"width");let walls=j_integer(settings,"walls");
    if !cg_count(edges) {return 1;}
    let cap=index<=3 || index>load64(job+48)-3;
    let skins=0;
    if !cap {skins=sl_skin_shapes(job,first_face,last_face,index,masks);if !skins {return 0;}}
    // At most a crossing and two clearance events per boundary, and two
    // events per convex skin polygon. The second half is merge-sort scratch.
    let events=m_take((cg_count(edges)*3+cg_count(skins)*2)*16);
    let wall=0;
    while wall<walls {
        let dist=width/2+wall*width;let li=0;
        while li<cg_count(loops) {
            let loop=cg_at(loops,li);let first=load64(loop);let end=load64(loop+8);
            let i=first;let prev=cg_at(edges,end-1);
            while i<end {
                let e=cg_at(edges,i);let next=cg_at(edges,i+1);if i+1==end {next=cg_at(edges,first);}
                let ux=load64(e+32);let uy=load64(e+40);
                let x=load64(e)-uy*dist/1000000;let y=load64(e+8)+ux*dist/1000000;
                let start=sl_join(prev,e,dist);let stop=load64(e+48)-sl_join(e,next,dist);
                if !sl_stroke(layer,edges,events,x,y,ux,uy,start,stop,dist-3,sl_min(wall,1),0) {return 0;}
                prev=e;i=i+1;
            }
            li=li+1;
        }
        wall=wall+1;
    }
    let inset=width*walls;
    if !cap && !sl_fill(job,layer,edges,events,index,inset,j_integer(settings,"infill"),2,skins) {return 0;}
    if cap || cg_count(skins) {return sl_fill(job,layer,edges,events,index,inset,100,3,skins);}
    return 1;
}

fn sl_fill(job,layer,edges,events,index,inset,fill,role,skins) {
    if !fill {return 1;}
    let width=j_integer(load64(job+40),"width");
    let spacing=width*100/fill;
    let along=(load64(job)+999)/1000;let across=(load64(job+8)+999)/1000;
    if index%2==0 {let temp=along;along=across;across=temp;}
    let row=(across%spacing+spacing)/2;
    if across<spacing {row=across/2;}
    let dir=1000000;
    while row<across {
        let x=0;let y=row;let ux=dir;let uy=0;
        if dir<0 {x=along;}
        if index%2==0 {y=x;x=row;ux=0;uy=dir;}
        if !sl_stroke(layer,edges,events,x,y,ux,uy,0,along,inset,role,skins) {return 0;}
        dir=-dir;row=row+spacing;
    }
    return 1;
}

// Layer: paths, twice signed section area (um²), loop and hole counts,
// lengths by role (um), remaining work budget. Treat bodies independently,
// as in the assembly mesh. This preview does not union or arrange them.
// Indexed sections preserve the cutter's loop and vertex order. Build the
// very same tangents and lengths for strokes, skins and support generation.
// The ordinary cutter also handles multi-body jobs and unindexed inputs.
fn sl_from_section(job,index,masks,section) {
    if !section {return sl_cut_layer(job,index,masks);}
    let layer=cad_clear_bytes(m_take(88),88);store64(layer,cg_array());store64(layer+80,12000000);
    store64(layer+8,load64(section+8));store64(layer+16,load64(section+16));store64(layer+24,load64(section+24));
    let points=load64(section);let loops=load64(section+32);
    let edges=cg_reserve(cg_count(points));let li=0;
    while li<cg_count(loops) {
        let loop=cg_at(loops,li);let first=load64(loop);let end=load64(loop+8);let i=first;
        while i<end {
            let next=i+1;if next==end {next=first;}
            let edge=sl_segment(cg_at(points,i),cg_at(points,next));
            if !edge {return sl_cut_layer(job,index,masks);}
            if !cg_push(edges,edge) {return 0;}
            i=i+1;
        }
        li=li+1;
    }
    if !sl_toolpaths(job,layer,edges,loops,index,0,load64(load64(job+32)+24),masks) {return 0;}
    if cg_error || !sl_support_paths(job,layer,index) {return 0;}
    return layer;
}
fn sl_layer(job,index) {
    let sections=cad_slice_sections(job,index,1);
    if cg_error {return 0;}
    return sl_from_section(job,index,0,cg_at(sections,0));
}
// Single-mesh contour comparison before infill, support and wall offsets.
// Preserve the same winding and half-open plane conventions as a full slice.
fn cad_slice_contours(job,index,masks) {
    if !job || load64(load64(job+32)+32)!=1 {return cg_fail("Contours require one indexed mesh");}
    return sl_cut_layer_mode(job,index,masks,1);
}
fn sl_cut_layer(job,index,masks) {return sl_cut_layer_mode(job,index,masks,0);}
fn sl_cut_layer_mode(job,index,masks,contours) {
    if index<1 || index>load64(job+48) {return cg_fail("Layer outside the model");}
    let layer=cad_clear_bytes(m_take(88),88);store64(layer,cg_array());store64(layer+80,12000000);
    let z=cad_slice_layer_mid(job,index);let src=load64(job+32);let v=load64(job+24);
    let table=m_take(4096*8);let i=0;let group=0;
    while i<load64(src+24) {
        cad_clear_bytes(table,4096*8);
        let starts=cg_array();let edges=cg_array();let loops=cg_array();
        let first_face=i;
        let end=load64(load64(job+128)+group*8);group=group+1;
        i=sl_next_face(masks,i,end,0);
        while i<end {
            let t=load64(src+16)+i*32;let range=load64(job+120)+i*16;
            if masks || (load64(range)<=z && load64(range+8)>z) {
                let k=0;let from=0;let to=0;
                while k<3 {
                    let p=load64(t+k*8);let q=load64(t+((k+1)%3)*8);
                    if load64(v+p+16)<=z && load64(v+q+16)>z {to=sl_crossing(table,v,p,q,z);}
                    if load64(v+q+16)<=z && load64(v+p+16)>z {from=sl_crossing(table,v,q,p,z);}
                    k=k+1;
                }
                if !from || !to || load64(from+16) {return cg_fail("Inconsistent contour winding");}
                store64(from+16,to);
                if !cg_push(starts,from) {return 0;}
            }
            i=sl_next_face(masks,i+1,end,0);
        }
        let k=0;
        while k<cg_count(starts) {
            let start=cg_at(starts,k);
            if !load64(start+40) && !sl_loop(start,edges,loops,layer) {return 0;}
            k=k+1;
        }
        if contours {
            store64(layer,edges);store64(layer+32,loops);
            if cg_error {return 0;}
            return layer;
        }
        if !sl_toolpaths(job,layer,edges,loops,index,first_face,i,masks) {return 0;}
    }
    if cg_error || !sl_support_paths(job,layer,index) {return 0;}
    return layer;
}

fn sl_layer_length(layer) {
    return load64(layer+32)+load64(layer+40)+load64(layer+48)+load64(layer+56)+load64(layer+64)+load64(layer+72);
}

// Accumulate layers in bounded scratch space. A time slice of zero runs
// synchronously for the CLI. The interactive preview yields between layers.
// Totals: layers, empty count, first empty layer, summed length in µm,
// extruded and section volumes in millionths of a cubic mm, segment count,
// support length and volume (including interfaces), layers with support.
fn sl_scan_step(job,ms) {
    let totals=load64(job+104);let width=j_integer(load64(job+40),"width");
    let end=m_now()+ms;let batch=m_mark();let masks=0;let sections=0;let first=0;let last=0;
    let n=load64(load64(job+32)+24);let stride=((n+31)>>5)*8;
    let capacity=64;if ms {capacity=8;}
    while load64(totals)<load64(job+48) {
        let index=load64(totals)+1;
        if index>last {
            m_reset(batch);first=index;last=sl_min(index+capacity-1,load64(job+48));
            cg_begin();
            let planes=m_take((last-first+1)*8);let j=first;
            while j<=last {store64(planes+(j-first)*8,cad_slice_layer_mid(job,j));j=j+1;}
            masks=cg_slice_masks(load64(job+120),n,planes,last-first+1,j_integer(load64(job+40),"layer")*3000);
            sections=cad_section_batch(load64(job+136),planes,last-first+1);
            if cg_error {
                let why=cad_text_keep(cg_error);m_reset(batch);cg_begin();
                let text=m_cat("Layers from ",m_cat(m_int(index),m_cat(" · ",why+24)));
                cad_text_drop(why);return cg_fail(text);
            }
        }
        let row=0;if masks {row=masks+(index-first)*stride;}
        let mark=m_mark();cg_begin();
        let layer=sl_from_section(job,index,row,cg_at(sections,index-first));
        if !layer {
            let why=cad_text_keep(cg_error);m_reset(batch);cg_begin();
            let text=m_cat("Layer ",m_cat(m_int(index),m_cat(" · ",why+24)));
            cad_text_drop(why);return cg_fail(text);
        }
        let length=sl_layer_length(layer);let support=load64(layer+64)+load64(layer+72);
        let height=sl_layer_z(job,index)-sl_layer_z(job,index-1);
        if !length {
            store64(totals+8,load64(totals+8)+1);
            if !load64(totals+16) {store64(totals+16,index);}
        }
        store64(totals,index);store64(totals+24,load64(totals+24)+length);
        let extra=support*width*height/1000000;
        store64(totals+32,load64(totals+32)+(length-support)*width*height/1000000+extra);
        store64(totals+40,load64(totals+40)+load64(layer+8)/2*height/1000000);
        store64(totals+48,load64(totals+48)+cg_count(load64(layer)));
        store64(totals+56,load64(totals+56)+support);
        store64(totals+64,load64(totals+64)+extra);
        if support {store64(totals+72,load64(totals+72)+1);}
        m_reset(mark);
        if ms && m_now()>=end {m_reset(batch);return 1;}
    }
    m_reset(batch);return 1;
}

// Nominal round 1.75 mm filament has 2.405282 mm² cross section. The
// preview models rectangular extrusions, without purges or brims.
fn sl_filament_um(totals) {return load64(totals+32)*1000/2405282;}

fn sl_summary(job) {
    let totals=load64(job+104);let report=j_object();
    cg_j_int(report,"layers",load64(totals));cg_j_int(report,"emptyLayers",load64(totals+8));
    if load64(totals+16) {cg_j_int(report,"firstEmptyLayer",load64(totals+16));}
    cg_j_int(report,"segments",load64(totals+48));
    j_add(report,"pathLengthMm",cg_json_number(load64(totals+24)*1000));
    j_add(report,"sectionVolumeMm3",cg_json_number(load64(totals+40)));
    j_add(report,"extrusionVolumeMm3",cg_json_number(load64(totals+32)));
    j_add(report,"filamentDiameterMm",cg_json_number(1750000));
    j_add(report,"filamentMm",cg_json_number(sl_filament_um(totals)*1000));
    cg_j_int(report,"supportLayers",load64(totals+72));
    j_add(report,"supportPathLengthMm",cg_json_number(load64(totals+56)*1000));
    j_add(report,"supportVolumeMm3",cg_json_number(load64(totals+64)));
    j_add(report,"supportFilamentMm",cg_json_number(load64(totals+64)*1000/2405282*1000));
    return report;
}
