// A powered prismatic mate names installed hardware. Its normal coordinate
// is a signed distance along connector A's local Z, in millimetres.
fn cm_slide_range(pair,value) {
    if j_kind(pair)!=3 || cg_j_count(pair)!=2 {return 0;}
    let lo=cg_number(pc_first(pair));let hi=cg_number(load64(pc_first(pair)+24));
    return !cg_error && lo<hi && lo<=value && value<=hi;
}

fn cm_slide_accepts(mate,control_id,value) {
    let drive=j_get(mate,"electricDrive");
    if !m_eq(j_string(mate,"type"),"prismatic") || !drive || j_value(j_get(mate,"locked"))
        || j_value(j_get(mate,"suppressed")) {return cg_fail("Expected an unlocked electric slider");}
    if !m_len(control_id) || !m_eq(control_id,j_string(drive,"controlId")) {
        return cg_fail("Wrong control for electric slider");
    }
    if !cm_slide_range(j_get(mate,"limits"),value) {return cg_fail("Outside slider stops");}
    if !cm_slide_range(j_get(drive,"commandRangeMm"),value) {return cg_fail("Outside motor command range");}
    return 1;
}

fn cm_slide_command(mate,control_id,value) {
    if !cm_slide_accepts(mate,control_id,value) {return 0;}
    cg_j_set(j_get(mate,"electricDrive"),"positionMm",cg_json_number(value));
    return 1;
}

// A hardware link has to come from the installed part's own BOM allocation.
// Free-text notes, mounting screws and unrelated route targets do not qualify.
fn cm_slide_link(items,from,to,number) {
    let use=pc_first(j_get(from,"bomUses"));
    while use {
        if m_eq(j_string(use,"method"),"part") && j_integer(use,"quantity")==1 {
            let item=pc_find(items,j_string(use,"itemId"));
            if j_integer(item,"quantity")>0 && m_len(j_string(from,"partId"))
                && m_eq(j_string(item,"part_id"),j_string(from,"partId"))
                && (!number || m_eq(j_string(item,"part_number"),number)) {
                let t=pc_first(j_get(use,"targets"));
                while t {
                    if j_kind(t)==2 && m_eq(j_value(t),j_string(to,"id")) {return 1;}
                    t=load64(t+24);
                }
            }
        }
        use=load64(use+24);
    }
    return 0;
}

// Verify the actual drive binding for interactive commands and acceptance
// checks. The first loom reaches both switch and motor. Each following hop
// must be evidenced by a link in at least one direction, up to the supply.
fn cm_slide_hardware(project,data,mate,number) {
    let drive=j_get(mate,"electricDrive");let rows=j_get(data,"instances");
    let target=pc_find(rows,j_string(j_get(mate,"b"),"instanceId"));
    let motor=pc_find(rows,j_string(drive,"motorId"));
    let control=pc_find(rows,j_string(drive,"controlId"));
    if !motor || !control || !target || target==motor || target==control || motor==control
        || j_value(j_get(target,"fixed")) || j_value(j_get(target,"suppressed"))
        || j_value(j_get(motor,"suppressed")) || j_value(j_get(control,"suppressed")) {
        return cg_fail("Expected a moving target, an installed motor and a separate control");
    }
    let items=j_get(j_get(project,"bom"),"items");
    if !cm_slide_link(items,motor,target,number) {return cg_fail("Motor BOM part must drive this target");}
    if !cm_slide_link(items,control,motor,0) {return cg_fail("Control must be connected to this motor");}
    let path=j_get(drive,"powerPath");
    if !cm_req_names(path) || cg_j_count(path)<2 {return cg_fail("Missing harness or power source");}
    let p=pc_first(path);let last=0;
    while p {
        let inst=pc_find(rows,j_value(p));
        if !inst || inst==target || inst==motor || inst==control || j_value(j_get(inst,"suppressed")) {
            return cg_fail(m_cat("Invalid power path instance ",j_value(p)));
        }
        if !last {
            if !cm_slide_link(items,inst,motor,0) || !cm_slide_link(items,inst,control,0) {
                return cg_fail("The harness must reach both motor and control");
            }
        }else if !cm_slide_link(items,last,inst,0) && !cm_slide_link(items,inst,last,0) {
            return cg_fail(m_cat("Disconnected power path at ",j_string(inst,"name")));
        }
        last=inst;p=load64(p+24);
    }
    return 1;
}

