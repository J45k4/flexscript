// A modeled screw can occupy a tap drill's thread annulus. Prove this for
// one specified pilot at its installed pose. All dimensions below are nm,
// local interface axes use 1e6 and normalized world directions use 1e9.
fn cm_thread_along(p,d,s) {
    return cg_v(load64(p)+load64(d)*s/1000000000,
        load64(p+8)+load64(d+8)*s/1000000000,load64(p+16)+load64(d+16)*s/1000000000);
}

fn cm_thread_tri(out,a,b,c) {
    return cm_col_store_tri(out,load64(a),load64(a+8),load64(a+16),
        load64(b),load64(b+8),load64(b+16),load64(c),load64(c+8),load64(c+16));
}

// Closed, flat-ended gauge. Testing the whole cylinder also catches blind
// bottoms and thin webs that a few point samples along the hole can miss.
fn cm_thread_blocked(body,start,end,u,v,radius) {
    let n=24;let count=n*4;
    let tris=m_take(count*144);let bvh=m_take(count*2*64);
    let first=0;let last=0;let i=0;
    while i<=n {
        let angle=i*360000/n;
        let x=radius*cg_cos(angle)/1000000;let y=radius*cg_sin(angle)/1000000;
        let p=cm_thread_along(cm_thread_along(start,u,x),v,y);
        let q=cm_thread_along(cm_thread_along(end,u,x),v,y);
        if i {
            let t=tris+(i-1)*576;
            cm_thread_tri(t,start,p,first);cm_thread_tri(t+144,end,last,q);
            cm_thread_tri(t+288,first,p,q);cm_thread_tri(t+432,first,q,last);
        }
        first=p;last=q;i=i+1;
    }
    let next=m_take(8);store64(next,0);
    let root=cm_col_bvh_build(tris,0,count,bvh,next,0);
    let probe=m_take(128);cad_clear_bytes(probe,128);
    store64(probe+16,tris);store64(probe+24,count*144);
    store64(probe+32,bvh);store64(probe+48,root);
    m_copy(probe+64,bvh+root*64,48);
    return cm_geo_overlap(probe,body,0);
}

// Measure the actual screw mesh about the declared shoulder plane. Every
// triangle entering the shank has to fit in the major-diameter cylinder,
// including all three corners of triangles that cross the plane.
fn cm_thread_profile(screw,seat,axis,major,length,profile) {
    let tri=load64(screw+16);let end=tri+load64(screw+24);
    let tip=0;let head=0;let outside=0;let shank=0;let shoulder=0;
    let eps=5000;
    while tri<end {
        let mark=m_mark();let depth=0;let radius=0;let k=0;
        while k<3 {
            let p=tri+24*k;let z=cg_dot(cg_sub(p,seat),axis);
            if cg_abs(z)>1000000000 {m_reset(mark);return 0;}
            let r=cg_distance(p,cm_thread_along(seat,axis,z));
            if r>1000000000 {m_reset(mark);return 0;}
            if cg_abs(z)<=eps && r>major/2+eps {shoulder=1;}
            if r>radius {radius=r;}
            if z>depth {depth=z;}
            if z<head {head=z;}
            k=k+1;
        }
        m_reset(mark);
        if depth>eps && radius>shank {shank=radius;}
        if radius>outside {outside=radius;}
        if depth>tip {tip=depth;}
        tri=tri+144;
    }
    if !shoulder || cg_abs(tip-length)>eps || cg_abs(shank-major/2)>eps || head>=0 || outside<=shank {return 0;}
    store64(profile,head);store64(profile+8,outside);store64(profile+16,tip);
    return 1;
}

fn cm_thread_axis(face,pose) {
    let a=j_get(face,"axis");
    let dir=cm_mrc_world_dir(pose,cg_number(j_get(a,"x")),cg_number(j_get(a,"y")),cg_number(j_get(a,"z")));
    return cg_normal(dir);
}

fn cm_thread_metric(name) {
    // M2, M2.5, M4, etc. Do not infer the size from the part's display name.
    let n=m_len(name);if n<2 || n>9 || load8(name)!=77 {return 0;}
    let i=1;let dot=0;let value=0;let div=1;
    while i<n {
        let ch=load8(name+i);
        if ch==46 && !dot && i>1 && i+1<n {dot=1;}
        else if ch>=48 && ch<=57 {
            value=value*10+ch-48;
            if dot {div=div*10;}
        }else {return 0;}
        i=i+1;
    }
    return value*1000000/div;
}

fn cm_thread_pattern(face) {
    let holes=j_get(face,"holes");
    if !m_eq(j_string(face,"kind"),"bolt_pattern") || j_kind(holes)!=3 || !pc_first(holes) {return 0;}
    let h=pc_first(holes);
    while h {
        if j_kind(h)!=3 || cg_j_count(h)!=2 {return 0;}
        h=load64(h+24);
    }
    return 1;
}

