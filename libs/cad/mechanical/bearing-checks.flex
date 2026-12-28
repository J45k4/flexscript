// Axial assembly and bearing checks use the saved world-space solids, never
// a claimed hole diameter from a connection. Coordinates are nanometres.
fn cm_axial_coord(rule) {
    let a=j_string(rule,"axis");
    if m_eq(a,"x") {return 0;}
    if m_eq(a,"y") {return 8;}
    if m_eq(a,"z") {return 16;}
    return -1;
}

// A stage has one moving group and the parts already installed. Compute the
// stroke to completely separate their projections, then use the same path
// solver as an explicit insertion. Keep failed alternatives local to a stage.
fn cm_assembly_side(rule,side,group,others,k,sign,limit,probes) {
    let extent=0;let i=0;let j=0;
    let edge=load64(cg_at(group,0)+64+k);
    if sign<0 {edge=load64(cg_at(group,0)+88+k);}
    while j<cg_count(group) {
        let body=cg_at(group,j);
        if sign>0 && load64(body+64+k)<edge {edge=load64(body+64+k);}
        if sign<0 && load64(body+88+k)>edge {edge=load64(body+88+k);}
        j=j+1;
    }
    while i<cg_count(others) {
        let b=cg_at(others,i);
        let d=load64(b+88+k)-edge;
        if sign<0 {d=edge-load64(b+64+k);}
        if d>extent {extent=d;}
        i=i+1;
    }
    let delta=cg_v(0,0,0);store64(delta+k,sign*(extent+limit+1000000));
    j_add(side,"offsetMm",cad_mm_vector(load64(delta),load64(delta+8),load64(delta+16)));
    let blocked=j_array();let probe=j_object();
    cg_j_text(probe,"type","insertion");cg_j_text(probe,"id",j_string(rule,"id"));
    let fixed=cg_array();i=0;
    while i<cg_count(others) {cg_push(fixed,cm_path_body(cg_at(others,i),0));i=i+1;}
    let op=cm_path_op(0,delta,0,0,0);j=0;
    while j<cg_count(group) {
        let path=cm_path_body(cg_at(group,j),op);
        let end=cm_path_pose(path,CM_PATH_ONE);
        if !end {return cg_fail("Cannot mesh assembly path");}
        i=0;
        while i<cg_count(fixed) {
            cm_access_obstacle(probe,path,end,cg_at(fixed,i),limit,0,1,probes,blocked);
            i=i+1;
        }
        cm_path_release(path,end);
        j=j+1;
    }
    let status=1;let p=pc_first(blocked);
    while p {
        if m_eq(j_string(p,"code"),"insertion_blocked") {status=0;}
        else if status {status=-1;}
        p=load64(p+24);
    }
    let label="clear";if !status {label="blocked";}else if status<0 {label="unverified";}
    cg_j_text(side,"status",label);j_add(side,"issues",blocked);
    return status;
}

fn cm_assembly_path(rule,result,data,bodies,issues) {
    let target=cm_access_named(data,bodies,j_string(rule,"target"));
    if target<0 {return 0;}
    let n=cg_count(bodies);let mask=m_take(n);cad_clear_bytes(mask,n);store8(mask+target,1);
    let against=j_get(rule,"against");
    if !cm_access_mark(data,bodies,mask,j_get(rule,"movesWith"),1)
        || !cm_access_mark(data,bodies,mask,against,2) {return 0;}
    let others=cg_array();let group=cg_array();let i=0;
    while i<n {
        if load8(mask+i)==1 {cg_push(group,cg_at(bodies,i));}
        else if load8(mask+i)==2 || !against {cg_push(others,cg_at(bodies,i));}
        i=i+1;
    }
    if !cg_count(others) {return cg_fail("Assembly path needs a stationary part");}
    let moving=cg_at(bodies,target);let k=cm_axial_coord(rule);
    let limit=cm_extra_number(rule,"minClearanceMm");let side=j_string(rule,"side");
    let probes=m_take(8);store64(probes,0);
    let clear=0;let unknown=0;let sign=1;let pairs=0;let blocker="";
    while sign>= -1 {
        let name="positive";if sign<0 {name="negative";}
        if !m_len(side) || m_eq(side,"either") || m_eq(side,name) {
            let item=j_object();j_add(result,name,item);
            let status=cm_assembly_side(rule,item,group,others,k,sign,limit,probes);
            if cg_error {return 0;}
            pairs=pairs+cg_count(group)*cg_count(others);
            if status==1 {if !clear {cg_j_text(result,"approach",name);}clear=1;}
            else if status<0 {unknown=1;}
            else if !m_len(blocker) {blocker=j_string(pc_first(j_get(item,"issues")),"instanceB");}
        }
        sign=sign-2;
    }
    cg_j_int(result,"checkedPairs",pairs);cg_j_int(result,"probes",load64(probes));
    if clear {return 1;}
    let code="assembly_blocked";let msg="No clear axial assembly path for ";
    if unknown {code="assembly_unverified";msg="Cannot verify axial assembly path for ";blocker="";}
    let issue=cm_mrc_add_issue(issues,"error",code,m_cat(msg,load64(moving+8)),"",load64(moving+8),blocker);
    cg_j_text(issue,"checkId",j_string(rule,"id"));
    return 0;
}