// --- Schema lookups & clip interpolation ---
fn cm_motion_animations(data) {
    let anims=j_get(data,"animations");
    if anims && j_kind(anims)==3 {return anims;}
    return 0;
}

fn cm_motion_find_clip(data,wanted) {
    let anims=cm_motion_animations(data);
    if !anims {return 0;}
    if !wanted || !m_len(wanted) {return pc_first(anims);}
    let c=pc_first(anims);
    while c {
        if m_eq(j_string(c,"id"),wanted) || m_eq(j_string(c,"name"),wanted) {return c;}
        c=load64(c+24);
    }
    return 0;
}

fn cm_motion_mate_limits(mate,out_pair) {
    let lim=j_get(mate,"limits");
    if !lim || j_kind(lim)!=3 || cg_j_count(lim)!=2 {return 0;}
    let p0=pc_first(lim);let p1=load64(p0+24);
    let a=cg_number(p0);let b=cg_number(p1);
    if cg_error {cg_error=0;return 0;}
    if b<a {let tmp=a;a=b;b=tmp;}
    store64(out_pair,a);store64(out_pair+8,b);
    return 1;
}

fn cm_motion_interp(v0,v1,num,den,smooth) {
    if den<=0 || num<=0 {return v0;}
    if num>=den {return v1;}
    let u=num*CM_PATH_ONE/den;
    if smooth {u=cm_path_ease(u,cg_v(0,CM_PATH_ONE,0));}
    return v0+cm_path_scalar(v1-v0,u);
}

fn cm_motion_num_ms(node,key) {
    let j=j_get(node,key);
    if !j {return 0;}
    if j_kind(j)==1 {return j_value(j);}
    let n=cg_number(j)/1000000;
    if cg_error {cg_error=0;return 0;}
    return n;
}

fn cm_motion_read_vec3(arr,out_v) {
    if !arr || j_kind(arr)!=3 || cg_j_count(arr)!=3 {return 0;}
    let p0=pc_first(arr);let p1=load64(p0+24);let p2=load64(p1+24);
    store64(out_v,cg_number(p0));store64(out_v+8,cg_number(p1));store64(out_v+16,cg_number(p2));
    if cg_error {cg_error=0;return 0;}
    return 1;
}

// Older clips store the same vectors as named CAD coordinates.
fn cm_motion_key_vector(value,out_v) {
    if j_kind(value)!=4 {return cm_motion_read_vec3(value,out_v);}
    store64(out_v,cg_number(j_get(value,"x")));
    store64(out_v+8,cg_number(j_get(value,"y")));
    store64(out_v+16,cg_number(j_get(value,"z")));
    if cg_error {cg_error=0;return 0;}
    return 1;
}

fn cm_motion_set_vec_obj(parent,key,vec) {
    let o=j_object();
    j_add(o,"x",cg_json_number(load64(vec)));
    j_add(o,"y",cg_json_number(load64(vec+8)));
    j_add(o,"z",cg_json_number(load64(vec+16)));
    cg_j_set(parent,key,o);
    return 1;
}

