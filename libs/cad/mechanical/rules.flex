fn cm_mrc_fmt_mm(nm) {
    return cm_mrc_fmt_value(nm," mm");
}

fn cm_mrc_fmt_value(value,suffix) {
    let neg=0;let v=value;
    if v<0 {neg=1;v=-v;}
    let ip=v/1000000;
    let rem=v-ip*1000000;
    let hd=(rem+5000)/10000;
    if hd>=100 {ip=ip+1;hd=hd-100;}
    let b=m_buffer();
    if neg {m_text(b,"-");}
    m_text(b,m_int(ip));
    m_text(b,".");
    if hd<10 {m_text(b,"0");}
    m_text(b,m_int(hd));
    m_text(b,suffix);
    return m_data(b);
}

fn cm_mrc_mechanical(project) {
    if !project || cad_project_is_studio(project) {return 0;}
    let mech=j_get(project,"mechanical");
    if mech && j_kind(mech)==4 {return mech;}
    return 0;
}

fn cm_mrc_default_rules() {
    let r=j_object();
    j_add(r,"minClearanceMm",cg_json_number(200000));
    j_add(r,"toleranceMm",j_number(0));
    j_add(r,"seatingToleranceMm",cg_json_number(500000));
    j_add(r,"alignmentToleranceMm",cg_json_number(350000));
    j_add(r,"minWallMm",cg_json_number(800000));
    j_add(r,"checkSupport",j_new(5,1));
    j_add(r,"checkPhysicalContact",j_new(5,1));
    j_add(r,"maxContactGapMm",cg_json_number(2000000));
    j_add(r,"checkBom",j_new(5,1));
    j_add(r,"checkRevoluteJoints",j_new(5,0));
    j_add(r,"checkPrismaticJoints",j_new(5,0));
    j_add(r,"requirePhysicalConnections",j_new(5,0));
    j_add(r,"checkCables",j_new(5,0));
    j_add(r,"minCableBendRadiusMm",cg_json_number(6000000));
    return r;
}

fn cm_mrc_rules(project) {
    let mech=cm_mrc_mechanical(project);
    if mech && j_get(mech,"rules") && j_kind(j_get(mech,"rules"))==4 {return j_get(mech,"rules");}
    return cm_mrc_default_rules();
}

fn cm_mrc_rule_nm(rules,key,def_nm) {
    if !rules {return def_nm;}
    let v=j_get(rules,key);
    if !v {return def_nm;}
    let n=cg_number(v);
    if cg_error || n<=0 {cg_error=0;return def_nm;}
    return n;
}

fn cm_mrc_rule_bool(rules,key,def_val) {
    if !rules {return def_val;}
    let v=j_get(rules,key);
    if !v {return def_val;}
    return j_value(v)!=0;
}

fn cm_mrc_find_asm(doc,wanted) {
    if !doc {return 0;}
    if wanted && m_len(wanted) {
        let found=cm_find_item_by_id_or_name(j_get(doc,"items"),wanted);
        if found && m_eq(j_string(found,"type"),"assembly") {return found;}
        return 0;
    }
    let active=cad_project_item(doc);
    if active && m_eq(j_string(active,"type"),"assembly") {return active;}
    let row=pc_first(j_get(doc,"items"));
    while row {
        if m_eq(j_string(row,"type"),"assembly") {return row;}
        row=load64(row+24);
    }
    return 0;
}

fn cm_mrc_find_iface(mech,part_id,wanted) {
    if !mech || !wanted || !m_len(wanted) {return 0;}
    let row=pc_first(j_get(mech,"interfaces"));
    while row {
        if (!m_len(part_id) || m_eq(j_string(row,"partId"),part_id))
            && (m_eq(j_string(row,"id"),wanted) || m_eq(j_string(row,"name"),wanted)) {return row;}
        row=load64(row+24);
    }
    return 0;
}

fn cm_mrc_find_joint_type(mech,wanted) {
    if !mech || !wanted || !m_len(wanted) {return 0;}
    let row=pc_first(j_get(mech,"jointTypes"));
    while row {
        if m_eq(j_string(row,"id"),wanted) || m_eq(j_string(row,"name"),wanted) {return row;}
        row=load64(row+24);
    }
    return 0;
}

fn cm_mrc_clone_bom_hw(jhw) {
    let out=j_array();
    if !jhw || j_kind(jhw)!=3 {return out;}
    let row=pc_first(jhw);
    while row {
        if j_kind(row)==4 {
            let mat=j_string(row,"match");
            if m_len(mat) {
                let qty=j_integer(row,"qty");if qty<=0 {qty=1;}
                let o=j_object();
                cg_j_text(o,"match",mat);
                cg_j_int(o,"qty",qty);
                j_add(out,0,o);
            }
        }
        row=load64(row+24);
    }
    return out;
}

fn cm_mrc_norm_dir(vx,vy,vz) {
    let sx=vx/1000;let sy=vy/1000;let sz=vz/1000;
    let d=cg_sqrt(sx*sx+sy*sy+sz*sz);
    if d<=0 {return 0;}
    return cg_v(sx*1000000/d,sy*1000000/d,sz*1000000/d);
}

fn cm_mrc_cross_1e6(ax,ay,az,bx,by,bz) {
    let cx=(ay*bz-az*by)/1000000;
    let cy=(az*bx-ax*bz)/1000000;
    let cz=(ax*by-ay*bx)/1000000;
    return cm_mrc_norm_dir(cx*1000,cy*1000,cz*1000);
}

fn cm_mrc_ortho_uaxis(nx,ny,nz) {
    let rx=1000000;let ry=0;let rz=0;
    if cg_abs(nx)>900000 {rx=0;ry=1000000;rz=0;}
    let u=cm_mrc_cross_1e6(rx,ry,rz,nx,ny,nz);
    if !u {u=cg_v(1000000,0,0);}
    return u;
}

fn cm_mrc_parse_vec_any(val,defx,defy,defz) {
    if !val {return cg_v(defx,defy,defz);}
    if j_kind(val)==3 {return cm_vec3(val);}
    if j_kind(val)==4 {
        let x=cg_number(j_get(val,"x"));let y=cg_number(j_get(val,"y"));let z=cg_number(j_get(val,"z"));
        if cg_error {return 0;}
        return cg_v(x,y,z);
    }
    cg_fail("Expected [x, y, z] vector");return 0;
}

// --- BVH Body Builder for Exact Mesh Interference & Point-in-Solid Probing ---
fn cm_mrc_uf_find(par,x) {
    let r=x;
    while load64(par+r*8)!=r {r=load64(par+r*8);}
    while load64(par+x*8)!=r {let nxt=load64(par+x*8);store64(par+x*8,r);x=nxt;}
    return r;
}

fn cm_mrc_build_bodies(doc,mesh) {
    if !mesh || j_get(mesh,"error") {return 0;}
    let item=cad_project_item(doc);
    cm_assembly_report_begin(item);
    let jverts=j_get(mesh,"vertices");
    let vcount=cg_j_count(jverts);
    if vcount<=0 {return 0;}
    let vbuf=alloc(vcount*24);
    if vbuf<=0 {return 0;}
    let uf_par=alloc(vcount*8);
    let uf_stamp=alloc(vcount*8);
    let comp_rep=alloc(vcount*8);
    if uf_par<=0 || uf_stamp<=0 || comp_rep<=0 {
        if uf_par>0 {syscall(11,uf_par,vcount*8,0,0,0,0);}
        if uf_stamp>0 {syscall(11,uf_stamp,vcount*8,0,0,0,0);}
        if comp_rep>0 {syscall(11,comp_rep,vcount*8,0,0,0,0);}
        uf_par=0;uf_stamp=0;comp_rep=0;
    }else {cad_clear_bytes(uf_stamp,vcount*8);}
    let cur_stamp=0;
    let roots=m_take(65*8);
    let vi=0;let vp=pc_first(jverts);
    while vp && vi<vcount {
        let c0=pc_first(vp);let c1=load64(c0+24);let c2=load64(c1+24);
        store64(vbuf+vi*24,cg_number(c0));
        store64(vbuf+vi*24+8,cg_number(c1));
        store64(vbuf+vi*24+16,cg_number(c2));
        vi=vi+1;vp=load64(vp+24);
    }

    let instances=0;
    if item && m_eq(j_string(item,"type"),"assembly") {instances=j_get(j_get(item,"data"),"instances");}

    let bodies=cg_array();
    let part=pc_first(j_get(mesh,"parts"));
    while part && !cg_error {
        let id=j_string(part,"id");
        let nm=j_string(part,"name");if !m_len(nm) {nm=id;}
        let col_on=1;
        if instances {
            let inst=pc_find(instances,id);
            if inst && !cm_instance_collision_enabled(inst) {col_on=0;}
        }
        let jtris=j_get(part,"triangles");
        let tcount=cg_j_count(jtris)/3;
        if tcount>0 {
            let tbytes=tcount*144;let tbuf=alloc(tbytes);
            let bbytes=tcount*2*64;let bbuf=alloc(bbytes);
            if tbuf>0 && bbuf>0 {
                cur_stamp=cur_stamp+1;
                let tri_v0=0;
                if uf_par>0 {tri_v0=alloc(tcount*8);}
                let ti=0;let tp=pc_first(jtris);
                let minx=0;let miny=0;let minz=0;let maxx=0;let maxy=0;let maxz=0;let any=0;
                while ti<tcount && tp {
                    let i0=j_value(tp);tp=load64(tp+24);
                    let i1=j_value(tp);tp=load64(tp+24);
                    let i2=j_value(tp);tp=load64(tp+24);
                    let dst=tbuf+ti*144;
                    let p0=vbuf+i0*24;let p1=vbuf+i1*24;let p2=vbuf+i2*24;
                    cm_col_store_tri(dst,load64(p0),load64(p0+8),load64(p0+16),
                        load64(p1),load64(p1+8),load64(p1+16),
                        load64(p2),load64(p2+8),load64(p2+16));
                    if tri_v0>0 {
                        store64(tri_v0+ti*8,i0);
                        if i0>=0 && i0<vcount && i1>=0 && i1<vcount && i2>=0 && i2<vcount {
                            if load64(uf_stamp+i0*8)!=cur_stamp {store64(uf_stamp+i0*8,cur_stamp);store64(uf_par+i0*8,i0);store64(comp_rep+i0*8,-1);}
                            if load64(uf_stamp+i1*8)!=cur_stamp {store64(uf_stamp+i1*8,cur_stamp);store64(uf_par+i1*8,i1);store64(comp_rep+i1*8,-1);}
                            if load64(uf_stamp+i2*8)!=cur_stamp {store64(uf_stamp+i2*8,cur_stamp);store64(uf_par+i2*8,i2);store64(comp_rep+i2*8,-1);}
                            let r0=cm_mrc_uf_find(uf_par,i0);
                            let r1=cm_mrc_uf_find(uf_par,i1);
                            if r0!=r1 {store64(uf_par+r1*8,r0);}
                            let r2=cm_mrc_uf_find(uf_par,i2);
                            if r0!=r2 {store64(uf_par+r2*8,r0);}
                        }
                    }
                    if !any {
                        minx=load64(dst+72);miny=load64(dst+80);minz=load64(dst+88);
                        maxx=load64(dst+96);maxy=load64(dst+104);maxz=load64(dst+112);any=1;
                    }else {
                        if load64(dst+72)<minx {minx=load64(dst+72);}
                        if load64(dst+80)<miny {miny=load64(dst+80);}
                        if load64(dst+88)<minz {minz=load64(dst+88);}
                        if load64(dst+96)>maxx {maxx=load64(dst+96);}
                        if load64(dst+104)>maxy {maxy=load64(dst+104);}
                        if load64(dst+112)>maxz {maxz=load64(dst+112);}
                    }
                    ti=ti+1;
                }
                let comp_count=0;let comp_pts=0;
                if tri_v0>0 && uf_par>0 {
                    let tj=0;let valid_comp=1;
                    while tj<ti {
                        let rv=load64(tri_v0+tj*8);
                        if rv>=0 && rv<vcount {
                            let r=cm_mrc_uf_find(uf_par,rv);
                            let prev=load64(comp_rep+r*8);
                            if prev<0 {
                                if comp_count<64 {store64(roots+comp_count*8,r);}
                                comp_count=comp_count+1;
                                store64(comp_rep+r*8,tj);
                            }else {
                                let pt=tbuf+prev*144;
                                if !load64(pt+120) && !load64(pt+128) && !load64(pt+136) {
                                    let ct=tbuf+tj*144;
                                    if load64(ct+120) || load64(ct+128) || load64(ct+136) {
                                        store64(comp_rep+r*8,tj);
                                    }
                                }
                            }
                        }else {valid_comp=0;}
                        tj=tj+1;
                    }
                    if valid_comp && comp_count>=1 && comp_count<=64 {
                        comp_pts=m_take(comp_count*24);
                        let c=0;let nudge=2000;
                        while c<comp_count {
                            let tr=tbuf+load64(comp_rep+load64(roots+c*8)*8)*144;
                            let px=(load64(tr)+load64(tr+24)+load64(tr+48))/3-load64(tr+120)*nudge/1000000000;
                            let py=(load64(tr+8)+load64(tr+32)+load64(tr+56))/3-load64(tr+128)*nudge/1000000000;
                            let pz=(load64(tr+16)+load64(tr+40)+load64(tr+64))/3-load64(tr+136)*nudge/1000000000;
                            store64(comp_pts+c*24,px);
                            store64(comp_pts+c*24+8,py);
                            store64(comp_pts+c*24+16,pz);
                            c=c+1;
                        }
                    }else {comp_count=0;comp_pts=0;}
                }
                if tri_v0>0 {syscall(11,tri_v0,tcount*8,0,0,0,0);}
                let next_node=m_take(8);store64(next_node,0);
                let root=cm_col_bvh_build(tbuf,0,ti,bbuf,next_node,0);
                let rec=m_take(128);
                store64(rec,id);store64(rec+8,nm);
                store64(rec+16,tbuf);store64(rec+24,tbytes);
                store64(rec+32,bbuf);store64(rec+40,bbytes);
                store64(rec+48,root);store64(rec+56,col_on);
                store64(rec+64,minx);store64(rec+72,miny);store64(rec+80,minz);
                store64(rec+88,maxx);store64(rec+96,maxy);store64(rec+104,maxz);
                store64(rec+112,comp_count);store64(rec+120,comp_pts);
                if !cg_push(bodies,rec) {
                    // This record never became owned by the body list.
                    syscall(11,tbuf,tbytes,0,0,0,0);
                    syscall(11,bbuf,bbytes,0,0,0,0);
                }
            }else {
                if tbuf>0 {syscall(11,tbuf,tbytes,0,0,0,0);}
                if bbuf>0 {syscall(11,bbuf,bbytes,0,0,0,0);}
                cg_fail("Cannot allocate the mechanical check geometry");
            }
        }
        part=load64(part+24);
    }
    if uf_par>0 {syscall(11,uf_par,vcount*8,0,0,0,0);}
    if uf_stamp>0 {syscall(11,uf_stamp,vcount*8,0,0,0,0);}
    if comp_rep>0 {syscall(11,comp_rep,vcount*8,0,0,0,0);}
    syscall(11,vbuf,vcount*24,0,0,0,0);
    if cg_error {cm_mrc_free_bodies(bodies);return 0;}
    return bodies;
}

fn cm_mrc_free_bodies(bodies) {
    if !bodies {return 0;}
    let i=0;let n=cg_count(bodies);
    while i<n {
        let rec=cg_at(bodies,i);
        let tb=load64(rec+16);let tsz=load64(rec+24);
        let bb=load64(rec+32);let bsz=load64(rec+40);
        if tb>0 {syscall(11,tb,tsz,0,0,0,0);}
        if bb>0 {syscall(11,bb,bsz,0,0,0,0);}
        i=i+1;
    }
    return 1;
}

fn cm_mrc_point_in_body(body,px,py,pz) {
    if !body {return 0;}
    if px<load64(body+64) || px>load64(body+88)
        || py<load64(body+72) || py>load64(body+96)
        || pz<load64(body+80) || pz>load64(body+104) {
        return 0;
    }
    return cm_col_point_inside(px,py,pz,load64(body+16),load64(body+32),load64(body+48),0,0,0);
}

fn cm_mrc_world_pt(pose,lx,ly,lz) {
    if !pose {return cg_v(lx,ly,lz);}
    let wx=(load64(pose)*lx+load64(pose+8)*ly+load64(pose+16)*lz)/1000000+load64(pose+72);
    let wy=(load64(pose+24)*lx+load64(pose+32)*ly+load64(pose+40)*lz)/1000000+load64(pose+80);
    let wz=(load64(pose+48)*lx+load64(pose+56)*ly+load64(pose+64)*lz)/1000000+load64(pose+88);
    return cg_v(wx,wy,wz);
}

fn cm_mrc_world_dir(pose,dx,dy,dz) {
    if !pose {return cg_v(dx,dy,dz);}
    let wx=(load64(pose)*dx+load64(pose+8)*dy+load64(pose+16)*dz)/1000000;
    let wy=(load64(pose+24)*dx+load64(pose+32)*dy+load64(pose+40)*dz)/1000000;
    let wz=(load64(pose+48)*dx+load64(pose+56)*dy+load64(pose+64)*dz)/1000000;
    return cg_v(wx,wy,wz);
}

fn cm_mrc_pose_for(poses,inst_id) {
    if !poses {return 0;}
    let row=ca_find(poses,inst_id);
    if !row {return 0;}
    return load64(row+24);
}

fn cm_mrc_add_issue(issues,sev,code,msg,conn_name,inst_a,inst_b) {
    let o=j_object();
    cg_j_text(o,"severity",sev);
    cg_j_text(o,"code",code);
    cg_j_text(o,"message",msg);
    if m_len(conn_name) {cg_j_text(o,"connection",conn_name);}
    if m_len(inst_a) {cg_j_text(o,"instanceA",inst_a);}
    if m_len(inst_b) {cg_j_text(o,"instanceB",inst_b);}
    j_add(issues,0,o);
    return o;
}

fn cm_mrc_pair_allow_overlap(mech,asm_id,id_a,id_b) {
    if !mech {return 0;}
    let c=pc_first(j_get(mech,"connections"));
    while c {
        if !m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id) {
            if j_value(j_get(c,"allowOverlap")) {
                let ia=j_string(j_get(c,"a"),"instanceId");
                let ib=j_string(j_get(c,"b"),"instanceId");
                if (m_eq(ia,id_a) && m_eq(ib,id_b)) || (m_eq(ia,id_b) && m_eq(ib,id_a)) {return 1;}
            }
        }
        c=load64(c+24);
    }
    return 0;
}

fn cm_mrc_dist_nm(p1,p2) {
    let dx=f64_div(f64_from_i64(load64(p2)-load64(p1)),f64_from_i64(1000000));
    let dy=f64_div(f64_from_i64(load64(p2+8)-load64(p1+8)),f64_from_i64(1000000));
    let dz=f64_div(f64_from_i64(load64(p2+16)-load64(p1+16)),f64_from_i64(1000000));
    let d_mm=f64_sqrt(f64_add(f64_mul(dx,dx),f64_add(f64_mul(dy,dy),f64_mul(dz,dz))));
    return f64_to_i64_round(f64_mul(d_mm,f64_from_i64(1000000)));
}