fn cm_fit_range(rule,key,positive) {
    let arr=j_get(rule,key);
    if j_kind(arr)!=3 || cg_j_count(arr)!=2 {return 0;}
    let start=pc_first(arr);let low=cg_number(start);let high=cg_number(load64(start+24));
    if cg_error {cg_error=0;return 0;}
    if low>high || (positive && low<=0) {return 0;}
    return cg_v(low,high,0);
}

fn cm_fit_validate(rule) {
    let a=j_string(rule,"shaft");let b=j_string(rule,"bearing");let c=j_string(rule,"housing");
    if !m_len(a) || !m_len(b) || !m_len(c) || m_eq(a,b) || m_eq(b,c) || m_eq(a,c) {
        return "Expected distinct shaft, bearing and housing occurrences";
    }
    if !cm_motion_read_vec3(j_get(rule,"centerMm"),m_take(24)) || !cm_geo_dimension(rule,"widthMm",1,1) {
        return "Expected a centerMm triple and positive widthMm";
    }
    let bore=cm_fit_range(rule,"boreMm",1);let outside=cm_fit_range(rule,"outsideMm",1);
    if !bore || !outside || load64(bore+8)>=load64(outside) || !cm_fit_range(rule,"shaftMm",1)
        || !cm_fit_range(rule,"housingMm",1) {
        return "Expected ordered positive diameter limits and distinct bearing races";
    }
    if !cm_fit_range(rule,"innerClearanceMm",0) || !cm_fit_range(rule,"outerClearanceMm",0) {
        return "Expected ordered inner and outer diametral clearance limits";
    }
    let stops=j_get(rule,"stops");
    if stops && (j_kind(stops)!=3 || !pc_first(stops) || cg_j_count(stops)>16) {
        return "Expected 1 to 16 bearing stops";
    }
    let p=pc_first(stops);
    while p {
        let err=cm_geo_fields(p,"bearingStop");if err {return err;}
        let side=j_string(p,"side");let name=j_string(p,"part");
        if !m_len(name) || m_eq(name,b) || (!m_eq(side,"positive") && !m_eq(side,"negative"))
            || !cm_geo_dimension(p,"maxGapMm",1,0) || !cm_geo_dimension(p,"radiusMm",1,1) {
            return "Expected a stop part, positive or negative side, radiusMm and non-negative maxGapMm";
        }
        let diameter=cg_number(j_get(p,"radiusMm"))*2;
        if diameter<=load64(bore+8) || diameter>=load64(outside) {
            return "Stop radius must be on the bearing end face";
        }
        p=load64(p+24);
    }
    return 0;
}