fn cm_motion_track_eval_pose(data,track,t_ms,enforce_limits) {
    let kfs=j_get(track,"keyframes");
    if !kfs || j_kind(kfs)!=3 || !pc_first(kfs) {return 1;}
    let mid=j_string(track,"mateId");
    let mate=pc_find(j_get(data,"mates"),mid);
    if !mate {
        let m=pc_first(j_get(data,"mates"));
        while m && !mate {if m_eq(j_string(m,"name"),mid) {mate=m;}m=load64(m+24);}
    }
    if !mate {return 1;}

    let k0=pc_first(kfs);let k1=k0;
    let t0=cm_motion_num_ms(k0,"t");
    if t_ms>t0 {
        let cur=k0;let done=0;
        while cur && !done {
            let tc=cm_motion_num_ms(cur,"t");
            if tc<=t_ms {k0=cur;t0=tc;k1=cur;cur=load64(cur+24);}
            else {k1=cur;done=1;}
        }
    }
    let t1=cm_motion_num_ms(k1,"t");
    let num=0;let den=0;
    if k0!=k1 && t1>t0 && t_ms>t0 {
        num=t_ms-t0;den=t1-t0;if num>den {num=den;}
    }
    let smooth=!m_eq(j_string(track,"easing"),"linear");

    if j_get(mate,"electricDrive") && (!j_get(k0,"distanceMm") || !j_get(k1,"distanceMm")) {
        return cg_fail("An electric slider keyframe needs distanceMm");
    }
    if j_get(k0,"distanceMm") {
        let a=cg_number(j_get(k0,"distanceMm"));let b=cg_number(j_get(k1,"distanceMm"));
        if cg_error {return 0;}
        let value=cm_motion_interp(a,b,num,den,smooth);
        let drive=j_get(mate,"electricDrive");
        return cm_slide_command(mate,j_string(drive,"controlId"),value);
    }
    if j_get(k0,"angle") {
        let a0=cg_number(j_get(k0,"angle"));let a1=a0;
        if j_get(k1,"angle") {a1=cg_number(j_get(k1,"angle"));}
        if cg_error {cg_error=0;return 1;}
        let val=cm_motion_interp(a0,a1,num,den,smooth);
        let lim=m_take(16);
        if enforce_limits && cm_motion_mate_limits(mate,lim) {
            val=cad_clamp_int(val,load64(lim),load64(lim+8));
        }
        let real_id=j_string(mate,"id");
        let servo=pc_mate_servo(data,real_id);
        if !servo {
            let drivers=j_get(data,"actuators");
            if !drivers {drivers=j_array();j_add(data,"actuators",drivers);}
            servo=j_object();
            cg_j_text(servo,"id",m_cat("servo-",m_int(pc_free_index(drivers,"servo-"))));
            cg_j_text(servo,"type","servo");cg_j_text(servo,"mateId",real_id);
            j_add(drivers,0,servo);
        }
        cg_j_set(servo,"homeDeg",cg_json_number(val));
        let rng=j_get(servo,"commandRange");
        if !rng {rng=j_object();j_add(servo,"commandRange",rng);}
        let lo=-180000000;let hi=180000000;
        if j_get(rng,"minDeg") {lo=cg_number(j_get(rng,"minDeg"));}
        if j_get(rng,"maxDeg") {hi=cg_number(j_get(rng,"maxDeg"));}
        if val<lo {lo=val;}if val>hi {hi=val;}
        cg_j_set(rng,"minDeg",cg_json_number(lo));cg_j_set(rng,"maxDeg",cg_json_number(hi));
        return 1;
    }
    if j_get(k0,"position") || j_get(k0,"rotation") {
        let ra=j_get(mate,"a");
        let cid=j_string(ra,"connectorId");let oid=j_string(ra,"instanceId");
        let conn=0;let c=pc_first(j_get(data,"connectors"));
        while c && !conn {
            if m_eq(j_string(c,"id"),cid) && m_eq(j_string(c,"instanceId"),oid) {conn=c;}
            c=load64(c+24);
        }
        if !conn {return 1;}
        let p0=m_take(24);let p1=m_take(24);let po=m_take(24);
        if j_get(k0,"position") && cm_motion_key_vector(j_get(k0,"position"),p0) {
            if j_get(k1,"position") && cm_motion_key_vector(j_get(k1,"position"),p1) {
                store64(po,cm_motion_interp(load64(p0),load64(p1),num,den,smooth));
                store64(po+8,cm_motion_interp(load64(p0+8),load64(p1+8),num,den,smooth));
                store64(po+16,cm_motion_interp(load64(p0+16),load64(p1+16),num,den,smooth));
            }else {m_copy(po,p0,24);}
            cm_motion_set_vec_obj(conn,"position",po);
        }
        let r0=m_take(24);let r1=m_take(24);let ro=m_take(24);
        if j_get(k0,"rotation") && cm_motion_key_vector(j_get(k0,"rotation"),r0) {
            if j_get(k1,"rotation") && cm_motion_key_vector(j_get(k1,"rotation"),r1) {
                store64(ro,cm_motion_interp(load64(r0),load64(r1),num,den,smooth));
                store64(ro+8,cm_motion_interp(load64(r0+8),load64(r1+8),num,den,smooth));
                store64(ro+16,cm_motion_interp(load64(r0+16),load64(r1+16),num,den,smooth));
            }else {m_copy(ro,r0,24);}
            cm_motion_set_vec_obj(conn,"rotation",ro);
        }
    }
    return 1;
}

