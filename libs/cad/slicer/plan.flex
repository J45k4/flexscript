// Printer-independent FDM preview. Keep the evaluated mesh in its own local
// frame. Neither changing the build direction nor selecting a part for the
// plate touches the document, its selectedPath, or the editor's undo stack.
// Mesh positions are nanometres. Layer paths use integer micrometres.

fn sl_min(a,b) {if a<b {return a;}return b;}
fn sl_max(a,b) {if a>b {return a;}return b;}
// Placed coordinates are nonnegative. Round each vertex once in the same
// frame, so adjacent triangles agree even on a half-micron shared edge.
fn sl_coord_um(p) {return (load64(p)+500)/1000;}

fn cad_slice_profile(k1) {
    // All profile lengths are micrometres. The machine limits and the
    // simulated process are separate from the user's saved slicer profiles.
    let p=j_object();
    let bed=220000;let height=250000;let max_layer=320;
    if k1 {
        cg_j_text(p,"printer","k1-max");cg_j_text(p,"name","Creality K1 Max");
        bed=300000;height=300000;max_layer=300;
    }else {
        cg_j_text(p,"printer","generic");cg_j_text(p,"name","Generic FDM");
    }
    cg_j_int(p,"bedX",bed);cg_j_int(p,"bedY",bed);cg_j_int(p,"bedZ",height);
    cg_j_int(p,"nozzle",400);cg_j_int(p,"minLayer",80);cg_j_int(p,"maxLayer",max_layer);
    cg_j_int(p,"layer",200);cg_j_int(p,"width",420);cg_j_int(p,"walls",2);cg_j_int(p,"infill",15);
    cg_j_int(p,"axis",0);cg_j_int(p,"supports",0);cg_j_int(p,"bedOnly",0);
    cg_j_int(p,"gyroid",0);cg_j_text(p,"filament","");
    return p;
}

fn cad_slice_axis_name(axis) {
    if axis==1 {return "-z";}if axis==2 {return "y";}
    if axis==3 {return "-y";}if axis==4 {return "x";}if axis==5 {return "-x";}
    return "z";
}

// Each transform is a rotation (determinant +1), not a reflection. The
// named source axis points up, so e.g. -y puts the positive Y face down.
fn sl_rotate(dst,src,axis) {
    let x=load64(src);let y=load64(src+8);let z=load64(src+16);
    if axis==1 {y=-y;z=-z;}
    else if axis==2 {let t=y;y=-z;z=t;}
    else if axis==3 {let t=y;y=z;z=-t;}
    else if axis==4 {let t=x;x=y;y=z;z=t;}
    else if axis==5 {let t=x;x=-y;y=z;z=-t;}
    store64(dst,x);store64(dst+8,y);store64(dst+16,z);
    return dst;
}

fn sl_list_parts(rows,items) {
    let item=pc_first(items);
    while item && !cg_error {
        if m_eq(j_string(item,"kind"),"folder") {sl_list_parts(rows,j_get(item,"items"));}
        else if m_eq(j_string(item,"type"),"part") {cg_push(rows,item);}
        item=load64(item+24);
    }
    return rows;
}

fn sl_part(project,wanted) {
    let rows=sl_list_parts(cg_array(),j_get(project,"items"));if cg_error {return 0;}
    let match=0;let count=0;let i=0;
    while i<cg_count(rows) {
        let item=cg_at(rows,i);
        if m_eq(j_string(item,"id"),wanted) {return item;}
        if m_eq(j_string(item,"name"),wanted) {match=item;count=count+1;}
        i=i+1;
    }
    if count>1 {return cg_fail("Ambiguous part name. Choose a part ID");}
    if !match {return cg_fail(m_cat("Part not found: ",wanted));}
    return match;
}

fn sl_evaluate(project,wanted) {
    // Use a throwaway document for selection and the same tessellation as
    // manufacturing exports, including the authored circle segment counts.
    let doc=project;
    if m_len(wanted) {
        let part=sl_part(project,wanted);if !part {return 0;}
        let path=pc_item_path_json(j_get(project,"items"),j_string(part,"id"));
        if !path {return cg_fail("Cannot select this part");}
        doc=j_object();
        j_add(doc,"version",j_number(4));j_add(doc,"selectedPath",path);
        // Share the immutable item list through a fresh JSON array header.
        let items=j_array();store64(items+16,pc_first(j_get(project,"items")));
        j_add(doc,"items",items);
    }
    let mesh=pc_project_mesh(doc,1);
    if !mesh || cg_error || j_get(mesh,"error") {
        let why=j_string(mesh,"error");if !m_len(why) {why="Cannot evaluate a solid for slicing";}
        return cg_fail(why);
    }
    if !j_value(j_get(mesh,"closed")) {return cg_fail("Slicing requires a closed solid");}
    let item=cad_project_item(doc);
    let name=j_string(item,"name");let assembly=m_eq(j_string(item,"type"),"assembly");
    if cad_project_is_studio(doc) {name=j_string(doc,"name");assembly=j_get(doc,"assembly")!=0;}
    let evaluated=m_take(32);store64(evaluated,mesh);store64(evaluated+8,name);
    store64(evaluated+16,assembly);store64(evaluated+24,item);return evaluated;
}