// Extruded circles may have extra vertices in the middle of a flat.
// Match the two adjacent faces at each section point, and only measure
// a corner when their projected directions actually turn. Otherwise such
// subdivisions of the same flat can look like an undersized bore.
fn cm_fit_corner(buckets,x,y,u,v) {
    let slot=buckets+((x*31+y*73)&1023)*8;
    let p=load64(slot);
    while p {
        if load64(p)==x && load64(p+8)==y {
            let a=f64_from_i64(load64(p+16));let b=f64_from_i64(load64(p+24));
            let c=f64_from_i64(u);let d=f64_from_i64(v);
            let cross=f64_mul(f64_sub(f64_mul(a,d),f64_mul(b,c)),f64_from_i64(1000));
            let dot=f64_add(f64_mul(a,c),f64_mul(b,d));
            if f64_lt(f64_mul(dot,dot),f64_mul(cross,cross)) {
                let fx=f64_from_i64(x);let fy=f64_from_i64(y);
                let radius=f64_sqrt(f64_add(f64_mul(fx,fx),f64_mul(fy,fy)));
                store64(p+56,f64_to_i64_round(f64_mul(f64_from_i64(2),radius)));
            }
            return p;
        }
        p=load64(p+32);
    }
    p=m_take(72);cad_clear_bytes(p+40,32);store64(p,x);store64(p+8,y);store64(p+16,u);store64(p+24,v);
    store64(p+32,load64(slot));store64(slot,p);
    return p;
}

fn cm_fit_link(p,q) {
    if !load64(p+40) {store64(p+40,q);}
    else if !load64(p+48) {store64(p+48,q);}
    else {store64(p+64,1);}
    return 0;
}

// Require a single closed contour around the axis. Several disconnected
// pads or a local notch must not pass merely by hitting all angular bins.
fn cm_fit_contour(first,limits) {
    let p=first;let prev=0;let sectors=0;let winding=0;
    while p {
        if load64(p+64) || !load64(p+40) || !load64(p+48) {return 0;}
        store64(p+64,1);
        let d=load64(p+56);let x=load64(p);let y=load64(p+8);
        if d {
            if d<load64(limits) || d>load64(limits+8) {return 0;}
            let a=f64_atan2(f64_from_i64(y),f64_from_i64(x));
            let angle=f64_to_i64_round(f64_mul(a,f64_from_i64(1000000000)));
            let bin=((angle+6283185307)*16+3141592653)/6283185307;
            sectors=sectors | (1 << (bin%16));
        }
        let next=load64(p+40);if next==prev {next=load64(p+48);}
        let v=load64(next+8);
        if (y<=0 && v>0) || (y>0 && v<=0) {
            let cross=f64_sub(f64_mul(f64_from_i64(x),f64_from_i64(v)),
                f64_mul(f64_from_i64(y),f64_from_i64(load64(next))));
            if v>y && f64_lt(0,cross) {winding=winding+1;}
            if v<y && f64_lt(cross,0) {winding=winding-1;}
        }
        if next==first {return cg_abs(winding)==1 && sectors==65535;}
        prev=p;p=next;
    }
    return 0;
}

// A faceted cylinder's across-flats size depends on tessellation. Recover
// the generating diameter from section corners, checking angular coverage and
// concentricity at three sections. Diameters outside the selected band
// (e.g. a second bore through a hollow shaft) cannot satisfy the land.
fn cm_fit_section(body,center,k,z,inside,limits) {
    let mark=m_mark();let buckets=m_take(8192);cad_clear_bytes(buckets,8192);
    let x=(k+8)%24;let y=(k+16)%24;let first=0;let diameter=0;
    let tri=load64(body+16);let end=tri+load64(body+24);
    while tri<end {
        let a=tri+48;let b=tri;let other=0;
        while b<tri+72 {
            let za=load64(a+k);let zb=load64(b+k);
            if (za<=z && zb>z) || (zb<=z && za>z) {
                let lo=a;let hi=b;if za>zb {lo=b;hi=a;}
                let dz=f64_from_i64(load64(hi+k)-load64(lo+k));
                let sx=f64_div(f64_from_i64(load64(hi+x)-load64(lo+x)),dz);
                let sy=f64_div(f64_from_i64(load64(hi+y)-load64(lo+y)),dz);
                let h=f64_from_i64(z-load64(lo+k));
                let dx=load64(lo+x)-load64(center+x)+f64_to_i64_round(f64_mul(sx,h));
                let dy=load64(lo+y)-load64(center+y)+f64_to_i64_round(f64_mul(sy,h));
                let c=tri+72-(a-tri)-(b-tri);
                let cz=f64_from_i64(load64(c+k)-load64(lo+k));
                let u=load64(c+x)-load64(lo+x)-f64_to_i64_round(f64_mul(sx,cz));
                let v=load64(c+y)-load64(lo+y)-f64_to_i64_round(f64_mul(sy,cz));
                let p=cm_fit_corner(buckets,dx,dy,u,v);
                let d=load64(p+56);
                if d && (!diameter || (inside && d<diameter) || (!inside && d>diameter)) {
                    diameter=d;first=p;
                }
                if other && other!=p {cm_fit_link(other,p);cm_fit_link(p,other);}
                other=p;
            }
            a=b;b=b+24;
        }
        tri=tri+144;
    }
    let ok=cm_fit_contour(first,limits);
    m_reset(mark);
    if !ok {return -diameter;}
    return diameter;
}