fn cm_motion_eval_tracks(data,clip,t_ms,enforce_limits) {
    let tr=pc_first(j_get(clip,"tracks"));
    while tr {
        if !cm_motion_track_eval_pose(data,tr,t_ms,enforce_limits) {return 0;}
        tr=load64(tr+24);
    }
    return cm_couplings_solve_data(data,"");
}

// --- Collision sweep over entire clip ---
// A rigid transform leaves every triangle in its original leaf. Refit the
// leaf boxes from the transformed vertices, then merge up the same tree.
// Resorting the triangles at every adaptive probe is especially expensive
// for curved surfaces on rotating wheels.
fn cm_motion_refit(src,dst,idx,tris) {
    let node=dst+idx*64;let old=src+idx*64;
    let left=load64(old+48);let right=load64(old+56);
    store64(node+48,left);store64(node+56,right);
    let box=0;let other=0;let n=1;
    if left<0 {
        box=tris+right*144+72;other=box+144;n=-left-1;
    }else {
        box=cm_motion_refit(src,dst,left,tris);
        other=cm_motion_refit(src,dst,right,tris);
    }
    let minx=load64(box);let miny=load64(box+8);let minz=load64(box+16);
    let maxx=load64(box+24);let maxy=load64(box+32);let maxz=load64(box+40);
    while n>0 {
        if load64(other)<minx {minx=load64(other);}
        if load64(other+8)<miny {miny=load64(other+8);}
        if load64(other+16)<minz {minz=load64(other+16);}
        if load64(other+24)>maxx {maxx=load64(other+24);}
        if load64(other+32)>maxy {maxy=load64(other+32);}
        if load64(other+40)>maxz {maxz=load64(other+40);}
        n=n-1;other=other+144;
    }
    store64(node,minx);store64(node+8,miny);store64(node+16,minz);
    store64(node+24,maxx);store64(node+32,maxy);store64(node+40,maxz);
    return node;
}