fn cm_mrc_pt_near_aabb(pt,body,tol_nm) {
    let px=load64(pt);let py=load64(pt+8);let pz=load64(pt+16);
    if px<load64(body+64)-tol_nm || px>load64(body+88)+tol_nm {return 0;}
    if py<load64(body+72)-tol_nm || py>load64(body+96)+tol_nm {return 0;}
    if pz<load64(body+80)-tol_nm || pz>load64(body+104)+tol_nm {return 0;}
    return 1;
}

fn cm_mrc_cable_exempts_body(mech,asm_id,inst_id,iface_name,body_id) {
    if !mech || !m_len(body_id) {return 0;}
    let c=pc_first(j_get(mech,"connections"));
    while c {
        if (!m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id)) && m_eq(j_string(c,"kind"),"cable") {
            let ea=j_get(c,"a");let eb=j_get(c,"b");
            let match_a=m_eq(j_string(ea,"instanceId"),inst_id) && m_eq(j_string(ea,"interface"),iface_name);
            let match_b=m_eq(j_string(eb,"instanceId"),inst_id) && m_eq(j_string(eb,"interface"),iface_name);
            if match_a || match_b {
                if m_eq(body_id,j_string(c,"cableInstanceId")) {return 1;}
                if m_eq(body_id,j_string(c,"plugInstanceAId")) {return 1;}
                if m_eq(body_id,j_string(c,"plugInstanceBId")) {return 1;}
            }
        }
        c=load64(c+24);
    }
    return 0;
}

fn cm_mrc_tube_tri(dst,a,b,c) {
    cm_col_store_tri(dst,load64(a),load64(a+8),load64(a+16),
        load64(b),load64(b+8),load64(b+16),load64(c),load64(c+8),load64(c+16));
    return dst+144;
}

// The mesh containment test counts ray crossings. Independent open sleeves
// leak rays at bends. Share one ring at each station and close both ends of
// each contiguous arc (including the separately checked connector stubs).
fn cm_mrc_tube_mesh(tbuf,pts,act,nseg,radius,sides) {
    let mil=f64_from_i64(1000000);
    let points=m_take((nseg+1)*8);
    store64(points,pts+load64(act)*24);
    let count=1;let i=0;
    while i<nseg {
        let p=pts+(load64(act+i*8)+1)*24;
        let length=cm_cables_dist_f3(load64(points+(count-1)*8),p);
        if f64_to_i64_round(f64_mul(length,mil))>0 {
            store64(points+count*8,p);count=count+1;
        }
        i=i+1;
    }
    if count<2 {return 0;}

    let ca=m_take(sides*8);let sa=m_take(sides*8);
    cm_cables_trig_tab(sides,ca,sa);
    let ring=m_take(sides*24);let prev=m_take(sides*24);
    let dir=m_take(24);let u=m_take(24);let v=m_take(24);
    let dst=tbuf;
    let r=f64_div(f64_from_i64(radius),mil);
    i=0;
    while i<count {
        let p=load64(points+i*8);
        let a=p;let b=p;
        if i>0 {a=load64(points+(i-1)*8);}
        if i+1<count {b=load64(points+(i+1)*8);}
        let j=0;
        while j<24 {store64(dir+j,f64_sub(load64(b+j),load64(a+j)));j=j+8;}
        if !cm_cables_norm_f3(dir) {
            // Complete reversal at a guide. Use the incoming direction.
            j=0;while j<24 {store64(dir+j,f64_sub(load64(p+j),load64(a+j)));j=j+8;}
            cm_cables_norm_f3(dir);
        }
        // Project the previous ring's radial axis onto the new normal plane.
        if i==0 {
            cad_clear_bytes(u,24);
            if count>2 {
                let c=load64(points+16);
                j=0;while j<24 {store64(u+j,f64_sub(load64(c+j),load64(b+j)));j=j+8;}
            }
        }
        cm_cables_cross_f3(v,dir,u);
        if !cm_cables_norm_f3(v) {
            cad_clear_bytes(u,24);
            let dz=f64_to_i64_round(f64_mul(load64(dir+16),f64_from_i64(1000)));
            if dz>900 || dz< -900 {store64(u,f64_from_i64(1));}
            else {store64(u+16,f64_from_i64(1));}
            cm_cables_cross_f3(v,dir,u);cm_cables_norm_f3(v);
        }
        cm_cables_cross_f3(u,v,dir);cm_cables_norm_f3(u);
        let k=0;
        while k<sides {
            let x=f64_mul(r,f64_from_i64(load64(ca+k*8)));
            let y=f64_mul(r,f64_from_i64(load64(sa+k*8)));
            j=0;
            while j<24 {
                let d=f64_add(f64_mul(load64(u+j),x),f64_mul(load64(v+j),y));
                store64(ring+k*24+j,f64_to_i64_round(f64_add(f64_mul(load64(p+j),mil),d)));
                j=j+8;
            }
            k=k+1;
        }
        if i>0 {
            k=0;
            while k<sides {
                let next=k+1;if next==sides {next=0;}
                dst=cm_mrc_tube_tri(dst,prev+k*24,prev+next*24,ring+next*24);
                dst=cm_mrc_tube_tri(dst,prev+k*24,ring+next*24,ring+k*24);
                k=k+1;
            }
        }
        if i==0 || i==count-1 {
            k=1;
            while k+1<sides {
                if i==0 {dst=cm_mrc_tube_tri(dst,ring,ring+(k+1)*24,ring+k*24);}
                else {dst=cm_mrc_tube_tri(dst,ring,ring+k*24,ring+(k+1)*24);}
                k=k+1;
            }
        }
        let tmp=prev;prev=ring;ring=tmp;
        i=i+1;
    }
    return (dst-tbuf)/144;
}

fn cm_mrc_test_cable_tube(c,pts_f64,act,nseg,rad_mm_nm,bodies,label,issues,col_rows,skip_a,skip_b,reported_ids) {
    if !bodies || nseg<=0 {return 0;}
    let cname=j_string(c,"name");
    let cid=j_string(c,"cableInstanceId");
    let pida=j_string(c,"plugInstanceAId");
    let pidb=j_string(c,"plugInstanceBId");

    let sides=10;
    let tcount=nseg*sides*2+2*(sides-2);
    let tbytes=tcount*144;
    let bbytes=tcount*2*64;
    let tbuf=alloc(tbytes);
    let bbuf=alloc(bbytes);
    if tbuf<=0 || bbuf<=0 {
        if tbuf>0 {syscall(11,tbuf,tbytes,0,0,0,0);}
        if bbuf>0 {syscall(11,bbuf,bbytes,0,0,0,0);}
        return 0;
    }

    let mark=m_mark();
    let ti=cm_mrc_tube_mesh(tbuf,pts_f64,act,nseg,rad_mm_nm,sides);
    m_reset(mark);
    let hits=0;
    if ti>0 {
        let next_node=m_take(8);store64(next_node,0);
        let root=cm_col_bvh_build(tbuf,0,ti,bbuf,next_node,0);
        let bounds=bbuf+root*64;
        let minx=load64(bounds);let miny=load64(bounds+8);let minz=load64(bounds+16);
        let maxx=load64(bounds+24);let maxy=load64(bounds+32);let maxz=load64(bounds+40);
        let bi=0;let bn=cg_count(bodies);
        while bi<bn {
            let bb=cg_at(bodies,bi);
            let bid=load64(bb);
            let already=0;
            if reported_ids {
                let ri=0;let rn=cg_count(reported_ids);
                while ri<rn && !already {
                    if m_eq(bid,cg_at(reported_ids,ri)) {already=1;}
                    ri=ri+1;
                }
            }
            if !already && load64(bb+56) && !(m_len(cid) && m_eq(bid,cid))
                && !(m_len(pida) && m_eq(bid,pida)) && !(m_len(pidb) && m_eq(bid,pidb))
                && !(m_len(skip_a) && m_eq(bid,skip_a)) && !(m_len(skip_b) && m_eq(bid,skip_b)) {
                if cm_col_mesh_pair_overlap(tbuf,bbuf,root,minx,miny,minz,maxx,maxy,maxz,
                    load64(bb+16),load64(bb+32),load64(bb+48),load64(bb+64),load64(bb+72),load64(bb+80),load64(bb+88),load64(bb+96),load64(bb+104),50000) {
                    if reported_ids {cg_push(reported_ids,bid);}
                    let bnm=load64(bb+8);if !m_len(bnm) {bnm=bid;}
                    let msg="";
                    if m_len(label) {msg=m_cat(cname,m_cat(" (",m_cat(label,m_cat("): flex cable intersects ",bnm))));}
                    else {msg=m_cat(cname,m_cat(": flex cable intersects ",bnm));}
                    cm_mrc_add_issue(issues,"error","cable_collision",msg,cname,cname,bnm);
                    if col_rows {
                        let cr=j_object();
                        let plbl="static";if m_len(label) {plbl=label;}
                        cg_j_text(cr,"pose",plbl);cg_j_text(cr,"instanceA",cname);cg_j_text(cr,"instanceB",bnm);
                        j_add(col_rows,0,cr);
                    }
                    hits=hits+1;
                }
            }
            bi=bi+1;
        }
    }
    syscall(11,bbuf,bbytes,0,0,0,0);
    syscall(11,tbuf,tbytes,0,0,0,0);
    return hits;
}

fn cm_mrc_check_flex_cable_bvh(c,pts_f64,npts,rad_mm_nm,bodies,label,issues,col_rows,inst_a_id,inst_b_id) {
    if !bodies || npts<3 {return 0;}
    // Compute cumulative arc length (mm): trim 2.5mm for the full-body scan,
    // and scan [0.5..2.5mm] / [total-2.5..total-0.5mm] against neighbor bodies.
    let arc=m_take(npts*8);
    store64(arc,f64_from_i64(0));
    let s=1;
    while s<npts {
        let prev=load64(arc+(s-1)*8);
        let d=cm_cables_dist_f3(pts_f64+(s-1)*24,pts_f64+s*24);
        store64(arc+s*8,f64_add(prev,d));
        s=s+1;
    }
    let total_arc_c=f64_to_i64_round(f64_mul(load64(arc+(npts-1)*8),f64_from_i64(100)));
    let trim_c=250;
    let stub_lo_c=50;
    let max_t_c=total_arc_c-trim_c;
    let stub_hi_c=total_arc_c-stub_lo_c;

    let act=m_take(npts*8);
    let act_a=m_take(npts*8);
    let act_b=m_take(npts*8);
    let act_ab=m_take(npts*8);
    let nseg=0;let nseg_a=0;let nseg_b=0;let nseg_ab=0;
    s=0;
    while s<npts-1 {
        let a0_c=f64_to_i64_round(f64_mul(load64(arc+s*8),f64_from_i64(100)));
        let a1_c=f64_to_i64_round(f64_mul(load64(arc+(s+1)*8),f64_from_i64(100)));
        if a0_c>=trim_c && a1_c<=max_t_c {
            store64(act+nseg*8,s);nseg=nseg+1;
        }else {
            let near_a=(a1_c>stub_lo_c && a0_c<trim_c);
            let near_b=(a1_c>max_t_c && a0_c<stub_hi_c);
            if near_a && near_b {
                store64(act_ab+nseg_ab*8,s);nseg_ab=nseg_ab+1;
            }else if near_a {
                store64(act_a+nseg_a*8,s);nseg_a=nseg_a+1;
            }else if near_b {
                store64(act_b+nseg_b*8,s);nseg_b=nseg_b+1;
            }
        }
        s=s+1;
    }
    let reported_ids=cg_array();
    let hits=0;
    if nseg>0 {
        hits=hits+cm_mrc_test_cable_tube(c,pts_f64,act,nseg,rad_mm_nm,bodies,label,issues,col_rows,"","",reported_ids);
    }
    if nseg_a>0 {
        hits=hits+cm_mrc_test_cable_tube(c,pts_f64,act_a,nseg_a,rad_mm_nm,bodies,label,issues,col_rows,inst_a_id,"",reported_ids);
    }
    if nseg_b>0 {
        hits=hits+cm_mrc_test_cable_tube(c,pts_f64,act_b,nseg_b,rad_mm_nm,bodies,label,issues,col_rows,"",inst_b_id,reported_ids);
    }
    if nseg_ab>0 {
        hits=hits+cm_mrc_test_cable_tube(c,pts_f64,act_ab,nseg_ab,rad_mm_nm,bodies,label,issues,col_rows,inst_a_id,inst_b_id,reported_ids);
    }
    return hits;
}

fn cm_mrc_check_cable_port_geom(c,inst,iface,pose,bodies,rules,cname,inst_name,other_name,warn_ptr,issues) {
    if !bodies || !inst || !iface || !pose {return 0;}
    let errs=0;
    let iid=j_string(inst,"id");
    let pname=j_string(iface,"name");
    let cid=j_string(c,"cableInstanceId");
    let pida=j_string(c,"plugInstanceAId");
    let pidb=j_string(c,"plugInstanceBId");
    let strict=cm_mrc_rule_bool(rules,"strictCableSeating",0);
    let seat_tol_nm=cm_mrc_rule_nm(rules,"cablePortSeatToleranceMm",2500000);

    let oa=cm_mrc_world_pt(pose,cg_number(j_get(j_get(iface,"origin"),"x")),cg_number(j_get(j_get(iface,"origin"),"y")),cg_number(j_get(j_get(iface,"origin"),"z")));
    let da=cm_mrc_world_dir(pose,cg_number(j_get(j_get(iface,"axis"),"x")),cg_number(j_get(j_get(iface,"axis"),"y")),cg_number(j_get(j_get(iface,"axis"),"z")));
    let df=m_take(24);
    cm_cables_write_f3_from_dir(df,da);
    let has_d=cm_cables_norm_f3(df);
    let mil=f64_from_i64(1000000);
    let dx=0;let dy=0;let dz=0;
    if has_d {
        dx=f64_to_i64_round(f64_mul(load64(df),mil));
        dy=f64_to_i64_round(f64_mul(load64(df+8),mil));
        dz=f64_to_i64_round(f64_mul(load64(df+16),mil));
    }
    let ox=load64(oa);let oy=load64(oa+8);let oz=load64(oa+16);
    let nx=ox+dx*350000/1000000;let ny=oy+dy*350000/1000000;let nz=oz+dz*350000/1000000;
    let sx=ox+dx*1500000/1000000;let sy=oy+dy*1500000/1000000;let sz=oz+dz*1500000/1000000;

    let ba=cm_mrc_find_body(bodies,iid);
    if ba {
        if has_d && (cm_mrc_point_in_body(ba,nx,ny,nz) || cm_mrc_point_in_body(ba,sx,sy,sz)) {
            cm_mrc_add_issue(issues,"error","cable_port_buried",
                m_cat(cname,m_cat(": cable port '",m_cat(pname,m_cat("' on ",m_cat(inst_name," is buried or exits into solid geometry"))))),
                cname,inst_name,other_name);
            errs=errs+1;
        }
        if seat_tol_nm>0 && !cm_mrc_point_in_body(ba,ox,oy,oz) {
            let inv_mil=f64_div(f64_from_i64(1),mil);
            let px_mm=f64_mul(f64_from_i64(ox),inv_mil);
            let py_mm=f64_mul(f64_from_i64(oy),inv_mil);
            let pz_mm=f64_mul(f64_from_i64(oz),inv_mil);
            let tol_mm=f64_mul(f64_from_i64(seat_tol_nm),inv_mil);
            let probe_mm=f64_add(tol_mm,f64_from_i64(25));
            let q=m_take(24);
            let found=cm_col_nearest_surface(px_mm,py_mm,pz_mm,load64(ba+16),load64(ba+32),load64(ba+48),probe_mm,q,0);
            let detached=0;let gap_nm=seat_tol_nm+1;
            if !found {detached=1;}
            else {
                let p_f=m_take(24);store64(p_f,px_mm);store64(p_f+8,py_mm);store64(p_f+16,pz_mm);
                let dist_mm=cm_cables_dist_f3(p_f,q);
                gap_nm=f64_to_i64_round(f64_mul(dist_mm,mil));
                if gap_nm>seat_tol_nm {detached=1;}
            }
            if detached {
                let sev="warning";if strict {sev="error";}
                let gtxt=">25 mm";
                if found {gtxt=cm_mrc_fmt_mm(gap_nm);}
                cm_mrc_add_issue(issues,sev,"cable_port_detached",
                    m_cat(cname,m_cat(": cable port '",m_cat(pname,m_cat("' on ",m_cat(inst_name,m_cat(" is ",m_cat(gtxt," from owner surface"))))))),
                    cname,inst_name,other_name);
                if strict {errs=errs+1;}else {store64(warn_ptr,load64(warn_ptr)+1);}
            }
        }
    }
    let bi=0;let bn=cg_count(bodies);
    while bi<bn {
        let bb=cg_at(bodies,bi);
        let bid=load64(bb);
        if load64(bb+56) && !m_eq(bid,iid)
            && !(m_len(cid) && m_eq(bid,cid))
            && !(m_len(pida) && m_eq(bid,pida))
            && !(m_len(pidb) && m_eq(bid,pidb)) {
            if cm_mrc_point_in_body(bb,ox,oy,oz) && (!has_d || cm_mrc_point_in_body(bb,nx,ny,nz)) {
                let bnm=load64(bb+8);if !m_len(bnm) {bnm=bid;}
                cm_mrc_add_issue(issues,"error","cable_port_buried",
                    m_cat(cname,m_cat(": cable port '",m_cat(pname,m_cat("' on ",m_cat(inst_name,m_cat(" is buried inside ",bnm)))))),
                    cname,inst_name,bnm);
                errs=errs+1;
            }
        }
        bi=bi+1;
    }
    return errs;
}

