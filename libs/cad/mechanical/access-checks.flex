// Access checks use explicit approach geometry. Insertion and service are
// the two directions of the same straight path from the installed pose.
// Tool access uses a flat-ended cylindrical envelope at each mounting hole.
fn cm_access_named(data,bodies,name) {
    let inst=cm_req_body(data,bodies,name);
    if !inst {return -1;}
    return cm_geo_index(bodies,j_string(inst,"id"));
}

fn cm_access_mark(data,bodies,mask,names,value) {
    let p=pc_first(names);
    while p {
        let i=cm_access_named(data,bodies,j_value(p));
        if i<0 {return 0;}
        if load8(mask+i) {return cg_fail(m_cat("Conflicting or repeated occurrence ",j_value(p)));}
        store8(mask+i,value);p=load64(p+24);
    }
    return 1;
}

// Clip a triangle to the tool's axial span. Coordinates are in the tool's
// orthogonal basis. Each clip can add at most one vertex.
fn cm_tool_clip(src,n,dst,z,above) {
    if !n {return 0;}
    let i=0;let count=0;let a=src+(n-1)*24;
    while i<n {
        let b=src+i*24;let za=load64(a+16)-z;let zb=load64(b+16)-z;
        let ina=za>=0;let inb=zb>=0;
        if !above {ina=za<=0;inb=zb<=0;}
        if ina!=inb {
            let frac=f64_div(f64_from_i64(za),f64_from_i64(za-zb));
            let out=dst+count*24;let k=0;
            while k<16 {
                let v=f64_mul(frac,f64_from_i64(load64(b+k)-load64(a+k)));
                store64(out+k,load64(a+k)+f64_to_i64_round(v));k=k+8;
            }
            store64(out+16,z);count=count+1;
        }
        if inb {m_copy(dst+count*24,b,24);count=count+1;}
        a=b;i=i+1;
    }
    return count;
}

// Disk vs projected convex polygon. Test vertices, edge interiors and the
// case where the entire tool cross section lies inside the projected face.
fn cm_tool_disk(points,n,radius) {
    if !n {return 0;}
    let i=0;let a=points+(n-1)*24;let pos=0;let neg=0;
    let r=(radius+999)/1000;
    while i<n {
        let b=points+i*24;
        let x=load64(a)/1000;let y=load64(a+8)/1000;
        let dx=load64(b)/1000-x;let dy=load64(b+8)/1000-y;
        let cross=x*dy-y*dx;let dot=-(x*dx+y*dy);let len2=dx*dx+dy*dy;
        if x*x+y*y<r*r {return 1;}
        if cross>0 {pos=1;}else if cross<0 {neg=1;}
        if dot>0 && dot<len2 {
            let d=f64_from_i64(cross);
            if f64_lt(f64_mul(d,d),f64_mul(f64_from_i64(r*r),f64_from_i64(len2))) {return 1;}
        }
        a=b;i=i+1;
    }
    return pos!=neg;
}

fn cm_tool_hits(body,origin,basis,radius,length,buf) {
    let axis=basis+48;let k=0;let center=buf+12*24;
    while k<24 {
        let a=load64(origin+k);let b=a+load64(axis+k)*length/1000000;
        store64(center+k,a+(b-a)/2);
        if a>b {let t=a;a=b;b=t;}
        if a-radius>=load64(body+88+k) || b+radius<=load64(body+64+k) {return 0;}
        k=k+8;
    }
    if cm_mrc_point_in_body(body,load64(center),load64(center+8),load64(center+16)) {return 1;}
    let tri=load64(body+16);let end=tri+load64(body+24);
    while tri<end {
        let i=0;let bottom=length;let top=0;
        while i<72 {
            let x=load64(tri+i)-load64(origin);let y=load64(tri+i+8)-load64(origin+8);
            let z=load64(tri+i+16)-load64(origin+16);
            k=0;
            while k<3 {
                let row=basis+k*24;
                store64(buf+i+k*8,(x*load64(row)+y*load64(row+8)+z*load64(row+16))/1000000);
                k=k+1;
            }
            let h=load64(buf+i+16);
            if h<bottom {bottom=h;}if h>top {top=h;}
            i=i+24;
        }
        if top>0 && bottom<length {
            let count=cm_tool_clip(buf,3,buf+6*24,0,1);
            count=cm_tool_clip(buf+6*24,count,buf,length,0);
            if cm_tool_disk(buf,count,radius) {return 1;}
        }
        tri=tri+144;
    }
    return 0;
}