fn cm_motion_transform_body(base_rec,p0,ps) {
    let tbuf0=load64(base_rec+16);
    let tbytes=load64(base_rec+24);
    let bbytes=load64(base_rec+40);
    let tcount=tbytes/144;
    if tcount<=0 {return 0;}
    let tbuf=alloc(tbytes);
    let bbuf=alloc(bbytes);
    if tbuf<=0 || bbuf<=0 {
        if tbuf>0 {syscall(11,tbuf,tbytes,0,0,0,0);}
        if bbuf>0 {syscall(11,bbuf,bbytes,0,0,0,0);}
        return 0;
    }
    let r00=(load64(ps)*load64(p0)+load64(ps+8)*load64(p0+8)+load64(ps+16)*load64(p0+16))/1000000;
    let r01=(load64(ps)*load64(p0+24)+load64(ps+8)*load64(p0+32)+load64(ps+16)*load64(p0+40))/1000000;
    let r02=(load64(ps)*load64(p0+48)+load64(ps+8)*load64(p0+56)+load64(ps+16)*load64(p0+64))/1000000;
    let r10=(load64(ps+24)*load64(p0)+load64(ps+32)*load64(p0+8)+load64(ps+40)*load64(p0+16))/1000000;
    let r11=(load64(ps+24)*load64(p0+24)+load64(ps+32)*load64(p0+32)+load64(ps+40)*load64(p0+40))/1000000;
    let r12=(load64(ps+24)*load64(p0+48)+load64(ps+32)*load64(p0+56)+load64(ps+40)*load64(p0+64))/1000000;
    let r20=(load64(ps+48)*load64(p0)+load64(ps+56)*load64(p0+8)+load64(ps+64)*load64(p0+16))/1000000;
    let r21=(load64(ps+48)*load64(p0+24)+load64(ps+56)*load64(p0+32)+load64(ps+64)*load64(p0+40))/1000000;
    let r22=(load64(ps+48)*load64(p0+48)+load64(ps+56)*load64(p0+56)+load64(ps+64)*load64(p0+64))/1000000;
    let t0x=load64(p0+72);let t0y=load64(p0+80);let t0z=load64(p0+88);
    let tsx=load64(ps+72);let tsy=load64(ps+80);let tsz=load64(ps+88);
    let pure_shift=r00==1000000 && r11==1000000 && r22==1000000
        && !r01 && !r02 && !r10 && !r12 && !r20 && !r21;
    let ti=0;
    if pure_shift {
        let sx=tsx-t0x;let sy=tsy-t0y;let sz=tsz-t0z;
        while ti<tcount {
            let src=tbuf0+ti*144;let dst=tbuf+ti*144;
            store64(dst,load64(src)+sx);store64(dst+8,load64(src+8)+sy);store64(dst+16,load64(src+16)+sz);
            store64(dst+24,load64(src+24)+sx);store64(dst+32,load64(src+32)+sy);store64(dst+40,load64(src+40)+sz);
            store64(dst+48,load64(src+48)+sx);store64(dst+56,load64(src+56)+sy);store64(dst+64,load64(src+64)+sz);
            store64(dst+72,load64(src+72)+sx);store64(dst+80,load64(src+80)+sy);store64(dst+88,load64(src+88)+sz);
            store64(dst+96,load64(src+96)+sx);store64(dst+104,load64(src+104)+sy);store64(dst+112,load64(src+112)+sz);
            store64(dst+120,load64(src+120));store64(dst+128,load64(src+128));store64(dst+136,load64(src+136));
            ti=ti+1;
        }
    }else {
        while ti<tcount {
            let src=tbuf0+ti*144;
            let dst=tbuf+ti*144;
            let dx=load64(src)-t0x;let dy=load64(src+8)-t0y;let dz=load64(src+16)-t0z;
            let ax=(r00*dx+r01*dy+r02*dz)/1000000+tsx;
            let ay=(r10*dx+r11*dy+r12*dz)/1000000+tsy;
            let az=(r20*dx+r21*dy+r22*dz)/1000000+tsz;
            dx=load64(src+24)-t0x;dy=load64(src+32)-t0y;dz=load64(src+40)-t0z;
            let bx=(r00*dx+r01*dy+r02*dz)/1000000+tsx;
            let by=(r10*dx+r11*dy+r12*dz)/1000000+tsy;
            let bz=(r20*dx+r21*dy+r22*dz)/1000000+tsz;
            dx=load64(src+48)-t0x;dy=load64(src+56)-t0y;dz=load64(src+64)-t0z;
            let cx=(r00*dx+r01*dy+r02*dz)/1000000+tsx;
            let cy=(r10*dx+r11*dy+r12*dz)/1000000+tsy;
            let cz=(r20*dx+r21*dy+r22*dz)/1000000+tsz;
            store64(dst,ax);store64(dst+8,ay);store64(dst+16,az);
            store64(dst+24,bx);store64(dst+32,by);store64(dst+40,bz);
            store64(dst+48,cx);store64(dst+56,cy);store64(dst+64,cz);
            let minx=ax;if bx<minx {minx=bx;}if cx<minx {minx=cx;}
            let miny=ay;if by<miny {miny=by;}if cy<miny {miny=cy;}
            let minz=az;if bz<minz {minz=bz;}if cz<minz {minz=cz;}
            let maxx=ax;if bx>maxx {maxx=bx;}if cx>maxx {maxx=cx;}
            let maxy=ay;if by>maxy {maxy=by;}if cy>maxy {maxy=cy;}
            let maxz=az;if bz>maxz {maxz=bz;}if cz>maxz {maxz=cz;}
            store64(dst+72,minx);store64(dst+80,miny);store64(dst+88,minz);
            store64(dst+96,maxx);store64(dst+104,maxy);store64(dst+112,maxz);
            let nx0=load64(src+120);let ny0=load64(src+128);let nz0=load64(src+136);
            store64(dst+120,(r00*nx0+r01*ny0+r02*nz0)/1000000);
            store64(dst+128,(r10*nx0+r11*ny0+r12*nz0)/1000000);
            store64(dst+136,(r20*nx0+r21*ny0+r22*nz0)/1000000);
            ti=ti+1;
        }
    }
    let root=load64(base_rec+48);
    let bounds=cm_motion_refit(load64(base_rec+32),bbuf,root,tbuf);
    let rec=m_take(128);
    store64(rec,load64(base_rec));store64(rec+8,load64(base_rec+8));
    store64(rec+16,tbuf);store64(rec+24,tbytes);
    store64(rec+32,bbuf);store64(rec+40,bbytes);
    store64(rec+48,root);store64(rec+56,load64(base_rec+56));
    m_copy(rec+64,bounds,48);
    let comp_count=load64(base_rec+112);let comp_pts0=load64(base_rec+120);
    if comp_count>0 && comp_pts0 {
        let comp_pts=m_take(comp_count*24);let ci=0;
        if pure_shift {
            let sx=tsx-t0x;let sy=tsy-t0y;let sz=tsz-t0z;
            while ci<comp_count {
                let sp=comp_pts0+ci*24;let dp=comp_pts+ci*24;
                store64(dp,load64(sp)+sx);store64(dp+8,load64(sp+8)+sy);store64(dp+16,load64(sp+16)+sz);
                ci=ci+1;
            }
        }else {
            while ci<comp_count {
                let sp=comp_pts0+ci*24;let dp=comp_pts+ci*24;
                let dx=load64(sp)-t0x;let dy=load64(sp+8)-t0y;let dz=load64(sp+16)-t0z;
                store64(dp,(r00*dx+r01*dy+r02*dz)/1000000+tsx);
                store64(dp+8,(r10*dx+r11*dy+r12*dz)/1000000+tsy);
                store64(dp+16,(r20*dx+r21*dy+r22*dz)/1000000+tsz);
                ci=ci+1;
            }
        }
        store64(rec+112,comp_count);store64(rec+120,comp_pts);
    }else {store64(rec+112,0);store64(rec+120,0);}
    return rec;
}