fn cm_mrc_check_cable_guides(data,c,poses,bodies,rules,label,cname,na,nb,warn_ptr,issues) {
    if !bodies || !data || !c {return 0;}
    let jguides=j_get(c,"guides");
    if !jguides || j_kind(jguides)!=3 {return 0;}
    let errs=0;
    let instances=j_get(data,"instances");
    let cid=j_string(c,"cableInstanceId");
    let pida=j_string(c,"plugInstanceAId");
    let pidb=j_string(c,"plugInstanceBId");
    let strict=cm_mrc_rule_bool(rules,"strictCableSeating",0);
    let rule_max_off=cm_mrc_rule_nm(rules,"maxCableGuideOffsetMm",0);
    let mil=f64_from_i64(1000000);
    let inv_mil=f64_div(f64_from_i64(1),mil);
    let q=m_take(24);let p_f=m_take(24);
    let pfx=cname;
    if m_len(label) {pfx=m_cat(cname,m_cat(" (",m_cat(label,")")));}

    let g=pc_first(jguides);let gi_idx=0;
    while g {
        let gid=j_string(g,"instanceId");
        let gi=0;let pg=0;
        if m_len(gid) {
            gi=pc_find(instances,gid);
            pg=cm_mrc_pose_for(poses,gid);
        }
        let gpt=cm_mrc_parse_vec_any(j_get(g,"point"),0,0,0);
        if !m_len(gid) || !gi || !pg {
            cm_mrc_add_issue(issues,"error","cable_guide_missing_instance",
                m_cat(pfx,m_cat(": guide #",m_cat(m_int(gi_idx),m_cat(" references missing instance ",gid)))),
                cname,na,nb);
            errs=errs+1;
        }else if gpt {
            let wg=cm_mrc_world_pt(pg,load64(gpt),load64(gpt+8),load64(gpt+16));
            let wx=load64(wg);let wy=load64(wg+8);let wz=load64(wg+16);
            let bi=0;let bn=cg_count(bodies);let hit_solid=0;
            while bi<bn && !hit_solid {
                let bb=cg_at(bodies,bi);
                let bid=load64(bb);
                if load64(bb+56)
                    && !(m_len(cid) && m_eq(bid,cid))
                    && !(m_len(pida) && m_eq(bid,pida))
                    && !(m_len(pidb) && m_eq(bid,pidb)) {
                    if cm_mrc_point_in_body(bb,wx,wy,wz) {
                        let bnm=load64(bb+8);if !m_len(bnm) {bnm=bid;}
                        cm_mrc_add_issue(issues,"error","cable_guide_buried",
                            m_cat(pfx,m_cat(": guide #",m_cat(m_int(gi_idx),m_cat(" is buried inside ",bnm)))),
                            cname,cname,bnm);
                        errs=errs+1;hit_solid=1;
                    }
                }
                bi=bi+1;
            }
            let max_off_nm=0;
            if j_get(g,"maxOffsetMm") {
                let go=cg_number(j_get(g,"maxOffsetMm"));
                if !cg_error && go>0 {max_off_nm=go;}
                cg_error=0;
            }else if rule_max_off>0 {
                max_off_nm=rule_max_off;
            }else if j_get(g,"anchored") && j_value(j_get(g,"anchored")) {
                max_off_nm=8000000;
            }
            if max_off_nm>0 && !hit_solid {
                let bg=cm_mrc_find_body(bodies,gid);
                if bg && !cm_mrc_point_in_body(bg,wx,wy,wz) {
                    let px_mm=f64_mul(f64_from_i64(wx),inv_mil);
                    let py_mm=f64_mul(f64_from_i64(wy),inv_mil);
                    let pz_mm=f64_mul(f64_from_i64(wz),inv_mil);
                    let off_mm=f64_mul(f64_from_i64(max_off_nm),inv_mil);
                    let found=cm_col_nearest_surface(px_mm,py_mm,pz_mm,load64(bg+16),load64(bg+32),load64(bg+48),f64_add(off_mm,f64_from_i64(40)),q,0);
                    let detached=0;let gap_nm=max_off_nm+1;
                    if !found {detached=1;}
                    else {
                        store64(p_f,px_mm);store64(p_f+8,py_mm);store64(p_f+16,pz_mm);
                        gap_nm=f64_to_i64_round(f64_mul(cm_cables_dist_f3(p_f,q),mil));
                        if gap_nm>max_off_nm {detached=1;}
                    }
                    if detached {
                        let sev="warning";if strict {sev="error";}
                        let gnm=j_string(gi,"name");if !m_len(gnm) {gnm=gid;}
                        let gtxt=">40 mm";
                        if found {gtxt=cm_mrc_fmt_mm(gap_nm);}
                        cm_mrc_add_issue(issues,sev,"cable_guide_detached",
                            m_cat(pfx,m_cat(": guide #",m_cat(m_int(gi_idx),m_cat(" is ",m_cat(gtxt,m_cat(" from ",gnm)))))),
                            cname,gnm,nb);
                        if strict {errs=errs+1;}else if warn_ptr {store64(warn_ptr,load64(warn_ptr)+1);}
                    }
                }
            }
        }
        g=load64(g+24);gi_idx=gi_idx+1;
    }
    return errs;
}

fn cm_mrc_check_cable_conn(data,mech,c,ia,ib,if_a,if_b,pa,pb,poses,bodies,issues,col_rows,cname,na,nb,warn_ptr,col_hits_ptr,min_bend_rule_nm,out_dist_ptr,out_arc_ptr,out_bend_ptr,out_taut_ptr) {
    let errs=0;
    let cta=j_string(if_a,"connectorType");
    let ctb=j_string(if_b,"connectorType");
    if m_len(cta) && m_len(ctb) && !m_eq(cta,ctb) {
        cm_mrc_add_issue(issues,"error","cable_connector_mismatch",
            m_cat(cname,m_cat(": connector type mismatch (",m_cat(cta,m_cat(" vs ",m_cat(ctb,")"))))),
            cname,na,nb);
        errs=errs+1;
    }
    let oa=cm_mrc_world_pt(pa,cg_number(j_get(j_get(if_a,"origin"),"x")),cg_number(j_get(j_get(if_a,"origin"),"y")),cg_number(j_get(j_get(if_a,"origin"),"z")));
    let ob=cm_mrc_world_pt(pb,cg_number(j_get(j_get(if_b,"origin"),"x")),cg_number(j_get(j_get(if_b,"origin"),"y")),cg_number(j_get(j_get(if_b,"origin"),"z")));
    let dist_nm=cm_mrc_dist_nm(oa,ob);
    if out_dist_ptr {store64(out_dist_ptr,dist_nm);}

    let cid=j_string(c,"cableInstanceId");
    let is_flex=j_value(j_get(c,"flex"))!=0 || !m_len(cid);
    let check_len_nm=dist_nm;
    let arc_nm=0;
    let taut_nm=dist_nm;

    if is_flex {
        let rules=j_get(mech,"rules");
        if bodies {
            errs=errs+cm_mrc_check_cable_port_geom(c,ia,if_a,pa,bodies,rules,cname,na,nb,warn_ptr,issues);
            errs=errs+cm_mrc_check_cable_port_geom(c,ib,if_b,pb,bodies,rules,cname,nb,na,warn_ptr,issues);
            errs=errs+cm_mrc_check_cable_guides(data,c,poses,bodies,rules,"",cname,na,nb,warn_ptr,issues);
        }
        let pts=m_take(96*24);let tans=m_take(96*24);let stats=m_take(32);
        let instances=j_get(data,"instances");
        let npts=cm_cable_eval_curve(c,ia,ib,if_a,if_b,pa,pb,instances,0,0,poses,min_bend_rule_nm,pts,tans,stats);
        arc_nm=load64(stats);let min_r_nm=load64(stats+8);taut_nm=load64(stats+16);
        let cflags=load64(stats+24);
        if out_arc_ptr {store64(out_arc_ptr,arc_nm);}
        if out_bend_ptr {store64(out_bend_ptr,min_r_nm);}
        if out_taut_ptr {store64(out_taut_ptr,taut_nm);}
        if arc_nm>check_len_nm {check_len_nm=arc_nm;}
        if (cflags&8)!=0 {
            let strict_rt=cm_mrc_rule_bool(rules,"strictCableRouting",0);
            let sev="warning";if strict_rt {sev="error";}
            cm_mrc_add_issue(issues,sev,"cable_forced_wrap",
                m_cat(cname,": nominal cable route intersected solids and relied on PBD push-out wrapping"),
                cname,na,nb);
            if strict_rt {errs=errs+1;}else {store64(warn_ptr,load64(warn_ptr)+1);}
        }

        let eff_bend=min_bend_rule_nm;
        if j_get(c,"minBendRadiusMm") {
            let cb_r=cg_number(j_get(c,"minBendRadiusMm"));
            if !cg_error && cb_r>=0 {eff_bend=cb_r;}
            cg_error=0;
        }
        if eff_bend>0 && min_r_nm<eff_bend {
            cm_mrc_add_issue(issues,"error","cable_bend_radius",
                m_cat(cname,m_cat(": minimum bend radius ",m_cat(cm_mrc_fmt_mm(min_r_nm),m_cat(" is below limit ",cm_mrc_fmt_mm(eff_bend))))),
                cname,na,nb);
            errs=errs+1;
        }
        if bodies && npts>=3 {
            let rad_nm=1600000;
            if !j_value(j_get(c,"ribbon")) && j_get(c,"diameterMm") {
                let d_nm=cg_number(j_get(c,"diameterMm"));
                if !cg_error && d_nm>0 {rad_nm=d_nm/2;}
                cg_error=0;
            }
            let chits=cm_mrc_check_flex_cable_bvh(c,pts,npts,rad_nm,bodies,"",issues,col_rows,j_string(ia,"id"),j_string(ib,"id"));
            if chits>0 {
                errs=errs+chits;
                if col_hits_ptr {store64(col_hits_ptr,load64(col_hits_ptr)+chits);}
            }
        }
    }else if out_taut_ptr {
        store64(out_taut_ptr,taut_nm);
    }

    let phys_len=0;
    if j_get(c,"lengthMm") {phys_len=cg_number(j_get(c,"lengthMm"));if cg_error || phys_len<=0 {cg_error=0;phys_len=0;}}
    let max_len=0;
    if j_get(c,"maxLengthMm") {max_len=cg_number(j_get(c,"maxLengthMm"));if cg_error || max_len<=0 {cg_error=0;max_len=0;}}
    let slack=0;
    if j_get(c,"minSlackMm") {slack=cg_number(j_get(c,"minSlackMm"));if cg_error || slack<0 {cg_error=0;slack=0;}}

    if phys_len>0 {
        if taut_nm>phys_len+100000 {
            cm_mrc_add_issue(issues,"error","cable_overstretched",
                m_cat(cname,m_cat(": minimum taut length ",m_cat(cm_mrc_fmt_mm(taut_nm),m_cat(" exceeds lengthMm ",m_cat(cm_mrc_fmt_mm(phys_len),m_cat(" between ",m_cat(na,m_cat(" and ",nb)))))))),
                cname,na,nb);
            errs=errs+1;
        }else if max_len>0 && check_len_nm>max_len+100000 {
            cm_mrc_add_issue(issues,"error","cable_overstretched",
                m_cat(cname,m_cat(": routed length ",m_cat(cm_mrc_fmt_mm(check_len_nm),m_cat(" exceeds maxLengthMm ",m_cat(cm_mrc_fmt_mm(max_len),m_cat(" between ",m_cat(na,m_cat(" and ",nb)))))))),
                cname,na,nb);
            errs=errs+1;
        }else if slack>0 && taut_nm+slack>phys_len {
            cm_mrc_add_issue(issues,"warning","cable_insufficient_slack",
                m_cat(cname,m_cat(": available slack ",m_cat(cm_mrc_fmt_mm(phys_len-taut_nm),m_cat(" below minSlackMm ",cm_mrc_fmt_mm(slack))))),
                cname,na,nb);
            store64(warn_ptr,load64(warn_ptr)+1);
        }
    }else if max_len>0 {
        if check_len_nm>max_len+100000 {
            cm_mrc_add_issue(issues,"error","cable_overstretched",
                m_cat(cname,m_cat(": routed length ",m_cat(cm_mrc_fmt_mm(check_len_nm),m_cat(" exceeds maxLengthMm ",m_cat(cm_mrc_fmt_mm(max_len),m_cat(" between ",m_cat(na,m_cat(" and ",nb)))))))),
                cname,na,nb);
            errs=errs+1;
        }else if slack>0 && check_len_nm+slack>max_len {
            cm_mrc_add_issue(issues,"warning","cable_insufficient_slack",
                m_cat(cname,m_cat(": slack ",m_cat(cm_mrc_fmt_mm(max_len-check_len_nm),m_cat(" below minSlackMm ",cm_mrc_fmt_mm(slack))))),
                cname,na,nb);
            store64(warn_ptr,load64(warn_ptr)+1);
        }
    }
    if m_len(cid) {
        let cinst=pc_find(j_get(data,"instances"),cid);
        if !cinst {
            cm_mrc_add_issue(issues,"error","missing_cable_body",
                m_cat(cname,m_cat(": cableInstanceId not found: ",cid)),cname,na,nb);
            errs=errs+1;
        }else if bodies {
            let cb=cm_mrc_find_body(bodies,cid);
            if cb {
                let etol=10000000;
                if j_get(c,"endpointToleranceMm") {
                    let et=cg_number(j_get(c,"endpointToleranceMm"));
                    if !cg_error && et>0 {etol=et;}
                    cg_error=0;
                }
                if !cm_mrc_pt_near_aabb(oa,cb,etol) || !cm_mrc_pt_near_aabb(ob,cb,etol) {
                    cm_mrc_add_issue(issues,"error","cable_endpoint_detached",
                        m_cat(cname,m_cat(": cable body ",m_cat(j_string(cinst,"name")," does not reach both connected ports"))),
                        cname,na,nb);
                    errs=errs+1;
                }
            }
        }
    }
    return errs;
}

fn cm_mrc_check_cable_ports(data,mech,asm_id,issues) {
    if !mech {return 0;}
    let errs=0;
    let inst=pc_first(j_get(data,"instances"));
    while inst {
        let iid=j_string(inst,"id");
        let pid=j_string(inst,"partId");
        let iname=j_string(inst,"name");if !m_len(iname) {iname=iid;}
        let kf=pc_first(j_get(mech,"interfaces"));
        while kf {
            if m_eq(j_string(kf,"partId"),pid) && m_eq(j_string(kf,"kind"),"cable_port") {
                let is_req=1;
                if j_get(kf,"required") && !j_value(j_get(kf,"required")) {is_req=0;}
                if is_req {
                    let pname=j_string(kf,"name");
                    let found=0;
                    let c=pc_first(j_get(mech,"connections"));
                    while c && !found {
                        if (!m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id)) && m_eq(j_string(c,"kind"),"cable") {
                            let ea=j_get(c,"a");let eb=j_get(c,"b");
                            if (m_eq(j_string(ea,"instanceId"),iid) && m_eq(j_string(ea,"interface"),pname))
                                || (m_eq(j_string(eb,"instanceId"),iid) && m_eq(j_string(eb,"interface"),pname)) {
                                found=1;
                            }
                        }
                        c=load64(c+24);
                    }
                    if !found {
                        cm_mrc_add_issue(issues,"error","unconnected_cable_port",
                            m_cat(iname,m_cat(" cable port '",m_cat(pname,"' requires a cable connection"))),
                            pname,iname,"");
                        errs=errs+1;
                    }
                }
            }
            kf=load64(kf+24);
        }
        inst=load64(inst+24);
    }
    return errs;
}

fn cm_mrc_sweep_cable_reach(sdata,mech,asm_id,label,issues,poses) {
    if !sdata || !mech {return 0;}
    let instances=j_get(sdata,"instances");
    let errs=0;
    let c=pc_first(j_get(mech,"connections"));
    while c {
        let cid_c=j_string(c,"cableInstanceId");
        let is_flex=j_value(j_get(c,"flex"))!=0 || !m_len(cid_c);
        let max_len=0;
        if j_get(c,"lengthMm") {max_len=cg_number(j_get(c,"lengthMm"));if cg_error || max_len<=0 {cg_error=0;max_len=0;}}
        if max_len<=0 && j_get(c,"maxLengthMm") {max_len=cg_number(j_get(c,"maxLengthMm"));if cg_error || max_len<=0 {cg_error=0;max_len=0;}}
        if (!m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id)) && m_eq(j_string(c,"kind"),"cable") && !is_flex && max_len>0 {
            let ea=j_get(c,"a");let eb=j_get(c,"b");
            let ia=pc_find(instances,j_string(ea,"instanceId"));
            let ib=pc_find(instances,j_string(eb,"instanceId"));
            if ia && ib {
                let if_a=cm_mrc_find_iface(mech,j_string(ia,"partId"),j_string(ea,"interface"));
                let if_b=cm_mrc_find_iface(mech,j_string(ib,"partId"),j_string(eb,"interface"));
                if if_a && if_b {
                    let pa=cm_mrc_pose_for(poses,j_string(ia,"id"));
                    let pb=cm_mrc_pose_for(poses,j_string(ib,"id"));
                    let oa=cm_mrc_world_pt(pa,cg_number(j_get(j_get(if_a,"origin"),"x")),cg_number(j_get(j_get(if_a,"origin"),"y")),cg_number(j_get(j_get(if_a,"origin"),"z")));
                    let ob=cm_mrc_world_pt(pb,cg_number(j_get(j_get(if_b,"origin"),"x")),cg_number(j_get(j_get(if_b,"origin"),"y")),cg_number(j_get(j_get(if_b,"origin"),"z")));
                    let dist_nm=cm_mrc_dist_nm(oa,ob);
                    if dist_nm>max_len+100000 {
                        let cname=j_string(c,"name");
                        let na=j_string(ia,"name");if !m_len(na) {na=j_string(ia,"id");}
                        let nb=j_string(ib,"name");if !m_len(nb) {nb=j_string(ib,"id");}
                        cm_mrc_add_issue(issues,"error","cable_overstretched",
                            m_cat(cname,m_cat(" (",m_cat(label,m_cat("): port distance ",m_cat(cm_mrc_fmt_mm(dist_nm),m_cat(" exceeds length limit ",cm_mrc_fmt_mm(max_len))))))),
                            cname,na,nb);
                        errs=errs+1;
                    }
                }
            }
        }
        c=load64(c+24);
    }
    return errs;
}

fn cm_mrc_probe_host_holes(body,if_obj,pose,holes_world,min_wall,issues,cname,iname,is_bore) {
    let hdia=cg_number(j_get(if_obj,"holeDiameterMm"));if cg_error || hdia<=0 {cg_error=0;hdia=2400000;}
    let thick=cg_number(j_get(if_obj,"thicknessMm"));if cg_error || thick<=0 {cg_error=0;thick=6000000;}
    let ax=cm_mrc_world_dir(pose,
        cg_number(j_get(j_get(if_obj,"axis"),"x")),
        cg_number(j_get(j_get(if_obj,"axis"),"y")),
        cg_number(j_get(j_get(if_obj,"axis"),"z")));
    let uax=cm_mrc_world_dir(pose,
        cg_number(j_get(j_get(if_obj,"uAxis"),"x")),
        cg_number(j_get(j_get(if_obj,"uAxis"),"y")),
        cg_number(j_get(j_get(if_obj,"uAxis"),"z")));
    let vax=cm_mrc_cross_1e6(load64(ax),load64(ax+8),load64(ax+16),load64(uax),load64(uax+8),load64(uax+16));
    if !vax {vax=cg_v(0,1000000,0);}
    let r_wall=hdia/2+min_wall;
    let err=0;
    let i=0;let n=cg_count(holes_world);
    while i<n {
        let hp=cg_at(holes_world,i);
        let hx=load64(hp);let hy=load64(hp+8);let hz=load64(hp+16);
        // Probe along -axis into host thickness (at 0.25*t, 0.5*t, 0.75*t)
        let d_list=cg_array();
        cg_push(d_list,thick/4);cg_push(d_list,thick/2);cg_push(d_list,thick*3/4);
        let blocked=0;let di=0;
        while di<3 {
            let d=cg_at(d_list,di);
            let px=hx-load64(ax)*d/1000000;
            let py=hy-load64(ax+8)*d/1000000;
            let pz=hz-load64(ax+16)*d/1000000;
            if cm_mrc_point_in_body(body,px,py,pz) {blocked=1;}
            di=di+1;
        }
        if blocked {
            let code="missing_clearance_hole";if is_bore {code="missing_bore";}
            cm_mrc_add_issue(issues,"error",code,
                m_cat(cname,m_cat(": solid material blocks hole #",m_cat(m_int(i+1),m_cat(" on ",iname)))),
                cname,iname,"");
            err=err+1;
        }else {
            // Check 4 wall points at mid-thickness around the hole perimeter
            let d=thick/2;
            let mx=hx-load64(ax)*d/1000000;
            let my=hy-load64(ax+8)*d/1000000;
            let mz=hz-load64(ax+16)*d/1000000;
            let solid_cnt=0;
            let s=-1;
            while s<=1 {
                let wx=mx+load64(uax)*(s*r_wall)/1000000;
                let wy=my+load64(uax+8)*(s*r_wall)/1000000;
                let wz=mz+load64(uax+16)*(s*r_wall)/1000000;
                if cm_mrc_point_in_body(body,wx,wy,wz) {solid_cnt=solid_cnt+1;}
                wx=mx+load64(vax)*(s*r_wall)/1000000;
                wy=my+load64(vax+8)*(s*r_wall)/1000000;
                wz=mz+load64(vax+16)*(s*r_wall)/1000000;
                if cm_mrc_point_in_body(body,wx,wy,wz) {solid_cnt=solid_cnt+1;}
                s=s+2;
            }
            if solid_cnt<3 {
                cm_mrc_add_issue(issues,"error","insufficient_wall",
                    m_cat(cname,m_cat(": hole #",m_cat(m_int(i+1),m_cat(" on ",m_cat(iname," lacks surrounding solid wall (floating in cutout or near edge)"))))),
                    cname,iname,"");
                err=err+1;
            }
        }
        i=i+1;
    }
    return err;
}