fn cm_tool_check(rule,result,mech,asm_id,data,poses,bodies,issues) {
    let name=j_string(rule,"connection");let c=pc_first(j_get(mech,"connections"));let conn=0;
    while c {
        if (m_eq(j_string(c,"assemblyId"),asm_id) || !m_len(j_string(c,"assemblyId")))
            && (m_eq(j_string(c,"name"),name) || m_eq(j_string(c,"id"),name)) {
            if conn {return cg_fail("Ambiguous tool connection");}
            conn=c;
        }
        c=load64(c+24);
    }
    if !conn {return cg_fail("Missing tool connection");}
    let threaded=m_eq(j_string(conn,"kind"),"thread_engagement");
    if !threaded && !m_eq(j_string(conn,"kind"),"bolted") {return cg_fail("Expected a bolted or threaded tool connection");}
    let end=j_get(conn,j_string(rule,"side"));let id=j_string(end,"instanceId");
    let inst=pc_find(j_get(data,"instances"),id);
    let iface=cm_mrc_find_iface(mech,j_string(inst,"partId"),j_string(end,"interface"));
    let pose=cm_mrc_pose_for(poses,id);
    if !inst || !iface || !pose || !pc_first(j_get(iface,"holes")) {return cg_fail("Missing tool approach or mounting holes");}
    let holes=cm_mrc_world_holes(iface,pose);
    let n=pc_pose_vector(j_get(iface,"axis"),0);
    let axis=cm_mrc_world_dir(pose,load64(n),load64(n+8),load64(n+16));
    let sign=1;if j_value(j_get(rule,"reverse")) {sign=-1;}
    axis=cm_mrc_norm_dir(load64(axis)*sign*1000,load64(axis+8)*sign*1000,load64(axis+16)*sign*1000);
    if !axis {return cg_fail("Missing tool approach axis");}
    let u=cm_mrc_ortho_uaxis(load64(axis),load64(axis+8),load64(axis+16));
    let v=cm_mrc_cross_1e6(load64(axis),load64(axis+8),load64(axis+16),load64(u),load64(u+8),load64(u+16));
    if !v {return cg_fail("Invalid tool approach axis");}
    let basis=m_take(72);m_copy(basis,u,24);m_copy(basis+24,v,24);m_copy(basis+48,axis,24);
    let radius=(cg_number(j_get(rule,"diameterMm"))+1)/2;let length=cg_number(j_get(rule,"lengthMm"));
    let offset=0;if j_get(rule,"offsetMm") {offset=cg_number(j_get(rule,"offsetMm"));}
    let buf=m_take(13*24);let h=0;let hit=0;
    let mask=0;let against=j_get(rule,"against");
    if against {
        mask=m_take(cg_count(bodies));cad_clear_bytes(mask,cg_count(bodies));
        if !cm_access_mark(data,bodies,mask,against,1) {return 0;}
    }
    let stop=cg_count(holes);
    // One screw in a shared tapping pattern is one tool approach.
    if threaded {
        let index=j_get(end,"holeIndex");
        if m_eq(j_string(rule,"side"),"b") {
            if (stop>1 && !index) || (index && j_kind(index)!=1) {return cg_fail("Expected a threaded tool holeIndex");}
            h=j_integer(end,"holeIndex");
        }else if stop!=1 {return cg_fail("Expected one screw seat");}
        if h<0 || h>=stop {return cg_fail("Invalid threaded tool holeIndex");}
        stop=h+1;
    }
    let first=h;
    while h<stop {
        let p=cg_at(holes,h);let origin=m_take(24);let k=0;
        while k<24 {store64(origin+k,load64(p+k)+load64(axis+k)*offset/1000000);k=k+8;}
        let j=0;
        while j<cg_count(bodies) {
            let b=cg_at(bodies,j);
            if (!mask || load8(mask+j)) && cm_tool_hits(b,origin,basis,radius,length,buf) {
                let msg=m_cat(name,m_cat(" tool approach blocked by ",load64(b+8)));
                let issue=cm_mrc_add_issue(issues,"error","tool_access_blocked",msg,name,j_string(inst,"name"),load64(b+8));
                cg_j_text(issue,"checkId",j_string(rule,"id"));cg_j_int(issue,"holeIndex",h);
                j_add(issue,"originMm",cad_mm_vector(load64(origin),load64(origin+8),load64(origin+16)));
                hit=1;
            }
            j=j+1;
        }
        h=h+1;
    }
    cg_j_int(result,"holesChecked",h-first);
    return !hit;
}