// Source: vertices, count, triangle array, count, body count, name, assembly,
// material specified in the drawing (if any).
// Each triangle stores three byte offsets into the vertex buffer and a body
// number. A body can share coordinates with another without sharing its edges.
fn sl_source(evaluated) {
    let mesh=load64(evaluated);
    let count=cg_j_count(j_get(mesh,"vertices"));let n=j_integer(mesh,"triangles");
    if !count || !n {return cg_fail("No solid to slice");}
    if count>196608 || n>393216 {return cg_fail("Slice one part at a time for this mesh");}
    let src=m_take(64);let v=m_take(count*24);let f=m_take(n*32);
    let row=pc_first(j_get(mesh,"vertices"));let i=0;
    while row {
        let c=pc_first(row);let k=0;
        while k<3 && c {store64(v+i*24+k*8,cg_number(c));c=load64(c+24);k=k+1;}
        if k!=3 || c || cg_error {return cg_fail("Invalid slice vertex");}
        row=load64(row+24);i=i+1;
    }
    let body=pc_first(j_get(mesh,"parts"));let b=0;i=0;
    while body {
        let t=pc_first(j_get(body,"triangles"));
        while t {
            if i>=n {return cg_fail("Too many mesh triangles");}
            let k=0;
            while k<3 {
                if !t || j_kind(t)!=1 || j_value(t)<0 || j_value(t)>=count {return cg_fail("Invalid slice triangle");}
                store64(f+i*32+k*8,j_value(t)*24);
                t=load64(t+24);k=k+1;
            }
            store64(f+i*32+24,b);i=i+1;
        }
        body=load64(body+24);b=b+1;
    }
    if i!=n {return cg_fail("Incomplete mesh triangles");}
    store64(src,v);store64(src+8,count);store64(src+16,f);store64(src+24,n);
    store64(src+32,b);store64(src+40,m_slice(load64(evaluated+8),m_len(load64(evaluated+8))));
    store64(src+48,load64(evaluated+16));
    let material="";if !load64(src+48) {material=cad_part_material(load64(evaluated+24));}
    store64(src+56,m_slice(material,m_len(material)));
    return src;
}