fn cm_mrc_probe_target_material(body,if_obj,pose,holes_world,issues,cname,iname) {
    let ax=cm_mrc_world_dir(pose,
        cg_number(j_get(j_get(if_obj,"axis"),"x")),
        cg_number(j_get(j_get(if_obj,"axis"),"y")),
        cg_number(j_get(j_get(if_obj,"axis"),"z")));
    let err=0;let i=0;let n=cg_count(holes_world);
    while i<n {
        let hp=cg_at(holes_world,i);
        let hx=load64(hp);let hy=load64(hp+8);let hz=load64(hp+16);
        // Probe into target along -axis at +1.5 mm and +2.5 mm depth
        let p1x=hx-load64(ax)*1500000/1000000;let p1y=hy-load64(ax+8)*1500000/1000000;let p1z=hz-load64(ax+16)*1500000/1000000;
        let p2x=hx-load64(ax)*2500000/1000000;let p2y=hy-load64(ax+8)*2500000/1000000;let p2z=hz-load64(ax+16)*2500000/1000000;
        if !cm_mrc_point_in_body(body,p1x,p1y,p1z) && !cm_mrc_point_in_body(body,p2x,p2y,p2z) {
            cm_mrc_add_issue(issues,"error","target_missing_material",
                m_cat(cname,m_cat(": fastener #",m_cat(m_int(i+1),m_cat(" has no solid engagement material in ",iname)))),
                cname,iname,"");
            err=err+1;
        }
        i=i+1;
    }
    return err;
}

fn cm_mrc_world_holes(if_obj,pose) {
    let orig_o=j_get(if_obj,"origin");
    let ox=cg_number(j_get(orig_o,"x"));let oy=cg_number(j_get(orig_o,"y"));let oz=cg_number(j_get(orig_o,"z"));
    let ax_o=j_get(if_obj,"axis");
    let ax=cg_number(j_get(ax_o,"x"));let ay=cg_number(j_get(ax_o,"y"));let az=cg_number(j_get(ax_o,"z"));
    let u_o=j_get(if_obj,"uAxis");
    let ux=cg_number(j_get(u_o,"x"));let uy=cg_number(j_get(u_o,"y"));let uz=cg_number(j_get(u_o,"z"));
    let v_loc=cm_mrc_cross_1e6(ax,ay,az,ux,uy,uz);
    if !v_loc {v_loc=cg_v(0,1000000,0);}
    let vx=load64(v_loc);let vy=load64(v_loc+8);let vz=load64(v_loc+16);

    let out=cg_array();
    let h=pc_first(j_get(if_obj,"holes"));
    while h {
        let c0=pc_first(h);let c1=load64(c0+24);
        let hu=cg_number(c0);let hv=cg_number(c1);
        let lx=ox+(ux*hu+vx*hv)/1000000;
        let ly=oy+(uy*hu+vy*hv)/1000000;
        let lz=oz+(uz*hu+vz*hv)/1000000;
        cg_push(out,cm_mrc_world_pt(pose,lx,ly,lz));
        h=load64(h+24);
    }
    if cg_count(out)==0 {
        cg_push(out,cm_mrc_world_pt(pose,ox,oy,oz));
    }
    return out;
}

fn cm_mrc_check_hole_alignment(ha,hb,tol_nm,issues,cname,ia_name,ib_name) {
    let na=cg_count(ha);let nb=cg_count(hb);
    let n=na;if nb<n {n=nb;}
    let tol2=(tol_nm/1000)*(tol_nm/1000);
    let err=0;let i=0;
    while i<n {
        let pa=cg_at(ha,i);
        let best2=0x7fffffffffffffff;
        let j=0;
        while j<nb {
            let pb=cg_at(hb,j);
            let dx=(load64(pa)-load64(pb))/1000;
            let dy=(load64(pa+8)-load64(pb+8))/1000;
            let dz=(load64(pa+16)-load64(pb+16))/1000;
            let d2=dx*dx+dy*dy+dz*dz;
            if d2<best2 {best2=d2;}
            j=j+1;
        }
        if best2>tol2 {
            cm_mrc_add_issue(issues,"error","hole_misaligned",
                m_cat(cname,m_cat(": hole #",m_cat(m_int(i+1),m_cat(" misaligned between ",m_cat(ia_name,m_cat(" and ",ib_name)))))),
                cname,ia_name,ib_name);
            err=err+1;
        }
        i=i+1;
    }
    return err;
}

fn cm_mrc_aabb_overlap_nm(ba,bb,out_vec) {
    let min_ov=0;let k=0;
    while k<3 {
        let a0=load64(ba+64+k*8);let a1=load64(ba+88+k*8);
        let b0=load64(bb+64+k*8);let b1=load64(bb+88+k*8);
        let lo=a0;if b0>lo {lo=b0;}
        let hi=a1;if b1<hi {hi=b1;}
        let ov=hi-lo;if ov<0 {ov=0;}
        if out_vec {store64(out_vec+k*8,ov);}
        if k==0 || ov<min_ov {min_ov=ov;}
        k=k+1;
    }
    return min_ov;
}

fn cm_mrc_aabb_gap_vec_nm(ba,bb,out_vec) {
    let d2_um=0;let k=0;
    while k<3 {
        let a0=load64(ba+64+k*8);let a1=load64(ba+88+k*8);
        let b0=load64(bb+64+k*8);let b1=load64(bb+88+k*8);
        let d=0;
        if a1<b0 {d=b0-a1;}
        else if b1<a0 {d=b1-a0;}
        if out_vec {store64(out_vec+k*8,d);}
        let du=d/1000;if du<0 {du=-du;}
        d2_um=d2_um+du*du;
        k=k+1;
    }
    return d2_um;
}

fn cm_mrc_check_physical_contact(data,bodies,max_gap_nm,issues,floating_rows) {
    if !bodies {return 0;}
    let nbod=cg_count(bodies);
    if nbod<=1 {return 0;}
    let instances=j_get(data,"instances");
    let grounded=alloc(nbod);if grounded<=0 {return 0;}
    let visited=alloc(nbod);if visited<=0 {syscall(11,grounded,nbod,0,0,0,0);return 0;}
    let queue=alloc(nbod*8);if queue<=0 {syscall(11,grounded,nbod,0,0,0,0);syscall(11,visited,nbod,0,0,0,0);return 0;}
    cad_clear_bytes(grounded,nbod);cad_clear_bytes(visited,nbod);

    let g_ids=cg_array();
    let inst=pc_first(instances);
    while inst {
        if j_value(j_get(inst,"grounded")) {cg_push(g_ids,j_string(inst,"id"));}
        inst=load64(inst+24);
    }
    let wm=pc_first(j_get(data,"mates"));
    while wm {
        let ia=j_string(j_get(wm,"a"),"instanceId");
        let ib=j_string(j_get(wm,"b"),"instanceId");
        if !m_len(ia) && m_len(ib) {cg_push(g_ids,ib);}
        else if !m_len(ib) && m_len(ia) {cg_push(g_ids,ia);}
        wm=load64(wm+24);
    }
    if cg_count(g_ids)==0 {
        syscall(11,grounded,nbod,0,0,0,0);
        syscall(11,visited,nbod,0,0,0,0);syscall(11,queue,nbod*8,0,0,0,0);
        return 0;
    }

    let qhead=0;let qtail=0;
    let bi=0;
    while bi<nbod {
        let b=cg_at(bodies,bi);let bid=load64(b);
        let k=0;let is_g=0;
        while k<cg_count(g_ids) && !is_g {
            if m_eq(cg_at(g_ids,k),bid) {is_g=1;}
            k=k+1;
        }
        if is_g {
            store8(grounded+bi,1);
            store8(visited+bi,1);
            store64(queue+qtail*8,bi);qtail=qtail+1;
        }
        bi=bi+1;
    }
    if qtail==0 {
        syscall(11,grounded,nbod,0,0,0,0);
        syscall(11,visited,nbod,0,0,0,0);syscall(11,queue,nbod*8,0,0,0,0);
        return 0;
    }

    let max_gap_um=max_gap_nm/1000;
    while qhead<qtail {
        let cur=load64(queue+qhead*8);qhead=qhead+1;
        let ba=cg_at(bodies,cur);
        if load64(ba+56) {
            let nxt=0;
            while nxt<nbod {
                if !load8(visited+nxt) {
                    let bb=cg_at(bodies,nxt);
                    if load64(bb+56) {
                        let dx=0;if load64(ba+88)<load64(bb+64) {dx=load64(bb+64)-load64(ba+88);}else if load64(bb+88)<load64(ba+64) {dx=load64(ba+64)-load64(bb+88);}
                        let dy=0;if load64(ba+96)<load64(bb+72) {dy=load64(bb+72)-load64(ba+96);}else if load64(bb+96)<load64(ba+72) {dy=load64(ba+72)-load64(bb+96);}
                        let dz=0;if load64(ba+104)<load64(bb+80) {dz=load64(bb+80)-load64(ba+104);}else if load64(bb+104)<load64(ba+80) {dz=load64(ba+80)-load64(bb+104);}
                        if dx<=max_gap_nm && dy<=max_gap_nm && dz<=max_gap_nm {
                            if cm_col_mesh_pair_within_um(
                                load64(ba+16),load64(ba+32),load64(ba+48),load64(ba+64),load64(ba+72),load64(ba+80),load64(ba+88),load64(ba+96),load64(ba+104),
                                load64(bb+16),load64(bb+32),load64(bb+48),load64(bb+64),load64(bb+72),load64(bb+80),load64(bb+88),load64(bb+96),load64(bb+104),
                                max_gap_um) {
                                store8(visited+nxt,1);
                                store64(queue+qtail*8,nxt);qtail=qtail+1;
                            }
                        }
                    }
                }
                nxt=nxt+1;
            }
        }
    }

    let gap_vec=m_take(24);
    let floating_cnt=0;
    let cands=m_take(32); // top 2 (idx, d2_um)
    bi=0;
    while bi<nbod {
        let ba=cg_at(bodies,bi);
        if load64(ba+56) && !load8(visited+bi) {
            let ck=0;while ck<2 {store64(cands+ck*16,-1);store64(cands+ck*16+8,0x7fffffffffffffff);ck=ck+1;}
            let bj=0;
            while bj<nbod {
                if bj!=bi && load8(visited+bj) && load64(cg_at(bodies,bj)+56) {
                    let d2=cm_mrc_aabb_gap_vec_nm(ba,cg_at(bodies,bj),gap_vec);
                    if d2<load64(cands+24) {
                        store64(cands+16,bj);store64(cands+24,d2);
                        if load64(cands+24)<load64(cands+8) {
                            let ti=load64(cands);let td=load64(cands+8);
                            store64(cands,load64(cands+16));store64(cands+8,load64(cands+24));
                            store64(cands+16,ti);store64(cands+24,td);
                        }
                    }
                }
                bj=bj+1;
            }
            let best_bj=-1;let best_um=0x7fffffffffffffff;
            ck=0;
            while ck<2 {
                let cand_j=load64(cands+ck*16);
                if cand_j>=0 {
                    let bb=cg_at(bodies,cand_j);
                    let du=cm_col_mesh_pair_min_dist_um(
                        load64(ba+16),load64(ba+32),load64(ba+48),load64(ba+64),load64(ba+72),load64(ba+80),load64(ba+88),load64(ba+96),load64(ba+104),
                        load64(bb+16),load64(bb+32),load64(bb+48),load64(bb+64),load64(bb+72),load64(bb+80),load64(bb+88),load64(bb+96),load64(bb+104));
                    if du<best_um {best_um=du;best_bj=cand_j;}
                }
                ck=ck+1;
            }
            let ina=load64(ba+8);let near_nm="";let gap_nm=0;
            let darr=j_array();
            if best_bj>=0 {
                let bb=cg_at(bodies,best_bj);
                near_nm=load64(bb+8);
                gap_nm=best_um*1000;
                cm_mrc_aabb_gap_vec_nm(ba,bb,gap_vec);
                j_add(darr,0,cg_json_number(load64(gap_vec)));
                j_add(darr,0,cg_json_number(load64(gap_vec+8)));
                j_add(darr,0,cg_json_number(load64(gap_vec+16)));
            }else {
                j_add(darr,0,cg_json_number(0));j_add(darr,0,cg_json_number(0));j_add(darr,0,cg_json_number(0));
            }
            let msg=m_cat("Floating / disconnected part: ",m_cat(ina,m_cat(" is ",m_cat(cm_mrc_fmt_mm(gap_nm),m_cat(" from nearest solid ",m_cat(near_nm," (no physical contact path to chassis)"))))));
            let iss=cm_mrc_add_issue(issues,"error","floating_part",msg,"",ina,near_nm);
            j_add(iss,"gapMm",cg_json_number(gap_nm));
            j_add(iss,"deltaMm",darr);
            let fr=j_object();
            cg_j_text(fr,"instance",ina);
            cg_j_text(fr,"nearest",near_nm);
            j_add(fr,"gapMm",cg_json_number(gap_nm));
            j_add(fr,"deltaMm",j_parse(j_encode(darr)));
            j_add(floating_rows,0,fr);
            floating_cnt=floating_cnt+1;
        }
        bi=bi+1;
    }

    syscall(11,grounded,nbod,0,0,0,0);
    syscall(11,visited,nbod,0,0,0,0);syscall(11,queue,nbod*8,0,0,0,0);
    return floating_cnt;
}

fn cm_mrc_str_hash(s) {
    let n=m_len(s);let h=5381;let i=0;
    while i<n {h=((h<<5)+h+load8(s+i))&0x7fffffff;i=i+1;}
    return h&255;
}

fn cm_mrc_id_lookup(buckets,id) {
    let e=load64(buckets+cm_mrc_str_hash(id)*8);
    while e {
        if m_eq(load64(e),id) {return load64(e+8);}
        e=load64(e+16);
    }
    return -1;
}

fn cm_mrc_check_support(data,mech,asm_id,require_phys,issues) {
    let instances=j_get(data,"instances");
    let all_ids=cg_array();
    let inst=pc_first(instances);
    while inst {
        cg_push(all_ids,inst);
        inst=load64(inst+24);
    }
    let n=cg_count(all_ids);
    if !n {return 0;}
    let buckets=m_take(256*8);cad_clear_bytes(buckets,256*8);
    let seen=m_take(n);cad_clear_bytes(seen,n);
    let queue=m_take(n*8);let qhead=0;let qtail=0;
    let i=0;
    while i<n {
        let row=cg_at(all_ids,i);let id=j_string(row,"id");
        let h=cm_mrc_str_hash(id);
        let e=m_take(24);
        store64(e,id);store64(e+8,i);store64(e+16,load64(buckets+h*8));
        store64(buckets+h*8,e);
        if j_value(j_get(row,"grounded")) {
            store8(seen+i,1);store64(queue+qtail*8,i);qtail=qtail+1;
        }
        i=i+1;
    }
    let wm=pc_first(j_get(data,"mates"));
    while wm {
        let ia=j_string(j_get(wm,"a"),"instanceId");
        let ib=j_string(j_get(wm,"b"),"instanceId");
        let gid="";
        if !m_len(ia) && m_len(ib) {gid=ib;}
        else if !m_len(ib) && m_len(ia) {gid=ia;}
        if m_len(gid) {
            let idx=cm_mrc_id_lookup(buckets,gid);
            if idx>=0 && !load8(seen+idx) {
                store8(seen+idx,1);store64(queue+qtail*8,idx);qtail=qtail+1;
            }
        }
        wm=load64(wm+24);
    }
    if !qtail {return 0;}
    // Build adjacency lists once for O(V+E) BFS.
    let adj=m_take(n*8);cad_clear_bytes(adj,n*8);
    if !require_phys {
        let m=pc_first(j_get(data,"mates"));
        while m {
            let ia=j_string(j_get(m,"a"),"instanceId");
            let ib=j_string(j_get(m,"b"),"instanceId");
            if m_len(ia) && m_len(ib) {
                let a=cm_mrc_id_lookup(buckets,ia);let b=cm_mrc_id_lookup(buckets,ib);
                if a>=0 && b>=0 && a!=b {
                    let ea=m_take(16);store64(ea,b);store64(ea+8,load64(adj+a*8));store64(adj+a*8,ea);
                    let eb=m_take(16);store64(eb,a);store64(eb+8,load64(adj+b*8));store64(adj+b*8,eb);
                }
            }
            m=load64(m+24);
        }
    }
    if mech {
        let c=pc_first(j_get(mech,"connections"));
        while c {
            if (!m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id)) && !m_eq(j_string(c,"kind"),"cable") {
                let a=cm_mrc_id_lookup(buckets,j_string(j_get(c,"a"),"instanceId"));
                let b=cm_mrc_id_lookup(buckets,j_string(j_get(c,"b"),"instanceId"));
                if a>=0 && b>=0 && a!=b {
                    let ea=m_take(16);store64(ea,b);store64(ea+8,load64(adj+a*8));store64(adj+a*8,ea);
                    let eb=m_take(16);store64(eb,a);store64(eb+8,load64(adj+b*8));store64(adj+b*8,eb);
                }
            }
            c=load64(c+24);
        }
    }
    while qhead<qtail {
        let u=load64(queue+qhead*8);qhead=qhead+1;
        let edge=load64(adj+u*8);
        while edge {
            let v=load64(edge);
            if !load8(seen+v) {
                store8(seen+v,1);store64(queue+qtail*8,v);qtail=qtail+1;
            }
            edge=load64(edge+8);
        }
    }
    let errs=0;i=0;
    while i<n {
        if !load8(seen+i) {
            let row=cg_at(all_ids,i);
            if cm_instance_collision_enabled(row) {
                let nm=j_string(row,"name");if !m_len(nm) {nm=j_string(row,"id");}
                cm_mrc_add_issue(issues,"error","unsupported_part",
                    m_cat(nm," has no grounded mechanical connection or mate path"),"",nm,"");
                errs=errs+1;
            }
        }
        i=i+1;
    }
    return errs;
}