// Keep the timeline at the requested resolution. Fold extra keyframes
// and between-sample defects into the nearest bucket with their actual time.
fn cm_motion_bucket(trace,ms) {
    let count=load64(trace);let duration=load64(trace+8);
    let index=cad_clamp_int((ms*(count-1)+duration/2)/duration,0,count-1);
    return load64(trace+16)+index*32;
}

fn cm_motion_trace(trace,at,stats,hits,issues) {
    let bucket=cm_motion_bucket(trace,at);
    if load64(stats)<load64(bucket) {store64(bucket,load64(stats));store64(bucket+24,at);}
    if load64(stats+8)>load64(bucket+8) {store64(bucket+8,load64(stats+8));}
    let hit=pc_first(hits);
    while hit {
        let ms=at;
        if j_get(hit,"ms") {ms=(cg_number_bounded(j_get(hit,"ms"),2147483647)+500000)/1000000;}
        cg_j_int(hit,"tMs",ms);
        let b=cm_motion_bucket(trace,ms);
        store64(b,0);if !load64(b+8) {store64(b+8,1);}store64(b+24,ms);
        hit=load64(hit+24);
    }
    let issue=pc_first(issues);
    while issue {
        let ms=at;
        if j_get(issue,"ms") {ms=(cg_number_bounded(j_get(issue,"ms"),2147483647)+500000)/1000000;}
        let b=cm_motion_bucket(trace,ms);
        if j_get(issue,"gapMm") {
            let gap=cg_number_bounded(j_get(issue,"gapMm"),1000000);
            if gap<load64(b) {store64(b,gap);store64(b+24,ms);}
        }
        store64(b+16,1);
        issue=load64(issue+24);
    }
    return 0;
}