// Plan: oriented size XYZ (nm), placed vertices, source, settings, layers,
// plate contact and projected overhang (um²), first risk layer, fit flags,
// per-triangle risk layer ranges (0 if none), whole-build totals, support plan,
// per-face Z bounds and the end index of each contiguous body.
// All dimensions are local to the build plate, with the lowest point on Z=0.
// Source from cad_read_indexed or sl_source. Keep the source and settings
// alive for the lifetime of the plan. Z positions are in nanometres.
fn cad_slice_plan(src,settings) {
    if !src || !load64(src+8) || !load64(src+24) {return cg_fail("Missing slice geometry");}
    let layer=j_integer(settings,"layer");let width=j_integer(settings,"width");
    let walls=j_integer(settings,"walls");let infill=j_integer(settings,"infill");
    let axis_id=j_integer(settings,"axis");
    if layer<40 || layer>1000 || width<=0 || width>10000 || walls<1 || walls>6
        || infill<0 || infill>100 || axis_id<0 || axis_id>5 {
        return cg_fail("Invalid slice settings");
    }
    let job=cad_clear_bytes(m_take(144),144);
    store64(job+104,cad_clear_bytes(m_take(80),80));
    let v=m_take(load64(src+8)*24);let axis=j_integer(settings,"axis");
    let low=cg_v(0,0,0);let i=0;
    while i<load64(src+8) {
        let p=sl_rotate(v+i*24,load64(src)+i*24,axis);let k=0;
        while k<24 {
            let value=load64(p+k);
            if !i || value<load64(low+k) {store64(low+k,value);}
            if !i || value>load64(job+k) {store64(job+k,value);}
            k=k+8;
        }
        i=i+1;
    }
    let k=0;
    while k<24 {
        store64(job+k,load64(job+k)-load64(low+k));
        if load64(job+k)<=0 {return cg_fail("Cannot slice a zero-thickness mesh");}
        k=k+8;
    }
    i=0;
    while i<load64(src+8) {
        k=0;while k<24 {
            let p=v+i*24+k;store64(p,load64(p)-load64(low+k));k=k+8;
        }
        i=i+1;
    }
    let h=j_integer(settings,"layer");let step=h*1000;
    let layers=(load64(job+16)+step-1)/step;
    store64(job+24,v);store64(job+32,src);store64(job+40,settings);store64(job+48,layers);
    store64(job+80,load64(job)<=j_integer(settings,"bedX")*1000
        && load64(job+8)<=j_integer(settings,"bedY")*1000 && load64(job+16)<=j_integer(settings,"bedZ")*1000);
    store64(job+88,h>=j_integer(settings,"minLayer") && h<=j_integer(settings,"maxLayer"));
    let ranges=cad_clear_bytes(m_take(load64(src+24)*16),load64(src+24)*16);store64(job+96,ranges);
    // Downward faces shallower than 45 degrees from horizontal may need
    // support. Bridges and adjacent bodies still require a human decision.
    let heights=m_take(load64(src+24)*16);let ends=m_take(load64(src+32)*8);
    store64(job+120,heights);store64(job+128,ends);let group=0;
    let contact=0;let risk=0;let first=0;i=0;
    while i<load64(src+24) {
        let t=load64(src+16)+i*32;
        let a=v+load64(t);let b=v+load64(t+8);let c=v+load64(t+16);
        let ax=sl_coord_um(a);let ay=sl_coord_um(a+8);
        let dx=sl_coord_um(b)-ax;let dy=sl_coord_um(b+8)-ay;
        let ex=sl_coord_um(c)-ax;let ey=sl_coord_um(c+8)-ay;
        let nz=dx*ey-dy*ex;
        let z0=sl_min(load64(a+16),sl_min(load64(b+16),load64(c+16)));
        let z1=sl_max(load64(a+16),sl_max(load64(b+16),load64(c+16)));
        store64(heights+i*16,z0);store64(heights+i*16+8,z1);
        if i+1==load64(src+24) || load64(t+24)!=load64(t+56) {
            store64(ends+group*8,i+1);group=group+1;
        }
        if nz<0 {
            if z1<=100 {contact=contact-nz;}
            else {
                let az=sl_coord_um(a+16);let dz=sl_coord_um(b+16)-az;let ez=sl_coord_um(c+16)-az;
                let nx=dy*ez-dz*ey;let ny=dz*ex-dx*ez;
                // Scale before squaring so even a 5 m face fits in i64.
                let div=sl_max(sl_max(cg_abs(nx),cg_abs(ny)),-nz)/1000000000+1;
                if (nz/div)*(nz/div)>(nx/div)*(nx/div)+(ny/div)*(ny/div) {
                    let start=sl_min(layers,z0/step+1);
                    store64(ranges+i*16,start);store64(ranges+i*16+8,sl_min(layers,sl_max(start,(z1+step-1)/step)));
                    if !first || start<first {first=start;}
                    risk=risk-nz;
                }
            }
        }
        i=i+1;
    }
    store64(job+56,contact/2);store64(job+64,risk/2);store64(job+72,first);
    if load64(src+32)==1 {
        store64(job+136,cad_section_index(v,load64(src+8),load64(src+16),load64(src+24)));
    }
    if !sl_support_plan(job) {return 0;}
    return job;
}

fn sl_layer_z(job,layer) {
    return sl_min(layer*j_integer(load64(job+40),"layer")*1000,load64(job+16));
}
fn cad_slice_layer_mid(job,layer) {return (sl_layer_z(job,layer-1)+sl_layer_z(job,layer))/2;}
fn sl_blocked(job) {return !load64(job+80) || !load64(job+88);}
// A complete outline stack needs no skin projection or infill. The
// index contains no layer-specific work and accepts arbitrary heights.
fn cad_slice_sections(job,first,count) {
    let index=load64(job+136);
    if !index || count<1 || count>16384 || first<1 || first+count-1>load64(job+48) {return 0;}
    let planes=m_take(count*8);let step=j_integer(load64(job+40),"layer")*1000;
    let top=load64(job+16);let i=0;let z=(first-1)*step;
    while i<count {
        let next=sl_min(top,z+step);store64(planes+i*8,(z+next)/2);
        z=next;i=i+1;
    }
    return cad_section_batch(index,planes,count);
}