fn cm_thread_proof(c,sa,rb,pa,pb,screw,receiver,row) {
    if !pa || !pb || !load64(screw+56) || !load64(receiver+56) || j_value(j_get(c,"allowOverlap")) {
        return "Thread engagement needs two collision-enabled bodies without allowOverlap";
    }
    if j_get(c,"allowContact") && !j_value(j_get(c,"allowContact")) {return "Thread engagement requires contact";}
    let role=j_string(rb,"role");
    if !m_eq(j_string(sa,"role"),"external_thread") || (!m_eq(role,"thru") && !m_eq(role,"threaded"))
        || !cm_thread_pattern(sa) || !cm_thread_pattern(rb) {
        return "Expected an external thread and a drilled pilot";
    }
    let major=cm_thread_metric(j_string(sa,"thread"));
    let pilot=cg_number(j_get(rb,"holeDiameterMm"));
    let length=cg_number(j_get(sa,"thicknessMm"));let depth=cg_number(j_get(rb,"thicknessMm"));
    if !m_eq(j_string(sa,"thread"),j_string(rb,"thread")) || major<=0 || major>1000000000
        || pilot<=0 || pilot>=major || length<=0 || length>1000000000 || depth<=0 || cg_error {
        return "Invalid or mismatched thread, length or pilot dimensions";
    }
    let axis=cm_thread_axis(sa,pa);let outward=cm_thread_axis(rb,pb);
    if !axis || !outward || cg_dot(axis,outward)> -999999990 {return "Thread axes must oppose each other";}
    let seats=cm_mrc_world_holes(sa,pa);let holes=cm_mrc_world_holes(rb,pb);
    let idx=j_integer(j_get(c,"b"),"holeIndex");
    if cg_error || cg_count(seats)!=1 || idx<0 || idx>=cg_count(holes)
        || (j_get(j_get(c,"b"),"holeIndex") && j_kind(j_get(j_get(c,"b"),"holeIndex"))!=1)
        || (cg_count(holes)>1 && !j_get(j_get(c,"b"),"holeIndex")) {
        return "Expected a screw seat and a valid pilot holeIndex";
    }
    let seat=cg_at(seats,0);let face=cg_at(holes,idx);
    let grip=cg_dot(cg_sub(face,seat),axis);
    if grip< -5000 || grip>=length || cg_distance(cm_thread_along(seat,axis,grip),face)>5000 {
        return "Screw is offset from the pilot or does not reach it";
    }
    let profile=m_take(24);
    if !cm_thread_profile(screw,seat,axis,major,length,profile) {
        return "Screw mesh does not match the nominal shank and under-head length";
    }
    let engaged=load64(profile+16)-grip;
    if engaged<=5000 || engaged>depth+5000 {return "Screw tip outside the usable thread depth";}
    let ref=cg_v(1000000000,0,0);if cg_abs(load64(axis))>900000000 {ref=cg_v(0,1000000000,0);}
    let u=cg_normal(cg_cross(ref,axis));let v=cg_normal(cg_cross(axis,u));
    if !u || !v {return "Invalid thread frame";}
    // The circumscribed head gauge covers the entire exposed screw. The
    // core gauge fits inside a 16-sided tap drill (apothem ~0.981 R).
    let travel=0;let release=load64(row+24);
    if release {
        travel=cg_number(j_get(c,"withdrawalMm"));
        if cg_error || travel<=0 || travel>length {return "Withdrawal must be positive and within the shank length";}
        // The extra head clearance is checked once, over the complete
        // requested service stroke. Store the same datum in both parts.
        store64(release,travel);store64(release+8,sa);store64(release+16,rb);
        m_copy(release+24,ca_point(ca_inverse(pa),seat),24);
        m_copy(release+48,ca_point(ca_inverse(pb),seat),24);
    }
    let outside=cm_thread_along(seat,axis,load64(profile)-5000-travel);
    let lip=cm_thread_along(seat,axis,grip-2000);
    let tip=cm_thread_along(seat,axis,load64(profile+16));
    if cm_thread_blocked(receiver,outside,lip,u,v,load64(profile+8)*102/100) {
        return "Receiving part intrudes into the screw head or grip";
    }
    if cm_thread_blocked(receiver,lip,tip,u,v,pilot*49/100) {return "Blocked pilot or screw bottomed out";}
    let mid=cm_thread_along(seat,axis,grip+engaged/2);
    let rad=(major+pilot)/4;let k=0;
    while k<4 {
        let dir=u;if k>=2 {dir=v;}
        let p=cm_thread_along(mid,dir,rad);
        if !cm_mrc_point_in_body(receiver,load64(p),load64(p+8),load64(p+16)) {
            return "Pilot has no surrounding thread material";
        }
        rad= -rad;k=k+1;
    }
    if !cm_geo_overlap(screw,receiver,CM_PATH_TOL) {return "No contact at the declared thread";}
    store64(row+16,engaged);
    return 0;
}