fn cm_motion_pose_eq(pa,pb) {
    if !pa || !pb {return 0;}
    let k=0;
    while k<12 {
        if load64(pa+k*8)!=load64(pb+k*8) {return 0;}
        k=k+1;
    }
    return 1;
}

// A clip can drive one branch while unrelated free joints stay at rest.
// Propagate only fixed and driven links from ground. A passive branch can
// retain its already solved poses only if neither connector was edited,
// each grounded endpoint is exactly stationary and nothing in the branch
// is driven. All other cases need the full free-mate solve.
fn cm_sweep_parked(data,initial,edited) {
    if !initial || !cg_count(initial) || cg_error {return 0;}
    // Most clips completely prescribe the assembly, including nominally
    // passive hinges. Leave that common case on the regular solver.
    let mate=pc_first(j_get(data,"mates"));let passive=0;
    while mate && !passive {
        let kind=j_string(mate,"type");
        if !m_eq(kind,"fasten") && !(m_eq(kind,"revolute") && pc_mate_servo(data,j_string(mate,"id")))
            && !(m_eq(kind,"prismatic") && j_get(mate,"electricDrive")) {passive=1;}
        mate=load64(mate+24);
    }
    if !passive {return 0;}
    let rows=cg_array();let world=pc_instance_row(0);store64(world+24,load64(world+16));
    let i=0;
    while i<cg_count(initial) {
        let start=cg_at(initial,i);
        if !load64(start+24) || !pc_unscaled(start) {return 0;}
        let row=pc_instance_row(load64(start+8));
        if !cg_push(rows,row) {return 0;}
        i=i+1;
    }
    let links=pc_assembly_links(data,rows,world);if cg_error {return 0;}
    let rigid=cg_array();i=0;
    while i<cg_count(links) {
        let link=cg_at(links,i);
        if load64(link+32)<=PC_SERVO && !cg_push(rigid,link) {return 0;}
        i=i+1;
    }
    if cg_count(rigid)==cg_count(links) {return 0;}
    if !pc_propagate(rigid,1) || !load64(cg_at(rows,0)+24) || !pc_propagate(rigid,0) {return 0;}
    i=0;
    while i<cg_count(links) {
        let link=cg_at(links,i);let mode=load64(link+32);
        if mode>PC_SERVO || !load64(load64(link)+24) {
            if mode==PC_SERVO {return 0;}
            let end=0;
            while end<16 {
                if edited && j_get(edited,j_string(load64(link+40+end),"id")) {return 0;}
                let row=load64(link+end);
                if row!=world && load64(row+24) {
                    let start=ca_find(initial,load64(row));
                    if !start || !cm_motion_pose_eq(load64(start+24),load64(row+24)) {return 0;}
                }
                end=end+8;
            }
        }
        i=i+1;
    }
    i=0;
    while i<cg_count(rows) {
        let row=cg_at(rows,i);
        if !load64(row+24) {store64(row+24,load64(cg_at(initial,i)+24));}
        i=i+1;
    }
    // A speculative forward pass cannot rule out a solution that needs
    // the free-mate solver. Let it resolve or reject any such conflict.
    if !pc_check_links(rigid,0) {
        if m_eq(cg_error,"Conflicting assembly mates") {cg_error=0;}
        return 0;
    }
    return rows;
}