fn cm_mrc_str_has(hay,needle) {
    if !hay || !needle {return 0;}
    let nh=m_len(hay);let nn=m_len(needle);
    if nn<=0 || nh<nn {return 0;}
    let i=0;
    while i<=nh-nn {
        let k=0;let ok=1;
        while k<nn {
            let ca=load8(hay+i+k);let cb=load8(needle+k);
            if ca>=65 && ca<=90 {ca=ca+32;}
            if cb>=65 && cb<=90 {cb=cb+32;}
            if ca!=cb {ok=0;k=nn;}
            k=k+1;
        }
        if ok {return 1;}
        i=i+1;
    }
    return 0;
}

fn cm_mrc_apply_spec_overrides(spec,src) {
    if !src {return 0;}
    let skeys=cg_array();
    cg_push(skeys,"radial");cg_push(skeys,"retention");cg_push(skeys,"shear");
    cg_push(skeys,"drive");cg_push(skeys,"bearingMpn");cg_push(skeys,"bushingMpn");cg_push(skeys,"fastener");
    let i=0;
    while i<cg_count(skeys) {
        let k=cg_at(skeys,i);
        let sv=j_string(src,k);
        if m_len(sv) {cg_j_text(spec,k,sv);}
        i=i+1;
    }
    let nkeys=cg_array();
    cg_push(nkeys,"minClearanceMm");cg_push(nkeys,"maxGapMm");cg_push(nkeys,"boreDiaMm");
    cg_push(nkeys,"shaftDiaMm");cg_push(nkeys,"minWallMm");cg_push(nkeys,"minHubRatio");
    i=0;
    while i<cg_count(nkeys) {
        let k=cg_at(nkeys,i);
        if j_get(src,k) {
            let nv=cg_number(j_get(src,k));
            if !cg_error && nv>=0 {cg_j_set(spec,k,cg_json_number(nv));}
            cg_error=0;
        }
        i=i+1;
    }
    if j_get(src,"bearingCount") {
        let bc=j_integer(src,"bearingCount");
        if bc>0 {cg_j_int(spec,"bearingCount",bc);}
    }
    if j_get(src,"allowZeroGap") {cg_j_set(spec,"allowZeroGap",j_new(5,j_value(j_get(src,"allowZeroGap"))!=0));}
    if j_get(src,"flanged") {cg_j_set(spec,"flanged",j_new(5,j_value(j_get(src,"flanged"))!=0));}
    let jhw=j_get(src,"bomHardware");
    if jhw && j_kind(jhw)==3 {
        cg_j_set(spec,"hasBomHardware",j_new(5,1));
        cg_j_set(spec,"bomHardware",cm_mrc_clone_bom_hw(jhw));
    }
    return 1;
}

fn cm_mrc_resolve_pivot_spec(mech,conn) {
    let spec=j_object();
    let piv=j_string(conn,"pivot");
    if !m_len(piv) {piv=j_string(conn,"jointType");}
    cg_j_text(spec,"pivotName",piv);
    cg_j_text(spec,"radial","bore_and_shaft");
    cg_j_text(spec,"retention","");
    cg_j_text(spec,"shear","single");
    cg_j_text(spec,"drive","");
    cg_j_text(spec,"bearingMpn","");
    cg_j_text(spec,"bushingMpn","");
    cg_j_text(spec,"fastener","");
    j_add(spec,"minClearanceMm",cg_json_number(150000));
    j_add(spec,"maxGapMm",cg_json_number(1000000));
    j_add(spec,"boreDiaMm",cg_json_number(0));
    j_add(spec,"shaftDiaMm",cg_json_number(0));
    j_add(spec,"minWallMm",cg_json_number(0));
    j_add(spec,"minHubRatio",cg_json_number(800000));
    cg_j_int(spec,"bearingCount",1);
    j_add(spec,"allowZeroGap",j_new(5,0));
    j_add(spec,"flanged",j_new(5,0));
    j_add(spec,"hasBomHardware",j_new(5,0));
    j_add(spec,"bomHardware",j_array());

    if !m_len(piv) {
        cg_j_int(spec,"valid",0);
        return spec;
    }
    let jtype=cm_mrc_find_joint_type(mech,piv);
    if jtype {
        cg_j_int(spec,"valid",1);
        cm_mrc_apply_spec_overrides(spec,jtype);
    }else if m_eq(piv,"custom") {
        cg_j_int(spec,"valid",1);
    }else if m_eq(piv,"bearing_pivot") {
        cg_j_int(spec,"valid",1);
        cg_j_text(spec,"radial","bearing_pocket");
        cg_j_set(spec,"maxGapMm",cg_json_number(1500000));
    }else if m_eq(piv,"bushing_pivot") {
        cg_j_int(spec,"valid",1);
    }else if m_eq(piv,"shoulder_bolt") {
        cg_j_int(spec,"valid",1);
        cg_j_set(spec,"maxGapMm",cg_json_number(800000));
    }else if m_eq(piv,"clevis_pin") {
        cg_j_int(spec,"valid",1);
        cg_j_text(spec,"shear","double");
    }else if m_eq(piv,"servo_direct") {
        cg_j_int(spec,"valid",1);
        cg_j_set(spec,"maxGapMm",cg_json_number(2500000));
        cg_j_text(spec,"retention","servo_spline");
        cg_j_text(spec,"drive","actuator");
    }else if m_eq(piv,"print_in_place") {
        cg_j_int(spec,"valid",1);
        cg_j_text(spec,"radial","integrated_boss");
        cg_j_set(spec,"minClearanceMm",cg_json_number(200000));
        cg_j_set(spec,"maxGapMm",cg_json_number(600000));
        cg_j_text(spec,"shear","exempt");
        cg_j_text(spec,"retention","captive_print");
        cg_j_set(spec,"hasBomHardware",j_new(5,1));
    }else if m_eq(piv,"living_hinge") {
        cg_j_int(spec,"valid",1);
        cg_j_text(spec,"radial","flexure");
        cg_j_set(spec,"minClearanceMm",cg_json_number(0));
        cg_j_set(spec,"maxGapMm",cg_json_number(2000000));
        cg_j_set(spec,"allowZeroGap",j_new(5,1));
        cg_j_text(spec,"shear","exempt");
        cg_j_text(spec,"retention","flexure");
        cg_j_set(spec,"hasBomHardware",j_new(5,1));
    }else {
        cg_j_int(spec,"valid",-1);
        return spec;
    }
    cm_mrc_apply_spec_overrides(spec,conn);
    return spec;
}

fn cm_mrc_add_hw_req(reqs,mat,qty) {
    if !m_len(mat) || qty<=0 {return 0;}
    let r=pc_first(reqs);
    while r {
        if m_eq(j_string(r,"match"),mat) {
            cg_j_int(r,"qty",j_integer(r,"qty")+qty);
            return 1;
        }
        r=load64(r+24);
    }
    let o=j_object();
    cg_j_text(o,"match",mat);
    cg_j_int(o,"qty",qty);
    j_add(reqs,0,o);
    return 1;
}

fn cm_mrc_check_bom_fasteners(project,mech,asm_id,issues) {
    if !mech {return 0;}
    let req_m2=0;let req_m25=0;let req_m3=0;
    let hw_reqs=j_array();
    let c=pc_first(j_get(mech,"connections"));
    while c {
        if !m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id) {
            let kd=j_string(c,"kind");
            if m_eq(kd,"bolted") || m_eq(kd,"horn_drive") {
                let ia=cm_mrc_find_iface(mech,"",j_string(j_get(c,"a"),"interface"));
                let th=j_string(ia,"thread");
                let hcnt=cg_j_count(j_get(ia,"holes"));if hcnt<=0 {hcnt=1;}
                if m_eq(th,"M2") {req_m2=req_m2+hcnt;}
                else if m_eq(th,"M2.5") {req_m25=req_m25+hcnt;}
                else if m_eq(th,"M3") {req_m3=req_m3+hcnt;}
            }else if m_eq(kd,"revolute_joint") {
                let spec=cm_mrc_resolve_pivot_spec(mech,c);
                if j_integer(spec,"valid")==1 {
                    if j_value(j_get(spec,"hasBomHardware")) {
                        let hw=pc_first(j_get(spec,"bomHardware"));
                        while hw {
                            cm_mrc_add_hw_req(hw_reqs,j_string(hw,"match"),j_integer(hw,"qty"));
                            hw=load64(hw+24);
                        }
                    }else {
                        let pnm=j_string(spec,"pivotName");
                        if m_eq(pnm,"bearing_pivot") {
                            let bmpn=j_string(spec,"bearingMpn");if !m_len(bmpn) {bmpn="bearing";}
                            let bcnt=j_integer(spec,"bearingCount");if bcnt<=0 {bcnt=1;}
                            cm_mrc_add_hw_req(hw_reqs,bmpn,bcnt);
                        }else if m_eq(pnm,"bushing_pivot") {
                            let bsh=j_string(spec,"bushingMpn");
                            if m_len(bsh) {cm_mrc_add_hw_req(hw_reqs,bsh,1);}
                        }else if m_eq(pnm,"shoulder_bolt") {
                            let fst=j_string(spec,"fastener");if !m_len(fst) {fst="shoulder";}
                            cm_mrc_add_hw_req(hw_reqs,fst,1);
                        }
                        let ret=j_string(spec,"retention");
                        if m_eq(ret,"nyloc_nut") {cm_mrc_add_hw_req(hw_reqs,"nut",1);}
                        else if m_eq(ret,"heat_set_insert") {cm_mrc_add_hw_req(hw_reqs,"insert",1);}
                        else if m_eq(ret,"e_clip") {cm_mrc_add_hw_req(hw_reqs,"e-clip",1);}
                        else if m_eq(ret,"snap_ring") {cm_mrc_add_hw_req(hw_reqs,"snap",1);}
                    }
                }
            }
        }
        c=load64(c+24);
    }
    if req_m2==0 && req_m25==0 && req_m3==0 && cg_j_count(hw_reqs)==0 {return 0;}
    let bom=cm_bom_build(project,asm_id);
    if !bom {return 0;}
    let have_m2=0;let have_m25=0;let have_m3=0;
    let it=pc_first(j_get(bom,"items"));
    while it {
        let nm=j_string(it,"name");let qty=j_integer(it,"quantity");
        if cm_mrc_str_has(nm,"M2.5") {have_m25=have_m25+qty;}
        else if cm_mrc_str_has(nm,"M2") && (cm_mrc_str_has(nm,"screw") || cm_mrc_str_has(nm,"bolt")) {have_m2=have_m2+qty;}
        else if cm_mrc_str_has(nm,"M3") && (cm_mrc_str_has(nm,"screw") || cm_mrc_str_has(nm,"bolt")) {have_m3=have_m3+qty;}
        it=load64(it+24);
    }
    let warns=0;
    if req_m2>have_m2 {
        cm_mrc_add_issue(issues,"warning","bom_fastener_shortage",
            m_cat("BOM has ",m_cat(m_int(have_m2),m_cat(" M2 screws, mechanical connections require ",m_int(req_m2)))),"","","");
        warns=warns+1;
    }
    if req_m25>have_m25 {
        cm_mrc_add_issue(issues,"warning","bom_fastener_shortage",
            m_cat("BOM has ",m_cat(m_int(have_m25),m_cat(" M2.5 screws, mechanical connections require ",m_int(req_m25)))),"","","");
        warns=warns+1;
    }
    if req_m3>have_m3 {
        cm_mrc_add_issue(issues,"warning","bom_fastener_shortage",
            m_cat("BOM has ",m_cat(m_int(have_m3),m_cat(" M3 screws, mechanical connections require ",m_int(req_m3)))),"","","");
        warns=warns+1;
    }
    let hr=pc_first(hw_reqs);
    while hr {
        let mat=j_string(hr,"match");let rqty=j_integer(hr,"qty");
        let have_hw=0;
        let bit=pc_first(j_get(bom,"items"));
        while bit {
            let bnm=j_string(bit,"name");
            let bmpn=j_string(bit,"part_number");
            if cm_mrc_str_has(bnm,mat) || cm_mrc_str_has(bmpn,mat) {
                have_hw=have_hw+j_integer(bit,"quantity");
            }
            bit=load64(bit+24);
        }
        if have_hw<rqty {
            cm_mrc_add_issue(issues,"warning","bom_joint_hardware_shortage",
                m_cat("BOM has ",m_cat(m_int(have_hw),m_cat(" matching '",m_cat(mat,m_cat("', rotating joints require ",m_int(rqty)))))),"","","");
            warns=warns+1;
        }
        hr=load64(hr+24);
    }
    return warns;
}

// Rigid motion preserves the original mesh. Share stationary bodies and
// transform only the moving triangles. The caller frees the owned subset.
fn cm_mrc_frame_bodies(base,initial,poses,owned) {
    if !base || !initial || !poses || cg_count(base)!=cg_count(poses) || cg_count(base)!=cg_count(initial) {
        return cg_fail("Expected one solid body per solved instance");
    }
    let frame=cg_array();let i=0;
    while i<cg_count(base) {
        let body=cg_at(base,i);let id=load64(body);
        let first=cg_at(initial,i);let row=cg_at(poses,i);
        if !m_eq(load64(first),id) {first=ca_find(initial,id);}
        if !m_eq(load64(row),id) {row=ca_find(poses,id);}
        if !first || !row || !load64(first+24) || !load64(row+24) {
            return cg_fail(m_cat("No pose for body ",id));
        }
        let p0=load64(first+24);let p=load64(row+24);
        if !cm_motion_pose_eq(p0,p) {
            body=cm_motion_transform_body(body,p0,p);
            if !body {return cg_fail(m_cat("Cannot pose body ",id));}
            if !cg_push(owned,body) {
                syscall(11,load64(body+16),load64(body+24),0,0,0,0);
                syscall(11,load64(body+32),load64(body+40),0,0,0,0);
                return 0;
            }
        }
        if !cg_push(frame,body) {return 0;}
        i=i+1;
    }
    return frame;
}

fn cm_mrc_sweep_cables(sdata,mech,asm_id,label,issues,col_rows,bodies,poses) {
    let hits=0;
    if mech {
        let min_bend_rule=cm_mrc_rule_nm(j_get(mech,"rules"),"minCableBendRadiusMm",6000000);
        if sdata {
            let instances=j_get(sdata,"instances");
            let pts=m_take(96*24);let tans=m_take(96*24);let stats=m_take(32);
            let c=pc_first(j_get(mech,"connections"));
            while c {
                if (!m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id)) && m_eq(j_string(c,"kind"),"cable") {
                    let cid_c=j_string(c,"cableInstanceId");
                    let is_flex=j_value(j_get(c,"flex"))!=0 || !m_len(cid_c);
                    if is_flex {
                        let ea=j_get(c,"a");let eb=j_get(c,"b");
                        let ia=pc_find(instances,j_string(ea,"instanceId"));
                        let ib=pc_find(instances,j_string(eb,"instanceId"));
                        if ia && ib {
                            let if_a=cm_mrc_find_iface(mech,j_string(ia,"partId"),j_string(ea,"interface"));
                            let if_b=cm_mrc_find_iface(mech,j_string(ib,"partId"),j_string(eb,"interface"));
                            if if_a && if_b {
                                let pa=cm_mrc_pose_for(poses,j_string(ia,"id"));
                                let pb=cm_mrc_pose_for(poses,j_string(ib,"id"));
                                if pa && pb {
                                    let npts=cm_cable_eval_curve(c,ia,ib,if_a,if_b,pa,pb,instances,0,0,poses,min_bend_rule,pts,tans,stats);
                                    let arc_nm=load64(stats);let min_r_nm=load64(stats+8);let taut_nm=load64(stats+16);
                                    let cname=j_string(c,"name");
                                    let na=j_string(ia,"name");if !m_len(na) {na=j_string(ia,"id");}
                                    let nb=j_string(ib,"name");if !m_len(nb) {nb=j_string(ib,"id");}
                                    let phys_len=0;
                                    if j_get(c,"lengthMm") {phys_len=cg_number(j_get(c,"lengthMm"));if cg_error || phys_len<=0 {cg_error=0;phys_len=0;}}
                                    if phys_len>0 && taut_nm>phys_len+100000 {
                                        cm_mrc_add_issue(issues,"error","cable_overstretched",
                                            m_cat(cname,m_cat(" (",m_cat(label,m_cat("): minimum taut length ",m_cat(cm_mrc_fmt_mm(taut_nm),m_cat(" exceeds lengthMm ",cm_mrc_fmt_mm(phys_len))))))),
                                            cname,na,nb);
                                        hits=hits+1;
                                    }else if j_get(c,"maxLengthMm") {
                                        let max_len=cg_number(j_get(c,"maxLengthMm"));
                                        if !cg_error && max_len>0 && arc_nm>max_len+100000 {
                                            cm_mrc_add_issue(issues,"error","cable_overstretched",
                                                m_cat(cname,m_cat(" (",m_cat(label,m_cat("): routed length ",m_cat(cm_mrc_fmt_mm(arc_nm),m_cat(" exceeds maxLengthMm ",cm_mrc_fmt_mm(max_len))))))),
                                                cname,na,nb);
                                            hits=hits+1;
                                        }
                                        cg_error=0;
                                    }
                                    let eff_bend=min_bend_rule;
                                    if j_get(c,"minBendRadiusMm") {
                                        let cb_r=cg_number(j_get(c,"minBendRadiusMm"));
                                        if !cg_error && cb_r>=0 {eff_bend=cb_r;}
                                        cg_error=0;
                                    }
                                    if eff_bend>0 && min_r_nm<eff_bend {
                                        cm_mrc_add_issue(issues,"error","cable_bend_radius",
                                            m_cat(cname,m_cat(" (",m_cat(label,m_cat("): minimum bend radius ",m_cat(cm_mrc_fmt_mm(min_r_nm),m_cat(" is below limit ",cm_mrc_fmt_mm(eff_bend))))))),
                                            cname,na,nb);
                                        hits=hits+1;
                                    }
                                    hits=hits+cm_mrc_check_cable_guides(sdata,c,poses,bodies,j_get(mech,"rules"),label,cname,na,nb,0,issues);
                                    if npts>=3 {
                                        let rad_nm=1100000;
                                        if !j_value(j_get(c,"ribbon")) && j_get(c,"diameterMm") {
                                            let d_nm=cg_number(j_get(c,"diameterMm"));
                                            if !cg_error && d_nm>0 {rad_nm=d_nm/2;}
                                            cg_error=0;
                                        }
                                        hits=hits+cm_mrc_check_flex_cable_bvh(c,pts,npts,rad_nm,bodies,label,issues,col_rows,j_string(ia,"id"),j_string(ib,"id"));
                                    }
                                }
                            }
                        }
                    }
                }
                c=load64(c+24);
            }
        }
    }
    return hits;
}