// Check one moving body against one stationary body on a single leg.
// Return a diagnostic for a blocked or unresolved segment. Progress spans
// the whole route, with an equal share for each leg, in travel order.
fn cm_access_obstacle(rule,path,end,other,limit,leg,legs,probes,issues) {
    if !cm_path_candidate(path,other,limit) {return 0;}
    let a=load64(path);let b=load64(other);
    let evidence=cg_v(0,0,0);let found=1;
    if cm_geo_overlap(a,b,CM_PATH_TOL) || (limit && cm_geo_gap(a,b,limit)<limit) {store64(evidence,0);}
    else if cm_geo_overlap(end,b,CM_PATH_TOL) || (limit && cm_geo_gap(end,b,limit)<limit) {store64(evidence,CM_PATH_ONE);}
    else {found=cm_path_search(path,other,0,CM_PATH_ONE,limit,evidence);}
    store64(probes,load64(probes)+load64(evidence+16));
    if !found {return 0;}
    let u=load64(evidence);let code="removal_blocked";
    if m_eq(j_string(rule,"type"),"insertion") {
        code="insertion_blocked";u=CM_PATH_ONE-u;leg=legs-1-leg;
    }
    let msg=m_cat(load64(a+8),m_cat(" path blocked by ",load64(b+8)));
    if found<0 {code="access_unverified";msg="Cannot resolve access path";}
    let issue=cm_mrc_add_issue(issues,"error",code,msg,"",load64(a+8),load64(b+8));
    cg_j_text(issue,"checkId",j_string(rule,"id"));
    if legs>1 {
        cg_j_int(issue,"segmentIndex",leg);
        if found>0 {j_add(issue,"segmentProgress",cg_json_number(u/100));}
    }
    if found>0 {j_add(issue,"progress",cg_json_number((leg*CM_PATH_ONE+u)/legs/100));}
    return 1;
}

fn cm_access_path(rule,result,data,bodies,issues) {
    let n=cg_count(bodies);let mask=m_take(n);cad_clear_bytes(mask,n);
    let target=cm_access_named(data,bodies,j_string(rule,"target"));if target<0 {return 0;}
    store8(mask+target,1);
    if !cm_access_mark(data,bodies,mask,j_get(rule,"movesWith"),1)
        || !cm_access_mark(data,bodies,mask,j_get(rule,"exclude"),2) {return 0;}
    let points=cm_geo_access_points(rule);
    if !points {return cg_fail("Invalid access path");}
    let legs=1+cg_j_count(j_get(rule,"waypointsMm"));
    let limit=0;if j_get(rule,"minClearanceMm") {limit=cg_number(j_get(rule,"minClearanceMm"));}
    let i=0;let hit=0;let pairs=0;let probes=m_take(8);store64(probes,0);
    // Reuse stationary path records for all the moving parts and legs.
    let stationary=m_take(n*8);
    while i<n {
        if !load8(mask+i) {store64(stationary+i*8,cm_path_body(cg_at(bodies,i),0));}
        i=i+1;
    }
    i=0;
    while i<n {
        if load8(mask+i)==1 {
            let a=cg_at(bodies,i);let original=cm_path_body(a,0);let leg=0;
            while leg<legs {
                let v=points+leg*24;
                let path=cm_path_body(a,cm_path_op(0,cg_sub(v+24,v),0,0,0));
                let end=cm_path_pose(path,CM_PATH_ONE);
                if !end {cm_path_release(original,a);return cg_fail("Cannot mesh access path");}
                let j=0;
                while j<n {
                    if !load8(mask+j) {
                        if !leg {pairs=pairs+1;}
                        if cm_access_obstacle(rule,path,end,load64(stationary+j*8),limit,leg,legs,probes,issues) {hit=1;}
                    }
                    j=j+1;
                }
                cm_path_release(original,a);a=end;leg=leg+1;
            }
            cm_path_release(original,a);
        }
        i=i+1;
    }
    if legs>1 {cg_j_int(result,"segmentsChecked",legs);}
    cg_j_int(result,"checkedPairs",pairs);cg_j_int(result,"probes",load64(probes));
    return !hit;
}