// One row per screw index: one-based receiver, diagnostic, engagement
// depth and optional withdrawal geometry. Never infer threads by name.
fn cm_thread_map(bodies,data,poses,mech,asm_id) {
    if cg_error {return 0;}
    let links=0;let instances=j_get(data,"instances");
    let c=pc_first(j_get(mech,"connections"));
    while c {
        if m_eq(j_string(c,"kind"),"thread_engagement")
            && (!m_len(j_string(c,"assemblyId")) || m_eq(j_string(c,"assemblyId"),asm_id)) {
            if !links {links=m_take(cg_count(bodies)*32);cad_clear_bytes(links,cg_count(bodies)*32);}
            let ea=j_get(c,"a");let eb=j_get(c,"b");
            let aid=j_string(ea,"instanceId");let bid=j_string(eb,"instanceId");
            let a=cm_geo_index(bodies,aid);let b=cm_geo_index(bodies,bid);
            if a>=0 && b>=0 {
                let row=links+32*a;
                if load64(row) || load64(row+8) || a==b {
                    store64(row,0);store64(row+8,"Expected one distinct threaded target per screw");
                }else {
                    if j_get(c,"withdrawalMm") {store64(row+24,m_take(72));}
                    let mark=m_mark();
                    let sa=cm_mrc_find_iface(mech,j_string(pc_find(instances,aid),"partId"),j_string(ea,"interface"));
                    let rb=cm_mrc_find_iface(mech,j_string(pc_find(instances,bid),"partId"),j_string(eb,"interface"));
                    let err=cm_thread_proof(c,sa,rb,cm_mrc_pose_for(poses,aid),cm_mrc_pose_for(poses,bid),
                        cg_at(bodies,a),cg_at(bodies,b),row);
                    if cg_error {err="Malformed thread engagement geometry";cg_error=0;}
                    m_reset(mark);
                    if err {store64(row+8,err);}else {store64(row,b+1);}
                }
            }
        }
        c=load64(c+24);
    }
    return links;
}

fn cm_thread_pair(links,i,j) {
    return links && (load64(links+32*i)==j+1 || load64(links+32*j)==i+1);
}

// Measurement retains geometric overlap counts. Annotate only entries
// independently verified by the same checks as the mechanical report.
fn cm_thread_measure(project,bodies) {
    let mech=cm_mrc_mechanical(project);
    let c=pc_first(j_get(mech,"connections"));
    while c {
        if m_eq(j_string(c,"kind"),"thread_engagement") {
            let item=cad_project_item(project);
            if !m_eq(j_string(item,"type"),"assembly") {return 0;}
            let data=j_get(item,"data");let poses=pc_assembly_poses(data);
            if !poses || cg_count(poses)!=cg_count(bodies) {return 0;}
            return cm_thread_map(bodies,data,poses,mech,j_string(item,"id"));
        }
        c=load64(c+24);
    }
    return 0;
}

fn cm_thread_measure_pair(out,links,i,j) {
    if i<0 || j<0 || !cm_thread_pair(links,i,j) {return 0;}
    let row=links+32*i;
    if load64(row)!=j+1 {row=links+32*j;}
    j_add(out,"threadEngagementMm",cg_json_number(load64(row+16)));
    return 1;
}

fn cm_thread_in_stroke(r,seat,origin,outward) {
    let shift=cg_dot(cg_sub(seat,origin),outward);
    return shift>= -500 && shift<=load64(r)+500 && cg_distance(seat,cm_thread_along(origin,outward,shift))<=500;
}

// Only motion inside the two proven cylinders is thread contact. After
// removing shared rigid motion, accept one spin about the screw axis and
// one monotone axial translation. Checking endpoints alone could miss a
// sideways arc, an eccentric pivot or two independently timed movements.
fn cm_thread_stroke(links,i,j,bodies,poses,path_i,path_j) {
    let a=i;let b=j;let screw=path_i;let receiver=path_j;
    if load64(links+32*i)!=j+1 {a=j;b=i;screw=path_j;receiver=path_i;}
    let r=load64(links+32*a+24);if !r {return 0;}
    let pa=cm_mrc_pose_for(poses,load64(cg_at(bodies,a)));
    let pb=cm_mrc_pose_for(poses,load64(cg_at(bodies,b)));
    if !pa || !pb {return 0;}
    let outward=cm_thread_axis(load64(r+16),pb);let axis=cm_thread_axis(load64(r+8),pa);
    if !axis || !outward || cg_distance(axis,cg_v(-load64(outward),-load64(outward+8),-load64(outward+16)))>4000 {return 0;}
    let seat=ca_point(pa,r+24);let origin=ca_point(pb,r+48);
    if !cm_thread_in_stroke(r,seat,origin,outward) {return 0;}
    if !screw {return 1;}
    if load64(cm_path_relative(receiver,screw)+8) {return 0;}
    let op=load64(cm_path_relative(screw,receiver)+8);
    if op && load64(op+16) {
        let spin=cg_normal(load64(op+16));
        if !spin || cg_distance(load64(op+8),seat)>500
            || (cg_distance(spin,axis)>4000 && cg_distance(spin,outward)>4000) {return 0;}
        op=load64(op);
    }
    if !op {return 1;}
    if load64(op) || load64(op+16) {return 0;}
    let d=load64(op+8);
    let end=cg_v(load64(seat)+load64(d),load64(seat+8)+load64(d+8),load64(seat+16)+load64(d+16));
    return cm_thread_in_stroke(r,end,origin,outward);
}