// Drive a private copy without invoking the editing API, which rebuilds the
// entire mesh at every intermediate edit.
fn cm_mrc_joint_sample(data,mid,value) {
    let mate=pc_find(j_get(data,"mates"),mid);
    if m_eq(j_string(mate,"type"),"prismatic") {
        let drive=j_get(mate,"electricDrive");
        if drive {return cm_slide_command(mate,j_string(drive,"controlId"),value);}
        // A slider's distance is measured along connector A's local Z.
        // Only this mate uses the displaced connector at this sample.
        let a=j_get(mate,"a");let connector=pc_connector(data,a);
        if !connector {return 0;}
        let pos=ca_point(pc_pose_frame(connector,"position"),cg_v(0,0,value));
        let copy=j_parse(j_encode(connector));let connectors=j_get(data,"connectors");
        let id=m_cat("sample-",m_int(pc_free_index(connectors,"sample-")));
        cg_j_set(copy,"id",j_text(id));cm_motion_set_vec_obj(copy,"position",pos);
        j_add(connectors,0,copy);cg_j_set(a,"connectorId",j_text(id));
        cg_j_set(mate,"sweepDistanceMm",cg_json_number(value));
        cg_j_set(mate,"type",j_text("fasten"));
    }else if !cm_couplings_set_deg_nm(data,mid,value) || !cm_couplings_solve_data(data,mid) {return 0;}
    return !cg_error;
}

fn cm_mrc_coupling_uses_mate(coup,mid) {
    if !coup || !m_len(mid) {return 0;}
    if m_eq(j_string(coup,"masterMateId"),mid) {return 1;}
    if m_eq(j_string(coup,"slaveMateId"),mid) {return 1;}
    if m_eq(j_string(coup,"inputMateId"),mid) {return 1;}
    if m_eq(j_string(coup,"couplerMateId"),mid) {return 1;}
    if m_eq(j_string(coup,"outputMateId"),mid) {return 1;}
    return 0;
}

fn cm_mrc_probe_revolute_side(if_x,bx,px,hx,nx,rx,radial,bore_dia,eff_min_wall,issues,cname) {
    if m_eq(radial,"bearing_pocket") || m_eq(radial,"bore_and_shaft") {
        if m_eq(rx,"bore") || m_eq(rx,"clearance") || m_eq(rx,"thru") {
            let errs=0;
            if bx {errs=errs+cm_mrc_probe_host_holes(bx,if_x,px,hx,eff_min_wall,issues,cname,nx,1);}
            if bore_dia>0 && m_eq(rx,"bore") {
                let hdia=cg_number(j_get(if_x,"holeDiameterMm"));
                if !cg_error && hdia>0 && hdia+100000<bore_dia {
                    cm_mrc_add_issue(issues,"error","bore_undersized",
                        m_cat(cname,m_cat(": bore hole on ",m_cat(nx," is smaller than required boreDiaMm"))),cname,nx,"");
                    errs=errs+1;
                }
                cg_error=0;
            }
            return errs;
        }
        if (m_eq(rx,"threaded") || m_eq(rx,"insert") || m_eq(rx,"boss") || m_eq(rx,"shaft")) && bx {
            return cm_mrc_probe_target_material(bx,if_x,px,hx,issues,cname,nx);
        }
    }else if m_eq(radial,"integrated_boss") {
        if (m_eq(rx,"bore") || m_eq(rx,"clearance") || m_eq(rx,"thru")) && bx {
            return cm_mrc_probe_host_holes(bx,if_x,px,hx,eff_min_wall,issues,cname,nx,1);
        }
        if (m_eq(rx,"boss") || m_eq(rx,"shaft") || m_eq(rx,"threaded") || m_eq(rx,"insert")) && bx {
            return cm_mrc_probe_target_material(bx,if_x,px,hx,issues,cname,nx);
        }
    }
    return 0;
}

fn cm_mrc_check_revolute_joint(data,mech,asm_id,c,ia,ib,if_a,if_b,pa,pb,ba,bb,ha,hb,gap_nm,min_wall,issues,cname,na,nb,warn_out) {
    let spec=cm_mrc_resolve_pivot_spec(mech,c);
    let valid=j_integer(spec,"valid");
    if valid==0 {
        cm_mrc_add_issue(issues,"error","missing_pivot_strategy",
            m_cat(cname,": revolute_joint requires 'pivot' strategy or custom joint type"),cname,na,nb);
        return 1;
    }
    if valid<0 {
        cm_mrc_add_issue(issues,"error","unknown_joint_type",
            m_cat(cname,m_cat(": unknown pivot joint type '",m_cat(j_string(spec,"pivotName"),"'"))),cname,na,nb);
        return 1;
    }

    let c_errs=0;
    let abs_gap=cg_abs(gap_nm);
    let min_cl=cg_number(j_get(spec,"minClearanceMm"));if cg_error {cg_error=0;min_cl=150000;}
    let max_gap=cg_number(j_get(spec,"maxGapMm"));if cg_error {cg_error=0;max_gap=1000000;}
    let allow_zero=j_value(j_get(spec,"allowZeroGap"))!=0;
    let flanged=j_value(j_get(spec,"flanged"))!=0;

    if abs_gap>max_gap {
        cm_mrc_add_issue(issues,"error","unbridged_pivot_gap",
            m_cat(cname,m_cat(": axial pivot gap exceeds maxGapMm between ",m_cat(na,m_cat(" and ",nb)))),cname,na,nb);
        c_errs=c_errs+1;
    }
    if !allow_zero && !flanged && min_cl>0 && abs_gap<min_cl {
        cm_mrc_add_issue(issues,"error","pivot_pinch_risk",
            m_cat(cname,m_cat(": axial clearance below minClearanceMm (pinch risk) between ",m_cat(na,m_cat(" and ",nb)))),cname,na,nb);
        c_errs=c_errs+1;
    }

    let ret=j_string(spec,"retention");
    if !m_len(ret) || m_eq(ret,"none") {
        cm_mrc_add_issue(issues,"error","missing_axial_retention",
            m_cat(cname,": revolute_joint requires axial retention (e.g. nyloc_nut, heat_set_insert, e_clip, captive_print)"),cname,na,nb);
        c_errs=c_errs+1;
    }

    let radial=j_string(spec,"radial");
    let bore_dia=cg_number(j_get(spec,"boreDiaMm"));if cg_error {cg_error=0;bore_dia=0;}
    let eff_min_wall=cg_number(j_get(spec,"minWallMm"));
    if cg_error || eff_min_wall<=0 {cg_error=0;eff_min_wall=min_wall;}
    let ra=j_string(if_a,"role");let rb=j_string(if_b,"role");
    c_errs=c_errs+cm_mrc_probe_revolute_side(if_a,ba,pa,ha,na,ra,radial,bore_dia,eff_min_wall,issues,cname);
    c_errs=c_errs+cm_mrc_probe_revolute_side(if_b,bb,pb,hb,nb,rb,radial,bore_dia,eff_min_wall,issues,cname);

    let shear=j_string(spec,"shear");
    let bcnt=j_integer(spec,"bearingCount");if bcnt<=0 {bcnt=1;}
    if m_eq(shear,"single") && bcnt<2 {
        let hub_if=0;
        if m_eq(rb,"bore") || m_eq(rb,"clearance") || m_eq(rb,"thru") {hub_if=if_b;}
        else if m_eq(ra,"bore") || m_eq(ra,"clearance") || m_eq(ra,"thru") {hub_if=if_a;}
        if hub_if {
            let hub_t=cg_number(j_get(hub_if,"thicknessMm"));if cg_error {cg_error=0;hub_t=0;}
            let eff_d=bore_dia;
            if eff_d<=0 {eff_d=cg_number(j_get(hub_if,"holeDiameterMm"));if cg_error {cg_error=0;eff_d=0;}}
            let min_ratio=cg_number(j_get(spec,"minHubRatio"));if cg_error || min_ratio<=0 {cg_error=0;min_ratio=800000;}
            if hub_t>0 && eff_d>0 && hub_t*1000<eff_d*(min_ratio/1000) {
                cm_mrc_add_issue(issues,"warning","cantilever_pivot_wobble",
                    m_cat(cname,": single-shear pivot hub is thin relative to bore diameter; consider double-shear clevis or 2 spaced bearings"),cname,na,nb);
                store64(warn_out,load64(warn_out)+1);
            }
        }
    }

    let id_a=j_string(ia,"id");let id_b=j_string(ib,"id");
    let rm=cm_geo_linked_mate(data,c,"revolute");
    if rm {
        let rmid=j_string(rm,"id");
        let has_act=0;
        let act=pc_first(j_get(data,"actuators"));
        while act {
            if m_eq(j_string(act,"mateId"),rmid) {has_act=1;}
            act=load64(act+24);
        }
        let has_coup=0;
        let coup=pc_first(j_get(data,"couplings"));
        while coup {
            if cm_mrc_coupling_uses_mate(coup,rmid) {has_coup=1;}
            coup=load64(coup+24);
        }
        let has_horn=0;
        let hc=pc_first(j_get(mech,"connections"));
        while hc {
            if (!m_len(asm_id) || m_eq(j_string(hc,"assemblyId"),asm_id)) && m_eq(j_string(hc,"kind"),"horn_drive") {
                let hia=j_string(j_get(hc,"a"),"instanceId");
                let hib=j_string(j_get(hc,"b"),"instanceId");
                if m_eq(hia,id_a) || m_eq(hib,id_a) || m_eq(hia,id_b) || m_eq(hib,id_b) {has_horn=1;}
            }
            hc=load64(hc+24);
        }
        let pnm=j_string(spec,"pivotName");
        let drv=j_string(spec,"drive");
        if has_act && !has_horn && !m_eq(pnm,"servo_direct")
            && !m_eq(drv,"horn_drive") && !m_eq(drv,"spline")
            && !m_eq(drv,"d_shaft") && !m_eq(drv,"keyed_hub") && !m_eq(drv,"custom") {
            cm_mrc_add_issue(issues,"warning","missing_torque_coupling",
                m_cat(cname,": actuated revolute joint lacks physical torque coupling (horn_drive, spline, d_shaft, keyed_hub)"),cname,na,nb);
            store64(warn_out,load64(warn_out)+1);
        }else if !has_act && !has_coup && !m_len(drv) {
            cm_mrc_add_issue(issues,"warning","undriven_revolute",
                m_cat(cname,": revolute joint has no actuator, coupling, or declared drive mode (e.g. passive)"),cname,na,nb);
            store64(warn_out,load64(warn_out)+1);
        }
    }
    return c_errs;
}

fn cm_mrc_collect_joint_types(mech) {
    let out=j_array();
    if mech {
        let jt=pc_first(j_get(mech,"jointTypes"));
        while jt {
            let nm=j_string(jt,"name");
            let dummy=j_object();cg_j_text(dummy,"pivot",nm);
            let sp=cm_mrc_resolve_pivot_spec(mech,dummy);
            cg_j_text(sp,"id",j_string(jt,"id"));
            cg_j_text(sp,"name",nm);
            j_add(sp,"builtin",j_new(5,0));
            let rn=j_string(jt,"retentionNote");
            if m_len(rn) {cg_j_text(sp,"retentionNote",rn);}
            j_add(out,0,sp);
            jt=load64(jt+24);
        }
    }
    let presets=cg_array();
    cg_push(presets,"bearing_pivot");cg_push(presets,"bushing_pivot");
    cg_push(presets,"shoulder_bolt");cg_push(presets,"clevis_pin");
    cg_push(presets,"servo_direct");cg_push(presets,"print_in_place");
    cg_push(presets,"living_hinge");
    let i=0;
    while i<cg_count(presets) {
        let nm=cg_at(presets,i);
        let dummy=j_object();cg_j_text(dummy,"pivot",nm);
        let sp=cm_mrc_resolve_pivot_spec(0,dummy);
        cg_j_text(sp,"id",m_cat("preset-",nm));
        cg_j_text(sp,"name",nm);
        j_add(sp,"builtin",j_new(5,1));
        j_add(out,0,sp);
        i=i+1;
    }
    return out;
}

fn cm_mrc_graph_depth_set(dmap,id,d) {
    if !m_len(id) {return 0;}
    let cur=j_get(dmap,id);
    if cur {
        if j_value(cur)>d {cg_j_int(dmap,id,d);}
        return 0;
    }
    cg_j_int(dmap,id,d);
    return 1;
}

fn cm_mrc_graph_depth_get(dmap,id) {
    if !m_len(id) {return -1;}
    let cur=j_get(dmap,id);
    if !cur {return -1;}
    return j_value(cur);
}

fn cm_mrc_graph_mark_set(smap,id) {
    if !m_len(id) {return 0;}
    cg_j_int(smap,id,1);
    return 1;
}

fn cm_mrc_graph_mark_has(smap,id) {
    if !m_len(id) {return 0;}
    return j_get(smap,id)!=0;
}

fn cm_mrc_build_graph(data,mech,asm_id,conn_rows,issues,rules,req_phys) {
    let g=j_object();
    let gnodes=j_array();
    let gedges=j_array();
    let instances=j_get(data,"instances");

    // 1. Compute grounded & BFS depth
    let dmap=j_object();
    let inst=pc_first(instances);
    while inst {
        if j_value(j_get(inst,"grounded")) {cm_mrc_graph_depth_set(dmap,j_string(inst,"id"),0);}
        inst=load64(inst+24);
    }
    let wm=pc_first(j_get(data,"mates"));
    while wm {
        let ia=j_string(j_get(wm,"a"),"instanceId");
        let ib=j_string(j_get(wm,"b"),"instanceId");
        if !m_len(ia) && m_len(ib) {cm_mrc_graph_depth_set(dmap,ib,0);}
        else if !m_len(ib) && m_len(ia) {cm_mrc_graph_depth_set(dmap,ia,0);}
        wm=load64(wm+24);
    }
    let changed=1;
    while changed {
        changed=0;
        if !req_phys {
            let m=pc_first(j_get(data,"mates"));
            while m {
                let ia=j_string(j_get(m,"a"),"instanceId");
                let ib=j_string(j_get(m,"b"),"instanceId");
                if m_len(ia) && m_len(ib) {
                    let da=cm_mrc_graph_depth_get(dmap,ia);
                    let db=cm_mrc_graph_depth_get(dmap,ib);
                    if da>=0 && (db<0 || db>da+1) {cm_mrc_graph_depth_set(dmap,ib,da+1);changed=1;}
                    else if db>=0 && (da<0 || da>db+1) {cm_mrc_graph_depth_set(dmap,ia,db+1);changed=1;}
                }
                m=load64(m+24);
            }
        }
        if mech {
            let c=pc_first(j_get(mech,"connections"));
            while c {
                if (!m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id)) && !m_eq(j_string(c,"kind"),"cable") {
                    let ia=j_string(j_get(c,"a"),"instanceId");
                    let ib=j_string(j_get(c,"b"),"instanceId");
                    let da=cm_mrc_graph_depth_get(dmap,ia);
                    let db=cm_mrc_graph_depth_get(dmap,ib);
                    if da>=0 && (db<0 || db>da+1) {cm_mrc_graph_depth_set(dmap,ib,da+1);changed=1;}
                    else if db>=0 && (da<0 || da>db+1) {cm_mrc_graph_depth_set(dmap,ia,db+1);changed=1;}
                }
                c=load64(c+24);
            }
        }
    }

    // 2. Collect edge list & mark participating/kinematic/error nodes
    let used_nodes=j_object();
    let kin_nodes=j_object();
    let err_nodes=j_object();
    let warn_nodes=j_object();

    let cr=pc_first(conn_rows);
    let cidx=0;
    while cr {
        let aid=j_string(cr,"aId");let bid=j_string(cr,"bId");
        let kd=j_string(cr,"kind");
        let piv=j_string(cr,"pivot");
        let st=j_string(cr,"status");
        if m_len(aid) {cm_mrc_graph_mark_set(used_nodes,aid);}
        if m_len(bid) {cm_mrc_graph_mark_set(used_nodes,bid);}
        if m_eq(kd,"revolute_joint") || m_eq(kd,"prismatic_joint") || m_eq(kd,"horn_drive") {
            cm_mrc_graph_mark_set(kin_nodes,aid);
            cm_mrc_graph_mark_set(kin_nodes,bid);
        }
        if m_eq(st,"failed") {
            cm_mrc_graph_mark_set(err_nodes,aid);
            cm_mrc_graph_mark_set(err_nodes,bid);
        }
        if m_len(aid) && m_len(bid) {
            let e=j_object();
            cg_j_int(e,"connIndex",cidx);
            cg_j_text(e,"name",j_string(cr,"name"));
            cg_j_text(e,"kind",kd);
            if m_len(piv) {cg_j_text(e,"pivot",piv);}
            cg_j_text(e,"status",st);
            cg_j_text(e,"aId",aid);cg_j_text(e,"bId",bid);
            cg_j_text(e,"aName",j_string(cr,"a"));cg_j_text(e,"bName",j_string(cr,"b"));
            let lbl=kd;
            if m_len(piv) {lbl=piv;}
            cg_j_text(e,"label",lbl);
            j_add(gedges,0,e);
        }
        cidx=cidx+1;
        cr=load64(cr+24);
    }

    // Couplings as purple kinematic edges
    let coup=pc_first(j_get(data,"couplings"));
    while coup {
        let ctype=j_string(coup,"type");
        let mid1="";let mid2="";
        if m_eq(ctype,"gear") {mid1=j_string(coup,"masterMateId");mid2=j_string(coup,"slaveMateId");}
        else {mid1=j_string(coup,"inputMateId");mid2=j_string(coup,"outputMateId");}
        let m1=pc_find(j_get(data,"mates"),mid1);
        let m2=pc_find(j_get(data,"mates"),mid2);
        if m1 && m2 {
            let aid=j_string(j_get(m1,"b"),"instanceId");
            let bid=j_string(j_get(m2,"b"),"instanceId");
            if m_len(aid) && m_len(bid) {
                cm_mrc_graph_mark_set(used_nodes,aid);cm_mrc_graph_mark_set(used_nodes,bid);
                cm_mrc_graph_mark_set(kin_nodes,aid);cm_mrc_graph_mark_set(kin_nodes,bid);
                let ia=pc_find(instances,aid);let ib=pc_find(instances,bid);
                let anm=aid;if ia && m_len(j_string(ia,"name")) {anm=j_string(ia,"name");}
                let bnm=bid;if ib && m_len(j_string(ib,"name")) {bnm=j_string(ib,"name");}
                let e=j_object();
                cg_j_int(e,"connIndex",-1);
                cg_j_text(e,"name",j_string(coup,"name"));
                cg_j_text(e,"kind","coupling");
                cg_j_text(e,"couplingType",ctype);
                cg_j_text(e,"status","passed");
                cg_j_text(e,"aId",aid);cg_j_text(e,"bId",bid);
                cg_j_text(e,"aName",anm);cg_j_text(e,"bName",bnm);
                cg_j_text(e,"label",m_cat("coupling: ",ctype));
                j_add(gedges,0,e);
            }
        }
        coup=load64(coup+24);
    }

    // Use the same joint coverage test as the diagnostic report.
    let rm=pc_first(j_get(data,"mates"));
    while rm {
        let type=j_string(rm,"type");let slide=m_eq(type,"prismatic");
        if (slide || m_eq(type,"revolute")) && !j_value(j_get(rm,"suppressed")) {
            let rule="checkRevoluteJoints";if slide {rule="checkPrismaticJoints";}
            let required=cm_mrc_rule_bool(rules,rule,0);
            let rmid=j_string(rm,"id");
            let ma=j_string(j_get(rm,"a"),"instanceId");
            let mb=j_string(j_get(rm,"b"),"instanceId");
            let covered=cm_geo_joint_connection(data,mech,asm_id,rm,m_cat(type,"_joint"));
            if !covered && m_len(ma) && m_len(mb) {
                cm_mrc_graph_mark_set(used_nodes,ma);cm_mrc_graph_mark_set(used_nodes,mb);
                cm_mrc_graph_mark_set(kin_nodes,ma);cm_mrc_graph_mark_set(kin_nodes,mb);
                let ia=pc_find(instances,ma);let ib=pc_find(instances,mb);
                let anm=ma;if ia && m_len(j_string(ia,"name")) {anm=j_string(ia,"name");}
                let bnm=mb;if ib && m_len(j_string(ib,"name")) {bnm=j_string(ib,"name");}
                let e=j_object();
                cg_j_int(e,"connIndex",-1);
                let rnm=j_string(rm,"name");if !m_len(rnm) {rnm=rmid;}
                cg_j_text(e,"name",rnm);
                cg_j_text(e,"kind",m_cat("bare_",type));
                let bst="warning";if required {bst="failed";}
                cg_j_text(e,"status",bst);
                cg_j_text(e,"aId",ma);cg_j_text(e,"bId",mb);
                cg_j_text(e,"aName",anm);cg_j_text(e,"bName",bnm);
                cg_j_text(e,"label",m_cat("unbacked ",type));
                j_add(gedges,0,e);
                if required {cm_mrc_graph_mark_set(err_nodes,mb);}
                else {cm_mrc_graph_mark_set(warn_nodes,mb);}
            }
        }
        rm=load64(rm+24);
    }

    // Mark unsupported/error/warning instances from issues
    let iss=pc_first(issues);
    while iss {
        let sev=j_string(iss,"severity");
        let ina=j_string(iss,"instanceA");let inb=j_string(iss,"instanceB");
        let ic=j_string(iss,"code");
        let iinst=pc_first(instances);
        while iinst {
            let iid=j_string(iinst,"id");
            let inm=j_string(iinst,"name");
            if (m_len(ina) && (m_eq(ina,iid) || m_eq(ina,inm))) || (m_len(inb) && (m_eq(inb,iid) || m_eq(inb,inm))) {
                if m_eq(ic,"unsupported_part") {cm_mrc_graph_mark_set(used_nodes,iid);}
                if m_eq(sev,"error") {cm_mrc_graph_mark_set(err_nodes,iid);}
                else {cm_mrc_graph_mark_set(warn_nodes,iid);}
            }
            iinst=load64(iinst+24);
        }
        iss=load64(iss+24);
    }

    inst=pc_first(instances);
    while inst {
        let iid=j_string(inst,"id");
        let dep=cm_mrc_graph_depth_get(dmap,iid);
        let is_gnd=j_value(j_get(inst,"grounded"))!=0 || dep==0;
        if is_gnd || cm_mrc_graph_mark_has(used_nodes,iid) {
            let nm=j_string(inst,"name");if !m_len(nm) {nm=iid;}
            let nd=j_object();
            cg_j_text(nd,"id",iid);
            cg_j_text(nd,"name",nm);
            cg_j_int(nd,"depth",dep);
            j_add(nd,"grounded",j_new(5,is_gnd));
            j_add(nd,"supported",j_new(5,dep>=0));
            j_add(nd,"isKinematic",j_new(5,cm_mrc_graph_mark_has(kin_nodes,iid)));
            j_add(nd,"hasError",j_new(5,cm_mrc_graph_mark_has(err_nodes,iid)));
            j_add(nd,"hasWarning",j_new(5,cm_mrc_graph_mark_has(warn_nodes,iid)));
            j_add(gnodes,0,nd);
        }
        inst=load64(inst+24);
    }
    j_add(g,"nodes",gnodes);
    j_add(g,"edges",gedges);
    return g;
}