fn cm_fit_land(result,issues,rule,body,center,k,width,key,inside) {
    let limits=cm_fit_range(rule,key,1);let slice= -1;let valid=1;let measured=0;
    while slice<=1 {
        let z=load64(center+k)+slice*width*2/5;
        let d=cm_fit_section(body,center,k,z,inside,limits);
        if d<=0 {valid=0;}
        if !measured || (inside && cg_abs(d)<measured) || (!inside && cg_abs(d)>measured) {measured=cg_abs(d);}
        slice=slice+1;
    }
    j_add(result,key,cg_json_number(measured));
    if !valid {
        let o=cm_mrc_add_issue(issues,"error","bearing_land",m_cat("No complete coaxial seat within ",key),"",load64(body+8),"");
        cg_j_text(o,"checkId",j_string(rule,"id"));cg_j_text(o,"dimension",key);
        j_add(o,"measuredMm",cg_json_number(measured));
    }
    return valid;
}

fn cm_fit_clearance(rule,result,issues,hole,shaft,key) {
    let a=cm_fit_range(rule,hole,1);let b=cm_fit_range(rule,shaft,1);
    let low=load64(a)-load64(b+8);let high=load64(a+8)-load64(b);
    let values=j_array();j_add(values,0,cg_json_number(low));j_add(values,0,cg_json_number(high));
    j_add(result,key,values);
    let required=cm_fit_range(rule,key,0);
    if low>=load64(required) && high<=load64(required+8) {return 1;}
    let o=cm_mrc_add_issue(issues,"error","bearing_fit",m_cat("Worst-case fit outside ",key),"",j_string(rule,"bearing"),"");
    cg_j_text(o,"checkId",j_string(rule,"id"));cg_j_text(o,"dimension",key);
    j_add(o,"minMm",cg_json_number(low));j_add(o,"maxMm",cg_json_number(high));
    return 0;
}

// A radial fit alone leaves open the possibility of a floating race.
// Find the nearest flat face along the requested half-axis at each sample.
fn cm_fit_face(body,center,k,sign,x,y) {
    let i=(k+8)%24;let j=(k+16)%24;let best= -1;
    let t=load64(body+16);let end=t+load64(body+24);
    while t<end {
        let z=load64(t+k);let h=(z-load64(center+k))*sign;
        if h>=0 && (best<0 || h<best) && z==load64(t+24+k) && z==load64(t+48+k)
            && x>=load64(t+72+i) && x<=load64(t+96+i) && y>=load64(t+72+j) && y<=load64(t+96+j) {
            let a=t+48;let b=t;let pos=0;let neg=0;
            while b<t+72 {
                let cross=f64_sub(f64_mul(f64_from_i64(load64(a+i)-x),f64_from_i64(load64(b+j)-y)),
                    f64_mul(f64_from_i64(load64(a+j)-y),f64_from_i64(load64(b+i)-x)));
                if f64_lt(cross,0) {neg=1;}else if f64_lt(0,cross) {pos=1;}
                a=b;b=b+24;
            }
            if pos!=neg {best=h;}
        }
        t=t+144;
    }
    return best;
}