fn cm_mrc_req_cache_clear(req_cache) {
    if !req_cache {return 0;}
    let off=8;
    while off<=48 {
        let snap=load64(req_cache+off);
        if snap {cad_text_drop(snap);}
        off=off+8;
    }
    let fbuf=load64(req_cache+96);let flen=load64(req_cache+104);
    if fbuf>0 && flen>0 {syscall(11,fbuf,flen,0,0,0,0);}
    cad_clear_bytes(req_cache,128);
    return 0;
}

fn cm_mrc_req_cache_free(req_cache) {
    if !req_cache {return 0;}
    cm_mrc_req_cache_clear(req_cache);
    syscall(11,req_cache,128,0,0,0,0);
    return 0;
}

fn cm_mrc_run(project,asm_wanted,sweep_joints,anim_name,samples,policy,mesh) {
    return cm_mrc_run_cached(project,asm_wanted,sweep_joints,anim_name,samples,policy,mesh,0,0,0);
}

fn cm_mrc_run_cached(project,asm_wanted,sweep_joints,anim_name,samples,policy,mesh,pre_bodies,pre_poses,req_cache) {
    let asm=cm_mrc_find_asm(project,asm_wanted);
    let res=j_object();
    if !asm {
        cg_j_text(res,"status","error");
        cg_j_int(res,"errorCount",1);cg_j_int(res,"warningCount",0);
        cg_j_int(res,"checkedConnections",0);cg_j_int(res,"passedConnections",0);
        cg_j_int(res,"collisionCount",0);
        let issues=j_array();
        cm_mrc_add_issue(issues,"error","no_assembly","No assembly found for MRC check","","","");
        j_add(res,"issues",issues);
        j_add(res,"connections",j_array());
        j_add(res,"collisions",j_array());
        return res;
    }

    let asm_id=j_string(asm,"id");
    let data=j_get(asm,"data");
    let mech=cm_mrc_mechanical(project);
    let rules=cm_geo_rules(project,policy);
    let seat_tol=cm_mrc_rule_nm(rules,"seatingToleranceMm",500000);
    let align_tol=cm_mrc_rule_nm(rules,"alignmentToleranceMm",350000);
    let min_wall=cm_mrc_rule_nm(rules,"minWallMm",800000);
    let chk_sup=cm_mrc_rule_bool(rules,"checkSupport",1);
    let chk_phys_contact=cm_mrc_rule_bool(rules,"checkPhysicalContact",1);
    let max_contact_gap_nm=cm_mrc_rule_nm(rules,"maxContactGapMm",2000000);
    let chk_bom=cm_mrc_rule_bool(rules,"checkBom",1);
    let req_phys=cm_mrc_rule_bool(rules,"requirePhysicalConnections",0);
    let chk_cables=cm_mrc_rule_bool(rules,"checkCables",0);
    let min_bend_rule=cm_mrc_rule_nm(rules,"minCableBendRadiusMm",6000000);

    let issues=j_array();
    let conn_rows=j_array();
    let col_rows=j_array();
    let floating_rows=j_array();
    let checked_conns=0;let passed_conns=0;let floating_cnt=0;let checked_pairs=0;
    let warn_ptr=m_take(8);store64(warn_ptr,0);
    let col_hits_ptr=m_take(8);store64(col_hits_ptr,0);

    let owns_bodies=!(pre_bodies && pre_poses);
    let bodies=pre_bodies;
    let poses=pre_poses;
    let instances=j_get(data,"instances");
    if owns_bodies {
        let posed_doc=project;
        if !mesh || cad_project_item(project)!=asm {
            posed_doc=j_parse(j_encode(project));
            cg_j_set(posed_doc,"selectedPath",pc_item_path_json(j_get(posed_doc,"items"),asm_id));
            mesh=cad_project_mesh(posed_doc);
        }
        bodies=cm_mrc_build_bodies(posed_doc,mesh);
        if bodies && !cg_error {
            poses=pc_assembly_poses(data);
        }
    }
    // Never use an absent transform as the world origin, or report a
    // successful pair scan after only a prefix of the bodies was indexed.
    let n_instances=cg_j_count(instances);
    let ready=!cg_error && n_instances && cg_count(bodies)==n_instances && cg_count(poses)==n_instances;
    if !ready {
        let detail="MRC needs one evaluated solid and pose per assembly occurrence";
        if cg_error {detail=cg_error;}
        else if mesh && m_len(j_string(mesh,"error")) {detail=j_string(mesh,"error");}
        if owns_bodies {cm_mrc_free_bodies(bodies);}
        cg_begin();
        cm_mrc_add_issue(issues,"error","missing_geometry",detail,"","","");
        cg_j_text(res,"status","failed");
        cg_j_int(res,"errorCount",1);cg_j_int(res,"warningCount",0);
        cg_j_int(res,"checkedConnections",0);cg_j_int(res,"passedConnections",0);
        cg_j_int(res,"checkedPairs",0);cg_j_int(res,"collisionCount",0);
        cg_j_int(res,"floatingCount",0);cg_j_int(res,"clearanceCount",0);
        j_add(res,"issues",issues);j_add(res,"connections",conn_rows);
        j_add(res,"collisions",col_rows);j_add(res,"floating",floating_rows);
        if sweep_joints || m_len(anim_name) {j_add(res,"sweepComplete",j_new(5,0));}
        return res;
    }

    let threads=cm_thread_map(bodies,data,poses,mech,asm_id);
    let cache_ok=req_cache && !pc_first(j_get(rules,"checks"));
    let rules_key=0;let cache_hit=0;
    if cache_ok {
        rules_key=j_encode(rules);
        if load64(req_cache) && load64(req_cache+8) && m_eq(load64(req_cache+8)+24,rules_key) {
            cache_hit=1;
        }
    }
    let plan=0;
    if cache_hit {
        issues=j_parse(load64(req_cache+16)+24);
        conn_rows=j_parse(load64(req_cache+24)+24);
        col_rows=j_parse(load64(req_cache+32)+24);
        floating_rows=j_parse(load64(req_cache+40)+24);
        j_add(res,"jointCoverage",j_parse(load64(req_cache+48)+24));
        j_add(res,"checks",j_array());
        checked_conns=load64(req_cache+56);
        passed_conns=load64(req_cache+64);
        checked_pairs=load64(req_cache+72);
        floating_cnt=load64(req_cache+80);
        cg_j_int(res,"cableConnections",load64(req_cache+88));
        cg_begin();
        plan=m_take(80);cad_clear_bytes(plan,80);store64(plan+72,threads);
        let n=load64(req_cache+112);
        let rows=m_take(n*8);
        let fbuf=load64(req_cache+96);let off=0;let fi=0;
        while fi<n {
            let row=m_take(n-fi);m_copy(row,fbuf+off,n-fi);
            store64(rows+fi*8,row);off=off+n-fi;fi=fi+1;
        }
        store64(plan,bodies);store64(plan+8,rows);store64(plan+32,cg_array());
        if j_get(rules,"minClearanceMm") {store64(plan+16,cg_number(j_get(rules,"minClearanceMm")));}
        if j_get(rules,"toleranceMm") {store64(plan+24,cg_number(j_get(rules,"toleranceMm")));}
        store64(plan+64,cm_geo_fixed_groups(plan,data,0));
    }else {
    // 1. Check all declared mechanical connections (MRC-L + MRC-P probes)
    if mech {
        let c=pc_first(j_get(mech,"connections"));
        while c {
            let cid_asm=j_string(c,"assemblyId");
            if !m_len(cid_asm) || m_eq(cid_asm,asm_id) {
                checked_conns=checked_conns+1;
                let cname=j_string(c,"name");
                let ckind=j_string(c,"kind");
                let ea=j_get(c,"a");let eb=j_get(c,"b");
                let ia=pc_find(instances,j_string(ea,"instanceId"));
                let ib=pc_find(instances,j_string(eb,"instanceId"));
                let c_errs=0;
                let na="";let nb="";
                let has_gap=0;let abs_gap_nm=0;let max_gap_nm=seat_tol;
                let hca_cnt=0;let th_lbl="";let r_spec=0;let engagement=0;
                let has_cable_dist=0;let cable_dist_nm=0;let cable_arc_nm=0;let cable_bend_nm=0;let cable_taut_nm=0;let cable_ctype="";
                if !ia || !ib {
                    cm_mrc_add_issue(issues,"error","missing_instance",m_cat(cname,": instance not found"),cname,"","");
                    c_errs=c_errs+1;
                }else {
                    na=j_string(ia,"name");if !m_len(na) {na=j_string(ia,"id");}
                    nb=j_string(ib,"name");if !m_len(nb) {nb=j_string(ib,"id");}
                    let if_a=cm_mrc_find_iface(mech,j_string(ia,"partId"),j_string(ea,"interface"));
                    let if_b=cm_mrc_find_iface(mech,j_string(ib,"partId"),j_string(eb,"interface"));
                    if !if_a || !if_b {
                        cm_mrc_add_issue(issues,"error","missing_interface",m_cat(cname,": referenced mount interface missing"),cname,na,nb);
                        c_errs=c_errs+1;
                    }else if m_eq(ckind,"thread_engagement") {
                        th_lbl=j_string(if_a,"thread");hca_cnt=1;
                        let idx=cm_geo_index(bodies,j_string(ea,"instanceId"));
                        let reason="Missing thread geometry";
                        if idx>=0 && threads {
                            let row=threads+idx*32;
                            if load64(row+8) {reason=load64(row+8);}
                            else if load64(row) {reason=0;engagement=load64(row+16);}
                        }
                        if reason {
                            cm_mrc_add_issue(issues,"error","invalid_thread_engagement",m_cat(cname,m_cat(": ",reason)),cname,na,nb);
                            c_errs=c_errs+1;
                        }
                    }else if m_eq(ckind,"cable") {
                        let pa=cm_mrc_pose_for(poses,j_string(ia,"id"));
                        let pb=cm_mrc_pose_for(poses,j_string(ib,"id"));
                        let dist_ptr=m_take(8);store64(dist_ptr,0);
                        let arc_ptr=m_take(8);store64(arc_ptr,0);
                        let bend_ptr=m_take(8);store64(bend_ptr,0);
                        let taut_ptr=m_take(8);store64(taut_ptr,0);
                        c_errs=c_errs+cm_mrc_check_cable_conn(data,mech,c,ia,ib,if_a,if_b,pa,pb,poses,bodies,issues,col_rows,cname,na,nb,warn_ptr,col_hits_ptr,min_bend_rule,dist_ptr,arc_ptr,bend_ptr,taut_ptr);
                        has_cable_dist=1;cable_dist_nm=load64(dist_ptr);cable_arc_nm=load64(arc_ptr);cable_bend_nm=load64(bend_ptr);cable_taut_nm=load64(taut_ptr);
                        cable_ctype=j_string(if_a,"connectorType");
                        if !m_len(cable_ctype) {cable_ctype=j_string(if_b,"connectorType");}
                        if !m_len(cable_ctype) {cable_ctype=j_string(c,"connectorType");}
                    }else {
                        let th_a=j_string(if_a,"thread");let th_b=j_string(if_b,"thread");
                        if m_len(th_a) {th_lbl=th_a;} else if m_len(th_b) {th_lbl=th_b;}
                        if m_len(th_a) && m_len(th_b) && !m_eq(th_a,th_b) {
                            cm_mrc_add_issue(issues,"error","thread_mismatch",
                                m_cat(cname,m_cat(": thread mismatch ",m_cat(th_a,m_cat(" vs ",th_b)))),cname,na,nb);
                            c_errs=c_errs+1;
                        }
                        let ra=j_string(if_a,"role");let rb=j_string(if_b,"role");
                        if (m_eq(ra,"threaded") && m_eq(rb,"threaded")) || (m_eq(ra,"insert") && m_eq(rb,"insert")) {
                            cm_mrc_add_issue(issues,"error","role_incompatible",
                                m_cat(cname,": both interfaces are threaded/insert without a clearance side"),cname,na,nb);
                            c_errs=c_errs+1;
                        }
                        let hca=cg_j_count(j_get(if_a,"holes"));let hcb=cg_j_count(j_get(if_b,"holes"));
                        hca_cnt=hca;if hcb>hca_cnt {hca_cnt=hcb;}
                        if hca>0 && hcb>0 && hca!=hcb {
                            cm_mrc_add_issue(issues,"error","hole_count_mismatch",
                                m_cat(cname,m_cat(": hole count mismatch (",m_cat(m_int(hca),m_cat(" vs ",m_cat(m_int(hcb),")"))))),cname,na,nb);
                            c_errs=c_errs+1;
                        }

                        // Physical 3D geometry & mesh probing
                        let pa=cm_mrc_pose_for(poses,j_string(ia,"id"));
                        let pb=cm_mrc_pose_for(poses,j_string(ib,"id"));
                        let ba=cm_mrc_find_body(bodies,j_string(ia,"id"));
                        let bb=cm_mrc_find_body(bodies,j_string(ib,"id"));
                        let wa=cm_mrc_world_dir(pa,cg_number(j_get(j_get(if_a,"axis"),"x")),cg_number(j_get(j_get(if_a,"axis"),"y")),cg_number(j_get(j_get(if_a,"axis"),"z")));
                        let wb=cm_mrc_world_dir(pb,cg_number(j_get(j_get(if_b,"axis"),"x")),cg_number(j_get(j_get(if_b,"axis"),"y")),cg_number(j_get(j_get(if_b,"axis"),"z")));
                        let dot=cg_abs((load64(wa)*load64(wb)+load64(wa+8)*load64(wb+8)+load64(wa+16)*load64(wb+16))/1000000);
                        if dot<985000 {
                            cm_mrc_add_issue(issues,"error","axis_misaligned",
                                m_cat(cname,m_cat(": mount axes not parallel between ",m_cat(na,m_cat(" and ",nb)))),cname,na,nb);
                            c_errs=c_errs+1;
                        }
                        let oa=cm_mrc_world_pt(pa,cg_number(j_get(j_get(if_a,"origin"),"x")),cg_number(j_get(j_get(if_a,"origin"),"y")),cg_number(j_get(j_get(if_a,"origin"),"z")));
                        let ob=cm_mrc_world_pt(pb,cg_number(j_get(j_get(if_b,"origin"),"x")),cg_number(j_get(j_get(if_b,"origin"),"y")),cg_number(j_get(j_get(if_b,"origin"),"z")));
                        let gap_nm=((load64(ob)-load64(oa))*load64(wa)+(load64(ob+8)-load64(oa+8))*load64(wa+8)+(load64(ob+16)-load64(oa+16))*load64(wa+16))/1000000;
                        has_gap=1;abs_gap_nm=cg_abs(gap_nm);
                        let ha=cm_mrc_world_holes(if_a,pa);
                        let hb=cm_mrc_world_holes(if_b,pb);
                        if hca>0 && hcb>0 {
                            c_errs=c_errs+cm_mrc_check_hole_alignment(ha,hb,align_tol,issues,cname,na,nb);
                        }
                        if m_eq(ckind,"revolute_joint") {
                            r_spec=cm_mrc_resolve_pivot_spec(mech,c);
                            c_errs=c_errs+cm_mrc_check_revolute_joint(
                                data,mech,asm_id,c,ia,ib,if_a,if_b,pa,pb,ba,bb,ha,hb,
                                gap_nm,min_wall,issues,cname,na,nb,warn_ptr);
                        }else if m_eq(ckind,"prismatic_joint") {
                            // A guide can slide axially. Check transverse alignment
                            // and the declared axis instead of rigid seating.
                            has_gap=0;
                            c_errs=c_errs+cm_geo_check_guide(data,c,poses,oa,ob,wa,wb,align_tol,issues,cname,na,nb);
                        }else {
                            let max_gap=seat_tol;
                            if j_get(c,"maxGapMm") {max_gap=cg_number(j_get(c,"maxGapMm"));if cg_error {cg_error=0;max_gap=seat_tol;}}
                            max_gap_nm=max_gap;
                            if cg_abs(gap_nm)>max_gap {
                                cm_mrc_add_issue(issues,"error","seating_gap",
                                    m_cat(cname,m_cat(": seating plane gap exceeds tolerance between ",m_cat(na,m_cat(" and ",nb)))),cname,na,nb);
                                c_errs=c_errs+1;
                            }
                            if m_eq(ckind,"bolted") || m_eq(ckind,"horn_drive") {
                                if (m_eq(ra,"clearance") || m_eq(ra,"thru")) && ba {
                                    c_errs=c_errs+cm_mrc_probe_host_holes(ba,if_a,pa,ha,min_wall,issues,cname,na,0);
                                }else if (m_eq(ra,"threaded") || m_eq(ra,"insert")) && ba {
                                    c_errs=c_errs+cm_mrc_probe_target_material(ba,if_a,pa,ha,issues,cname,na);
                                }
                                if (m_eq(rb,"clearance") || m_eq(rb,"thru")) && bb {
                                    c_errs=c_errs+cm_mrc_probe_host_holes(bb,if_b,pb,hb,min_wall,issues,cname,nb,0);
                                }else if (m_eq(rb,"threaded") || m_eq(rb,"insert")) && bb {
                                    c_errs=c_errs+cm_mrc_probe_target_material(bb,if_b,pb,hb,issues,cname,nb);
                                }
                            }else if m_eq(ckind,"press_fit") || m_eq(ckind,"bearing_bore") {
                                if m_eq(ra,"bore") && ba {
                                    c_errs=c_errs+cm_mrc_probe_host_holes(ba,if_a,pa,ha,min_wall,issues,cname,na,1);
                                }
                                if m_eq(rb,"bore") && bb {
                                    c_errs=c_errs+cm_mrc_probe_host_holes(bb,if_b,pb,hb,min_wall,issues,cname,nb,1);
                                }
                            }
                        }
                    }
                }
                if c_errs==0 {passed_conns=passed_conns+1;}
                let crow=j_object();
                cg_j_text(crow,"id",j_string(c,"id"));
                cg_j_text(crow,"name",cname);cg_j_text(crow,"kind",ckind);
                if m_len(j_string(c,"pivot")) {cg_j_text(crow,"pivot",j_string(c,"pivot"));}
                cg_j_text(crow,"a",na);cg_j_text(crow,"b",nb);
                cg_j_text(crow,"aId",j_string(ea,"instanceId"));
                cg_j_text(crow,"bId",j_string(eb,"instanceId"));
                cg_j_text(crow,"interfaceA",j_string(ea,"interface"));
                cg_j_text(crow,"interfaceB",j_string(eb,"interface"));
                if has_gap {j_add(crow,"gapMm",cg_json_number(abs_gap_nm));}
                if hca_cnt>0 {cg_j_int(crow,"holeCount",hca_cnt);}
                if m_len(th_lbl) {cg_j_text(crow,"thread",th_lbl);}
                if engagement {
                    cg_j_int(crow,"holeIndex",j_integer(eb,"holeIndex"));
                    j_add(crow,"engagementMm",cg_json_number(engagement));
                    if j_get(c,"withdrawalMm") {j_add(crow,"withdrawalMm",cg_json_number(cg_number(j_get(c,"withdrawalMm"))));}
                }
                if m_len(j_string(c,"fastener")) {cg_j_text(crow,"fastener",j_string(c,"fastener"));}
                if m_eq(ckind,"cable") {
                    if has_cable_dist {j_add(crow,"distanceMm",cg_json_number(cable_dist_nm));}
                    if cable_arc_nm>0 {j_add(crow,"arcLengthMm",cg_json_number(cable_arc_nm));}
                    if cable_taut_nm>0 {j_add(crow,"tautLengthMm",cg_json_number(cable_taut_nm));}
                    if cable_bend_nm>0 {j_add(crow,"minBendRadiusMm",cg_json_number(cable_bend_nm));}
                    let phys_l=0;
                    if j_get(c,"lengthMm") {
                        phys_l=cg_number(j_get(c,"lengthMm"));
                        if !cg_error && phys_l>0 {j_add(crow,"lengthMm",cg_json_number(phys_l));} else {phys_l=0;}
                        cg_error=0;
                    }
                    let ml=0;
                    if j_get(c,"maxLengthMm") {
                        ml=cg_number(j_get(c,"maxLengthMm"));
                        if !cg_error && ml>0 {j_add(crow,"maxLengthMm",cg_json_number(ml));} else {ml=0;}
                        cg_error=0;
                    }
                    if phys_l>0 && cable_taut_nm>0 {
                        j_add(crow,"slackMm",cg_json_number(phys_l-cable_taut_nm));
                    }else if ml>0 && cable_arc_nm>0 {
                        j_add(crow,"slackMm",cg_json_number(ml-cable_arc_nm));
                    }
                    if m_len(cable_ctype) {cg_j_text(crow,"connectorType",cable_ctype);}
                    if j_value(j_get(c,"flex")) {j_add(crow,"flex",j_new(5,1));}
                    if j_value(j_get(c,"ribbon")) {j_add(crow,"ribbon",j_new(5,1));}
                }else if r_spec {
                    cm_mrc_apply_spec_overrides(crow,r_spec);
                }else {
                    j_add(crow,"maxGapMm",cg_json_number(max_gap_nm));
                }
                let cstat="passed";if c_errs>0 {cstat="failed";}
                cg_j_text(crow,"status",cstat);
                cg_j_int(crow,"errorCount",c_errs);
                j_add(conn_rows,0,crow);
            }
            c=load64(c+24);
        }
    }

    // 2. Support graph, revolute coverage, BOM hardware cross-check & plug_approach keepouts
    if chk_sup {cm_mrc_check_support(data,mech,asm_id,req_phys,issues);}
    cm_geo_joint_coverage(data,mech,asm_id,rules,issues,res);
    if chk_cables {cm_mrc_check_cable_ports(data,mech,asm_id,issues);}
    if chk_bom {cm_mrc_check_bom_fasteners(project,mech,asm_id,issues);}
    if mech && bodies {
        let kf=pc_first(j_get(mech,"interfaces"));
        while kf {
            let kk=j_string(kf,"kind");
            if (m_eq(kk,"plug_approach") || m_eq(kk,"keepout") || m_eq(kk,"cable_port")) && j_get(kf,"size") {
                let sz=cm_mrc_parse_vec_any(j_get(kf,"size"),0,0,0);
                if sz {
                    let hw=load64(sz)/2;let hh=load64(sz+8)/2;let dep=load64(sz+16);
                    let fpid=j_string(kf,"partId");
                    let inst=pc_first(j_get(data,"instances"));
                    while inst {
                        if m_eq(j_string(inst,"partId"),fpid) {
                            let iid=j_string(inst,"id");
                            let iname=j_string(inst,"name");if !m_len(iname) {iname=iid;}
                            let pose=cm_mrc_pose_for(poses,iid);
                            let orig=cm_mrc_world_pt(pose,cg_number(j_get(j_get(kf,"origin"),"x")),cg_number(j_get(j_get(kf,"origin"),"y")),cg_number(j_get(j_get(kf,"origin"),"z")));
                            let ax=cm_mrc_world_dir(pose,cg_number(j_get(j_get(kf,"axis"),"x")),cg_number(j_get(j_get(kf,"axis"),"y")),cg_number(j_get(j_get(kf,"axis"),"z")));
                            let ux=cm_mrc_world_dir(pose,cg_number(j_get(j_get(kf,"uAxis"),"x")),cg_number(j_get(j_get(kf,"uAxis"),"y")),cg_number(j_get(j_get(kf,"uAxis"),"z")));
                            let vx=cm_mrc_cross_1e6(load64(ax),load64(ax+8),load64(ax+16),load64(ux),load64(ux+8),load64(ux+16));
                            if !vx {vx=cg_v(0,1000000,0);}
                            // 8 corners of keepout prism
                            let pts=alloc(8*24);
                            let ci=0;
                            while ci<8 {
                                let su=-1;if ci&1 {su=1;}
                                let sv=-1;if ci&2 {sv=1;}
                                let sd=500000;if ci&4 {sd=dep;}
                                let px=load64(orig)+(load64(ux)*(su*hw)+load64(vx)*(sv*hh)+load64(ax)*sd)/1000000;
                                let py=load64(orig+8)+(load64(ux+8)*(su*hw)+load64(vx+8)*(sv*hh)+load64(ax+8)*sd)/1000000;
                                let pz=load64(orig+16)+(load64(ux+16)*(su*hw)+load64(vx+16)*(sv*hh)+load64(ax+16)*sd)/1000000;
                                store64(pts+ci*24,px);store64(pts+ci*24+8,py);store64(pts+ci*24+16,pz);
                                ci=ci+1;
                            }
                            let kt=alloc(12*144);
                            let td=cg_array();
                            cg_push(td,0);cg_push(td,2);cg_push(td,3);cg_push(td,0);cg_push(td,3);cg_push(td,1);
                            cg_push(td,4);cg_push(td,5);cg_push(td,7);cg_push(td,4);cg_push(td,7);cg_push(td,6);
                            cg_push(td,0);cg_push(td,1);cg_push(td,5);cg_push(td,0);cg_push(td,5);cg_push(td,4);
                            cg_push(td,2);cg_push(td,6);cg_push(td,7);cg_push(td,2);cg_push(td,7);cg_push(td,3);
                            cg_push(td,0);cg_push(td,4);cg_push(td,6);cg_push(td,0);cg_push(td,6);cg_push(td,2);
                            cg_push(td,1);cg_push(td,3);cg_push(td,7);cg_push(td,1);cg_push(td,7);cg_push(td,5);
                            let ti=0;
                            let kminx=1000000000000;let kminy=1000000000000;let kminz=1000000000000;
                            let kmaxx=-1000000000000;let kmaxy=-1000000000000;let kmaxz=-1000000000000;
                            ci=0;
                            while ci<8 {
                                let x=load64(pts+ci*24);let y=load64(pts+ci*24+8);let z=load64(pts+ci*24+16);
                                if x<kminx {kminx=x;}if x>kmaxx {kmaxx=x;}
                                if y<kminy {kminy=y;}if y>kmaxy {kmaxy=y;}
                                if z<kminz {kminz=z;}if z>kmaxz {kmaxz=z;}
                                ci=ci+1;
                            }
                            while ti<12 {
                                let i0=cg_at(td,ti*3);let i1=cg_at(td,ti*3+1);let i2=cg_at(td,ti*3+2);
                                let p0=pts+i0*24;let p1=pts+i1*24;let p2=pts+i2*24;
                                cm_col_store_tri(kt+ti*144,
                                    load64(p0),load64(p0+8),load64(p0+16),
                                    load64(p1),load64(p1+8),load64(p1+16),
                                    load64(p2),load64(p2+8),load64(p2+16));
                                ti=ti+1;
                            }
                            let kbvh=alloc(24*64);let next_ptr=m_take(8);store64(next_ptr,0);
                            let kroot=cm_col_bvh_build(kt,0,12,kbvh,next_ptr,0);
                            let bi=0;let bn=cg_count(bodies);
                            while bi<bn {
                                let bb=cg_at(bodies,bi);
                                let bid=load64(bb);
                                if !m_eq(bid,iid) && load64(bb+56)
                                    && !cm_mrc_pair_allow_overlap(mech,asm_id,iid,bid)
                                    && !cm_mrc_cable_exempts_body(mech,asm_id,iid,j_string(kf,"name"),bid) {
                                    if cm_col_mesh_pair_overlap(kt,kbvh,kroot,kminx,kminy,kminz,kmaxx,kmaxy,kmaxz,
                                        load64(bb+16),load64(bb+32),load64(bb+48),load64(bb+64),load64(bb+72),load64(bb+80),load64(bb+88),load64(bb+96),load64(bb+104),0) {
                                        let bnm=load64(bb+8);if !m_len(bnm) {bnm=bid;}
                                        cm_mrc_add_issue(issues,"error","plug_approach_blocked",
                                            m_cat(iname,m_cat(" plug approach '",m_cat(j_string(kf,"name"),m_cat("' blocked by ",bnm)))),
                                            j_string(kf,"name"),iname,bnm);
                                    }
                                }
                                bi=bi+1;
                            }
                            syscall(11,kbvh,24*64,0,0,0,0);
                            syscall(11,kt,12*144,0,0,0,0);
                            syscall(11,pts,8*24,0,0,0,0);
                        }
                        inst=load64(inst+24);
                    }
                }
            }
            kf=load64(kf+24);
        }
    }

    // 3. Pair policy, exact static mesh intersections and tolerance stack.
    cg_begin();
    plan=cm_geo_plan(bodies,mech,asm_id,rules,data);
    store64(plan+72,threads);
    if cg_error || load64(plan+16)<0 || load64(plan+24)<0 {
        cm_mrc_add_issue(issues,"error","invalid_geometry_rule","Invalid minimum clearance or tolerance","","","");
        cg_begin();store64(plan+16,0);store64(plan+24,0);
    }
    cm_extra_prepare(plan,rules,mech,asm_id,data,poses,issues,res);
    checked_pairs=cm_geo_frame(plan,bodies,poses,"static",issues,col_rows,1,0);
    if chk_sup && chk_phys_contact {
        floating_cnt=cm_mrc_check_physical_contact(data,bodies,max_contact_gap_nm,issues,floating_rows);
    }
    if cache_ok && !cg_error {
        cm_mrc_req_cache_clear(req_cache);
        let n=cg_count(bodies);
        let flen=n*(n+1)/2;
        let fbuf=alloc(flen);
        if fbuf>0 {
            let rows=load64(plan+8);let off=0;let fi=0;
            while fi<n {
                m_copy(fbuf+off,load64(rows+fi*8),n-fi);
                off=off+n-fi;fi=fi+1;
            }
            store64(req_cache+8,cad_text_keep(rules_key));
            store64(req_cache+16,cad_text_keep(j_encode(issues)));
            store64(req_cache+24,cad_text_keep(j_encode(conn_rows)));
            store64(req_cache+32,cad_text_keep(j_encode(col_rows)));
            store64(req_cache+40,cad_text_keep(j_encode(floating_rows)));
            store64(req_cache+48,cad_text_keep(j_encode(j_get(res,"jointCoverage"))));
            store64(req_cache+56,checked_conns);
            store64(req_cache+64,passed_conns);
            store64(req_cache+72,checked_pairs);
            store64(req_cache+80,floating_cnt);
            store64(req_cache+88,j_integer(res,"cableConnections"));
            store64(req_cache+96,fbuf);
            store64(req_cache+104,flen);
            store64(req_cache+112,n);
            store64(req_cache,1);
        }
    }
    }

    // 4. Solve nominal poses and check the intervals between anchors.
    let sweep=cm_sweep_context(0,bodies,poses,data);let source=0;
    cm_extra_motion(plan,data,mech,asm_id,issues,col_rows,sweep);
    if sweep_joints || m_len(anim_name) {source=j_encode(data);}
    if sweep_joints {cm_sweep_joints(data,source,mech,asm_id,plan,samples,issues,col_rows,sweep);}
    if m_len(anim_name) {
        let clip=cm_motion_find_clip(data,anim_name);
        if !clip {
            cm_mrc_add_issue(issues,"error","animation_not_found",m_cat("Animation not found: ",anim_name),"","","");
            store64(plan+56,load64(plan+56)+1);
        }else {
            cm_sweep_run(source,mech,asm_id,plan,cg_v(anim_name,"ms",clip),0,samples,issues,col_rows,sweep);
        }
    }
    cm_extra_finish(plan,issues);
    if owns_bodies {cm_mrc_free_bodies(bodies);}
    // Count emitted diagnostics once. Cable reach and bend failures are
    // mechanical errors but are not mesh collisions.
    let col_hits=cg_j_count(col_rows);let gaps=0;
    let issue=pc_first(issues);let err_cnt=0;let warn_cnt=0;
    while issue {
        if m_eq(j_string(issue,"severity"),"error") {err_cnt=err_cnt+1;}else {warn_cnt=warn_cnt+1;}
        let code=j_string(issue,"code");
        if m_eq(code,"insufficient_clearance") || m_eq(code,"tolerance_clearance") {gaps=gaps+1;}
        issue=load64(issue+24);
    }
    cg_j_int(res,"clearanceCount",gaps);
    if sweep_joints || m_len(anim_name) || load64(sweep+8) || load64(plan+56) {
        cg_j_int(res,"sweepSamples",load64(sweep+8));cg_j_int(res,"sweepIntervals",load64(plan+48));
        cg_j_int(res,"sweepProbes",load64(plan+40));j_add(res,"sweepComplete",j_new(5,!load64(plan+56)));
        j_add(res,"collisionToleranceMm",cg_json_number(CM_PATH_TOL));
    }
    let status="passed";if err_cnt>0 {status="failed";}
    cg_j_text(res,"status",status);
    cg_j_int(res,"errorCount",err_cnt);
    cg_j_int(res,"warningCount",warn_cnt);
    cg_j_int(res,"checkedConnections",checked_conns);
    cg_j_int(res,"passedConnections",passed_conns);
    cg_j_int(res,"checkedPairs",checked_pairs);
    cg_j_int(res,"collisionCount",col_hits);
    cg_j_int(res,"floatingCount",floating_cnt);
    j_add(res,"issues",issues);
    j_add(res,"connections",conn_rows);
    j_add(res,"collisions",col_rows);
    j_add(res,"floating",floating_rows);
    j_add(res,"rules",j_parse(j_encode(rules)));
    if !req_cache {
        j_add(res,"jointTypes",cm_mrc_collect_joint_types(mech));
        j_add(res,"graph",cm_mrc_build_graph(data,mech,asm_id,conn_rows,issues,rules,req_phys));
    }
    return res;
}