fn cm_fit_stop(rule,p,out,issues,race,part,center,k,width) {
    let sign=1;let side=j_string(p,"side");if m_eq(side,"negative") {sign= -1;}
    let r=cg_number(j_get(p,"radiusMm"));let max_gap=cg_number(j_get(p,"maxGapMm"));
    let count=0;let worst=0;let valid=1;let angle=0;
    while angle<360000 {
        let x=load64(center+(k+8)%24)+r*cg_cos(angle)/1000000;
        let y=load64(center+(k+16)%24)+r*cg_sin(angle)/1000000;
        let h=cm_fit_face(race,center,k,sign,x,y);
        let stop=cm_fit_face(part,center,k,sign,x,y);
        if h<0 || stop<0 || cg_abs(h-width/2)>200 {valid=0;}
        else {
            let gap=stop-h;
            if gap<0 || gap>max_gap {valid=0;}
            if cg_abs(gap)>cg_abs(worst) {worst=gap;}
            count=count+1;
        }
        angle=angle+22500;
    }
    let summary=j_object();j_add(out,0,summary);
    cg_j_text(summary,"part",load64(part+8));cg_j_text(summary,"side",side);
    j_add(summary,"radiusMm",cg_json_number(r));cg_j_int(summary,"samples",count);
    if count {j_add(summary,"worstGapMm",cg_json_number(worst));}
    j_add(summary,"passed",j_new(5,valid));
    if !valid {
        let issue=cm_mrc_add_issue(issues,"error","bearing_stop","Missing or misplaced bearing shoulder","",load64(race+8),load64(part+8));
        cg_j_text(issue,"checkId",j_string(rule,"id"));cg_j_text(issue,"side",side);
        cg_j_int(issue,"samples",count);
        if count {j_add(issue,"worstGapMm",cg_json_number(worst));}
    }
    return valid;
}

fn cm_bearing_fit(rule,result,data,bodies,issues) {
    let a=cm_access_named(data,bodies,j_string(rule,"shaft"));
    let b=cm_access_named(data,bodies,j_string(rule,"bearing"));
    let c=cm_access_named(data,bodies,j_string(rule,"housing"));
    if a<0 || b<0 || c<0 {return 0;}
    if a==b || b==c || a==c {return cg_fail("Bearing fit needs three different occurrences");}
    let center=m_take(24);cm_motion_read_vec3(j_get(rule,"centerMm"),center);
    let width=cg_number(j_get(rule,"widthMm"));let k=cm_axial_coord(rule);
    let shaft=cg_at(bodies,a);let race=cg_at(bodies,b);let housing=cg_at(bodies,c);
    let ok=1;
    if cg_abs(load64(race+64+k)+width/2-load64(center+k))>200
        || cg_abs(load64(race+88+k)-width/2-load64(center+k))>200 {
        let o=cm_mrc_add_issue(issues,"error","bearing_land","Bearing width or axial centre mismatch","",load64(race+8),"");
        cg_j_text(o,"checkId",j_string(rule,"id"));cg_j_text(o,"dimension","widthMm");ok=0;
    }
    if !cm_fit_land(result,issues,rule,shaft,center,k,width,"shaftMm",0) {ok=0;}
    if !cm_fit_land(result,issues,rule,race,center,k,width,"boreMm",1) {ok=0;}
    if !cm_fit_land(result,issues,rule,race,center,k,width,"outsideMm",0) {ok=0;}
    if !cm_fit_land(result,issues,rule,housing,center,k,width,"housingMm",1) {ok=0;}
    if !cm_fit_clearance(rule,result,issues,"boreMm","shaftMm","innerClearanceMm") {ok=0;}
    if !cm_fit_clearance(rule,result,issues,"housingMm","outsideMm","outerClearanceMm") {ok=0;}
    let p=pc_first(j_get(rule,"stops"));
    if p {
        let stops=j_array();j_add(result,"stops",stops);
        while p {
            let idx=cm_access_named(data,bodies,j_string(p,"part"));
            if idx<0 {return 0;}
            if idx==b {return cg_fail("Bearing cannot retain itself");}
            if !cm_fit_stop(rule,p,stops,issues,race,cg_at(bodies,idx),center,k,width) {ok=0;}
            p=load64(p+24);
        }
    }
    return ok;
}
