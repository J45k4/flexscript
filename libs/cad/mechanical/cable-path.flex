fn cm_cables_pose_from_buf(instances,pose_buf,n,iid) {
    let inst=pc_first(instances);let i=0;
    while inst && i<n {
        if m_eq(j_string(inst,"id"),iid) {return pose_buf+i*96;}
        inst=load64(inst+24);i=i+1;
    }
    return 0;
}

fn cm_cables_get_pose(instances,pose_buf,pose_n,poses_list,iid) {
    if pose_buf {return cm_cables_pose_from_buf(instances,pose_buf,pose_n,iid);}
    return cm_mrc_pose_for(poses_list,iid);
}
fn cm_cables_nm_to_mm_f(nm) {return f64_div(f64_from_i64(nm),f64_from_i64(1000000));}
fn cm_cables_dir_f(u) {return f64_div(f64_from_i64(u),f64_from_i64(1000000));}

fn cm_cables_write_f3_from_pt(dst_f,pt_nm) {
    store64(dst_f,cm_cables_nm_to_mm_f(load64(pt_nm)));
    store64(dst_f+8,cm_cables_nm_to_mm_f(load64(pt_nm+8)));
    store64(dst_f+16,cm_cables_nm_to_mm_f(load64(pt_nm+16)));
    return 1;
}

fn cm_cables_write_f3_from_dir(dst_f,dir_1e6) {
    store64(dst_f,cm_cables_dir_f(load64(dir_1e6)));
    store64(dst_f+8,cm_cables_dir_f(load64(dir_1e6+8)));
    store64(dst_f+16,cm_cables_dir_f(load64(dir_1e6+16)));
    return 1;
}

fn cm_cables_norm_f3(v) {
    let x=load64(v);let y=load64(v+8);let z=load64(v+16);
    let len=f64_sqrt(f64_add(f64_mul(x,x),f64_add(f64_mul(y,y),f64_mul(z,z))));
    if f64_to_i64_round(f64_mul(len,f64_from_i64(1000000)))<=0 {return 0;}
    store64(v,f64_div(x,len));
    store64(v+8,f64_div(y,len));
    store64(v+16,f64_div(z,len));
    return 1;
}

fn cm_cables_cross_f3(out,a,b) {
    let ax=load64(a);let ay=load64(a+8);let az=load64(a+16);
    let bx=load64(b);let by=load64(b+8);let bz=load64(b+16);
    store64(out,f64_sub(f64_mul(ay,bz),f64_mul(az,by)));
    store64(out+8,f64_sub(f64_mul(az,bx),f64_mul(ax,bz)));
    store64(out+16,f64_sub(f64_mul(ax,by),f64_mul(ay,bx)));
    return 1;
}

fn cm_cables_dot_f3(a,b) {
    return f64_add(f64_mul(load64(a),load64(b)),f64_add(f64_mul(load64(a+8),load64(b+8)),f64_mul(load64(a+16),load64(b+16))));
}

fn cm_cables_dist_f3(a,b) {
    let dx=f64_sub(load64(b),load64(a));
    let dy=f64_sub(load64(b+8),load64(a+8));
    let dz=f64_sub(load64(b+16),load64(a+16));
    return f64_sqrt(f64_add(f64_mul(dx,dx),f64_add(f64_mul(dy,dy),f64_mul(dz,dz))));
}

fn cm_cable_sample_slack(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom,slack_f,steps,want_tans,wp_tmp,wt_tmp,out_pts,out_tans,out_arc_ptr) {
    let one=f64_from_i64(1);let two=f64_from_i64(2);let three=f64_from_i64(3);
    let four=f64_from_i64(4);let six=f64_from_i64(6);
    let eff_nw=nw;
    let k=0;
    let g1_scale=f64_div(f64_from_i64(95),f64_from_i64(100));
    let use_two_seg=0;
    let s_gt_1=f64_to_i64_round(f64_mul(f64_sub(slack_f,one),f64_from_i64(1000000)))>0;

    if nw==2 {
        if !s_gt_1 {
            m_copy(wp_tmp,wp_base,48);
            let h_min=f64_from_i64(4);
            let h=h_nom;
            if f64_to_i64_round(f64_mul(f64_sub(h_nom,h_min),f64_from_i64(1000)))>0 {
                h=f64_add(h_min,f64_mul(slack_f,f64_sub(h_nom,h_min)));
            }
            let h3=f64_mul(three,h);
            k=0;
            while k<3 {
                store64(wt_tmp+k*8,f64_mul(load64(d0+k*8),h3));
                store64(wt_tmp+24+k*8,f64_sub(f64_from_i64(0),f64_mul(load64(d1+k*8),h3)));
                k=k+1;
            }
        }else {
            use_two_seg=1;
            eff_nw=3;
            m_copy(wp_tmp,wp_base,24);
            m_copy(wp_tmp+48,wp_base+24,24);
            let half=f64_div(one,two);
            let k375=f64_div(f64_from_i64(375),f64_from_i64(1000));
            let a=f64_mul(f64_sub(slack_f,one),f64_from_i64(30));
            let h375=f64_mul(k375,h_nom);
            k=0;
            while k<3 {
                let p0c=load64(wp_base+k*8);
                let p1c=load64(wp_base+24+k*8);
                let m0=f64_add(f64_mul(half,f64_add(p0c,p1c)),f64_mul(h375,f64_add(load64(d0+k*8),load64(d1+k*8))));
                store64(wp_tmp+24+k*8,f64_add(m0,f64_mul(a,load64(bow_dir+k*8))));
                k=k+1;
            }
        }
    }else {
        m_copy(wp_tmp,wp_base,24);
        m_copy(wp_tmp+(nw-1)*24,wp_base+(nw-1)*24,24);
        if !s_gt_1 {
            g1_scale=f64_add(f64_div(f64_from_i64(25),f64_from_i64(100)),f64_mul(slack_f,f64_div(f64_from_i64(70),f64_from_i64(100))));
            let wi=1;
            while wi<nw-1 {
                if g_fixed && load8(g_fixed+wi) {
                    m_copy(wp_tmp+wi*24,wp_base+wi*24,24);
                }else {
                    let ia=wi-1;
                    while ia>0 && !(g_fixed && load8(g_fixed+ia)) {ia=ia-1;}
                    let ib=wi+1;
                    while ib<nw-1 && !(g_fixed && load8(g_fixed+ib)) {ib=ib+1;}
                    let frac=f64_div(f64_from_i64(wi-ia),f64_from_i64(ib-ia));
                    k=0;
                    while k<3 {
                        let qa=load64(wp_base+ia*24+k*8);
                        let qb=load64(wp_base+ib*24+k*8);
                        let q=f64_add(qa,f64_mul(frac,f64_sub(qb,qa)));
                        store64(wp_tmp+wi*24+k*8,f64_add(q,f64_mul(slack_f,f64_sub(load64(wp_base+wi*24+k*8),q))));
                        k=k+1;
                    }
                }
                wi=wi+1;
            }
        }else {
            let alpha=f64_mul(f64_sub(slack_f,one),f64_div(f64_from_i64(12),f64_from_i64(10)));
            let wi=1;
            while wi<nw-1 {
                if g_fixed && load8(g_fixed+wi) {
                    m_copy(wp_tmp+wi*24,wp_base+wi*24,24);
                }else {
                    k=0;
                    while k<3 {
                        store64(wp_tmp+wi*24+k*8,f64_add(load64(wp_base+wi*24+k*8),f64_mul(alpha,load64(g_off+wi*24+k*8))));
                        k=k+1;
                    }
                }
                wi=wi+1;
            }
        }
    }

    if nw>=3 || use_two_seg {
        k=0;
        while k<3 {
            store64(wt_tmp+k*8,load64(d0+k*8));
            store64(wt_tmp+(eff_nw-1)*24+k*8,f64_sub(f64_from_i64(0),load64(d1+k*8)));
            k=k+1;
        }
        let wi=1;let va=m_take(24);let vb=m_take(24);let gdir=m_take(24);
        while wi<eff_nw-1 {
            k=0;
            while k<3 {
                store64(va+k*8,f64_sub(load64(wp_tmp+wi*24+k*8),load64(wp_tmp+(wi-1)*24+k*8)));
                store64(vb+k*8,f64_sub(load64(wp_tmp+(wi+1)*24+k*8),load64(wp_tmp+wi*24+k*8)));
                k=k+1;
            }
            cm_cables_norm_f3(va);
            cm_cables_norm_f3(vb);
            k=0;while k<3 {store64(gdir+k*8,f64_add(load64(va+k*8),load64(vb+k*8)));k=k+1;}
            if cm_cables_norm_f3(gdir) {
                m_copy(wt_tmp+wi*24,gdir,24);
            }else {
                m_copy(wt_tmp+wi*24,vb,24);
            }
            wi=wi+1;
        }
    }

    let segs=eff_nw-1;
    let use_steps=steps;
    if segs*use_steps+1>96 {use_steps=95/segs;}
    if use_steps<4 {use_steps=4;}
    let npts=0;
    let fsteps=f64_from_i64(use_steps);
    let t0_seg=m_take(24);let t1_seg=m_take(24);

    let seg=0;
    while seg<segs {
        let p0=wp_tmp+seg*24;let p1=wp_tmp+(seg+1)*24;
        if eff_nw==2 {
            m_copy(t0_seg,wt_tmp+seg*24,24);
            m_copy(t1_seg,wt_tmp+(seg+1)*24,24);
        }else {
            let lseg=f64_mul(cm_cables_dist_f3(p0,p1),g1_scale);
            k=0;
            while k<3 {
                store64(t0_seg+k*8,f64_mul(load64(wt_tmp+seg*24+k*8),lseg));
                store64(t1_seg+k*8,f64_mul(load64(wt_tmp+(seg+1)*24+k*8),lseg));
                k=k+1;
            }
        }
        let t0=t0_seg;let t1=t1_seg;
        let jend=use_steps;if seg<segs-1 {jend=use_steps-1;}
        let j=0;
        while j<=jend {
            let t=f64_div(f64_from_i64(j),fsteps);
            let t2=f64_mul(t,t);let t3=f64_mul(t2,t);
            let h00=f64_add(f64_sub(f64_mul(two,t3),f64_mul(three,t2)),one);
            let h10=f64_add(f64_sub(t3,f64_mul(two,t2)),t);
            let h01=f64_sub(f64_mul(three,t2),f64_mul(two,t3));
            let h11=f64_sub(t3,t2);
            let dh00=f64_sub(f64_mul(six,t2),f64_mul(six,t));
            let dh10=f64_add(f64_sub(f64_mul(three,t2),f64_mul(four,t)),one);
            let dh01=f64_sub(f64_mul(six,t),f64_mul(six,t2));
            let dh11=f64_sub(f64_mul(three,t2),f64_mul(two,t));
            k=0;
            while k<3 {
                let pv0=load64(p0+k*8);let pv1=load64(p1+k*8);
                let tv0=load64(t0+k*8);let tv1=load64(t1+k*8);
                let pos=f64_add(f64_mul(h00,pv0),f64_add(f64_mul(h10,tv0),f64_add(f64_mul(h01,pv1),f64_mul(h11,tv1))));
                store64(out_pts+npts*24+k*8,pos);
                if want_tans && out_tans {
                    let tan=f64_add(f64_mul(dh00,pv0),f64_add(f64_mul(dh10,tv0),f64_add(f64_mul(dh01,pv1),f64_mul(dh11,tv1))));
                    store64(out_tans+npts*24+k*8,tan);
                }
                k=k+1;
            }
            npts=npts+1;
            j=j+1;
        }
        seg=seg+1;
    }

    if out_arc_ptr {
        let arc=f64_from_i64(0);
        let s=0;
        while s<npts-1 {
            arc=f64_add(arc,cm_cables_dist_f3(out_pts+s*24,out_pts+(s+1)*24));
            s=s+1;
        }
        store64(out_arc_ptr,arc);
    }
    return npts;
}

// Evaluate the headless cable path at the requested poses. Interactive
// routing against transient viewport obstacles belongs to the editor.
fn cm_cable_eval_curve(c,ia,ib,if_a,if_b,pa,pb,instances,pose_buf,pose_n,poses_list,rule_min_bend_nm,out_pts,out_tans,out_stats) {
    let oa=cm_mrc_world_pt(pa,cg_number(j_get(j_get(if_a,"origin"),"x")),cg_number(j_get(j_get(if_a,"origin"),"y")),cg_number(j_get(j_get(if_a,"origin"),"z")));
    let ob=cm_mrc_world_pt(pb,cg_number(j_get(j_get(if_b,"origin"),"x")),cg_number(j_get(j_get(if_b,"origin"),"y")),cg_number(j_get(j_get(if_b,"origin"),"z")));
    let da=cm_mrc_world_dir(pa,cg_number(j_get(j_get(if_a,"axis"),"x")),cg_number(j_get(j_get(if_a,"axis"),"y")),cg_number(j_get(j_get(if_a,"axis"),"z")));
    let db=cm_mrc_world_dir(pb,cg_number(j_get(j_get(if_b,"axis"),"x")),cg_number(j_get(j_get(if_b,"axis"),"y")),cg_number(j_get(j_get(if_b,"axis"),"z")));
    let ua=cm_mrc_world_dir(pa,cg_number(j_get(j_get(if_a,"uAxis"),"x")),cg_number(j_get(j_get(if_a,"uAxis"),"y")),cg_number(j_get(j_get(if_a,"uAxis"),"z")));

    let max_wp=10;
    let wp_base=m_take(max_wp*24);
    let g_off=m_take(max_wp*24);
    let g_fixed=m_take(max_wp);cad_clear_bytes(g_fixed,max_wp);
    let wp_tmp=m_take(max_wp*24);
    let wt_tmp=m_take(max_wp*24);
    let d0=m_take(24);let d1=m_take(24);let u0=m_take(24);
    cm_cables_write_f3_from_pt(wp_base,oa);
    cm_cables_write_f3_from_dir(d0,da);cm_cables_norm_f3(d0);
    cm_cables_write_f3_from_dir(d1,db);cm_cables_norm_f3(d1);
    cm_cables_write_f3_from_dir(u0,ua);cm_cables_norm_f3(u0);

    let nw=1;
    let g=pc_first(j_get(c,"guides"));
    while g && nw<max_wp-1 {
        let gid=j_string(g,"instanceId");
        let gpt=cm_mrc_parse_vec_any(j_get(g,"point"),0,0,0);
        if m_len(gid) && gpt {
            let pg=cm_cables_get_pose(instances,pose_buf,pose_n,poses_list,gid);
            if pg {
                let wg=cm_mrc_world_pt(pg,load64(gpt),load64(gpt+8),load64(gpt+16));
                cm_cables_write_f3_from_pt(wp_base+nw*24,wg);
                if j_get(g,"fixed") && j_value(j_get(g,"fixed")) {store8(g_fixed+nw,1);}
                nw=nw+1;
            }
        }
        g=load64(g+24);
    }
    cm_cables_write_f3_from_pt(wp_base+nw*24,ob);
    nw=nw+1; // nw >= 2, segments = nw - 1

    let one=f64_from_i64(1);let two=f64_from_i64(2);let zero=f64_from_i64(0);
    let bend_nm=0;
    if j_get(c,"bendMm") {bend_nm=cg_number(j_get(c,"bendMm"));if cg_error {cg_error=0;bend_nm=0;}}
    let dist_chord=cm_cables_dist_f3(wp_base,wp_base+(nw-1)*24);
    let h_nom=f64_mul(dist_chord,f64_div(f64_from_i64(38),f64_from_i64(100)));
    if f64_to_i64_round(h_nom)<12 {h_nom=f64_from_i64(12);}
    if f64_to_i64_round(h_nom)>34 {h_nom=f64_from_i64(34);}
    if bend_nm>0 {h_nom=cm_cables_nm_to_mm_f(bend_nm);}

    // Compute deterministic outward bow_dir perpendicular to chord C = P_last - P_0
    let cvec=m_take(24);let cdir=m_take(24);let bow_dir=m_take(24);
    let k=0;
    while k<3 {
        let cv=f64_sub(load64(wp_base+(nw-1)*24+k*8),load64(wp_base+k*8));
        store64(cvec+k*8,cv);store64(cdir+k*8,cv);
        k=k+1;
    }
    let has_cdir=cm_cables_norm_f3(cdir);
    let c2=cm_cables_dot_f3(cvec,cvec);
    k=0;
    while k<3 {
        store64(bow_dir+k*8,f64_add(load64(d0+k*8),load64(d1+k*8)));
        k=k+1;
    }
    if has_cdir {
        let dt=cm_cables_dot_f3(bow_dir,cdir);
        k=0;while k<3 {store64(bow_dir+k*8,f64_sub(load64(bow_dir+k*8),f64_mul(dt,load64(cdir+k*8))));k=k+1;}
    }
    let bow_len=f64_sqrt(cm_cables_dot_f3(bow_dir,bow_dir));
    if f64_to_i64_round(f64_mul(bow_len,f64_from_i64(1000)))<150 {
        m_copy(bow_dir,u0,24);
        if has_cdir {
            let dt=cm_cables_dot_f3(bow_dir,cdir);
            k=0;while k<3 {store64(bow_dir+k*8,f64_sub(load64(bow_dir+k*8),f64_mul(dt,load64(cdir+k*8))));k=k+1;}
        }
        bow_len=f64_sqrt(cm_cables_dot_f3(bow_dir,bow_dir));
        if f64_to_i64_round(f64_mul(bow_len,f64_from_i64(1000)))<150 {
            store64(bow_dir,zero);store64(bow_dir+8,zero);store64(bow_dir+16,one);
            if has_cdir {
                let dt=cm_cables_dot_f3(bow_dir,cdir);
                k=0;while k<3 {store64(bow_dir+k*8,f64_sub(load64(bow_dir+k*8),f64_mul(dt,load64(cdir+k*8))));k=k+1;}
            }
            bow_len=f64_sqrt(cm_cables_dot_f3(bow_dir,bow_dir));
            if f64_to_i64_round(f64_mul(bow_len,f64_from_i64(1000)))<150 {
                store64(bow_dir,zero);store64(bow_dir+8,one);store64(bow_dir+16,zero);
                if has_cdir {
                    let dt=cm_cables_dot_f3(bow_dir,cdir);
                    k=0;while k<3 {store64(bow_dir+k*8,f64_sub(load64(bow_dir+k*8),f64_mul(dt,load64(cdir+k*8))));k=k+1;}
                }
            }
        }
    }
    cm_cables_norm_f3(bow_dir);

    // Precompute outward guide offsets O_i = W_i - (P_0 + t_i * C)
    if nw>=3 {
        let wi=1;let sum_off=zero;let wmc=m_take(24);
        let c2_safe=c2;
        if f64_to_i64_round(f64_mul(c2_safe,f64_from_i64(1000000)))<=0 {c2_safe=f64_from_i64(1);}
        let t_lo=f64_div(one,f64_from_i64(10));
        let t_hi=f64_div(f64_from_i64(9),f64_from_i64(10));
        while wi<nw-1 {
            k=0;while k<3 {store64(wmc+k*8,f64_sub(load64(wp_base+wi*24+k*8),load64(wp_base+k*8)));k=k+1;}
            let ti=f64_div(cm_cables_dot_f3(wmc,cvec),c2_safe);
            if f64_to_i64_round(f64_mul(f64_sub(ti,t_lo),f64_from_i64(1000000)))<0 {ti=t_lo;}
            if f64_to_i64_round(f64_mul(f64_sub(ti,t_hi),f64_from_i64(1000000)))>0 {ti=t_hi;}
            k=0;
            while k<3 {
                let qi=f64_add(load64(wp_base+k*8),f64_mul(ti,load64(cvec+k*8)));
                store64(g_off+wi*24+k*8,f64_sub(load64(wp_base+wi*24+k*8),qi));
                k=k+1;
            }
            let olen=f64_sqrt(cm_cables_dot_f3(g_off+wi*24,g_off+wi*24));
            sum_off=f64_add(sum_off,olen);
            wi=wi+1;
        }
        if f64_to_i64_round(f64_mul(sum_off,f64_from_i64(1000)))<3000 {
            let pi=0x400921fb54442d18;
            let amp=f64_from_i64(20);
            wi=1;
            while wi<nw-1 {
                if !load8(g_fixed+wi) {
                    let sfac=f64_mul(amp,f64_sin(f64_div(f64_mul(pi,f64_from_i64(wi)),f64_from_i64(nw-1))));
                    k=0;while k<3 {store64(g_off+wi*24+k*8,f64_mul(sfac,load64(bow_dir+k*8)));k=k+1;}
                }
                wi=wi+1;
            }
        }
    }

    let phys_len_nm=0;
    if j_get(c,"lengthMm") {phys_len_nm=cg_number(j_get(c,"lengthMm"));if cg_error || phys_len_nm<=0 {cg_error=0;phys_len_nm=0;}}
    let max_len_nm=0;
    if j_get(c,"maxLengthMm") {max_len_nm=cg_number(j_get(c,"maxLengthMm"));if cg_error || max_len_nm<=0 {cg_error=0;max_len_nm=0;}}
    let min_slack_nm=0;
    if j_get(c,"minSlackMm") {min_slack_nm=cg_number(j_get(c,"minSlackMm"));if cg_error || min_slack_nm<0 {cg_error=0;min_slack_nm=0;}}
    let eff_bend_nm=rule_min_bend_nm;
    if j_get(c,"minBendRadiusMm") {
        let cb_r=cg_number(j_get(c,"minBendRadiusMm"));
        if !cg_error && cb_r>=0 {eff_bend_nm=cb_r;}
        cg_error=0;
    }

    let arc_ptr=m_take(8);
    cm_cable_sample_slack(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom,zero,6,0,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
    let l_taut=load64(arc_ptr);
    let chosen_s=one;
    let is_taut_clamped=0;

    if phys_len_nm>0 {
        let target_mm=cm_cables_nm_to_mm_f(phys_len_nm);
        if f64_to_i64_round(f64_mul(f64_sub(l_taut,target_mm),f64_from_i64(1000)))>=0 {
            chosen_s=zero;
            is_taut_clamped=1;
        }else {
            cm_cable_sample_slack(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom,one,6,0,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
            let l_nom=load64(arc_ptr);
            if f64_to_i64_round(f64_mul(f64_sub(l_nom,target_mm),f64_from_i64(1000)))>=0 {
                let lo=zero;let hi=one;let bi=0;
                while bi<10 {
                    let mid=f64_div(f64_add(lo,hi),two);
                    cm_cable_sample_slack(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom,mid,6,0,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
                    let lm=load64(arc_ptr);
                    if f64_to_i64_round(f64_mul(f64_sub(lm,target_mm),f64_from_i64(1000)))>=0 {hi=mid;}
                    else {lo=mid;}
                    bi=bi+1;
                }
                chosen_s=f64_div(f64_add(lo,hi),two);
            }else {
                let s_seam=f64_add(one,f64_div(one,f64_from_i64(10000)));
                let skip_bisect=0;
                if nw==2 {
                    cm_cable_sample_slack(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom,s_seam,6,0,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
                    if f64_to_i64_round(f64_mul(f64_sub(load64(arc_ptr),target_mm),f64_from_i64(1000)))>=0 {
                        chosen_s=one;skip_bisect=1;
                    }
                }
                if !skip_bisect {
                    let lo=one;if nw==2 {lo=s_seam;}
                    let hi=two;
                    let ex=0;
                    while ex<4 {
                        cm_cable_sample_slack(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom,hi,6,0,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
                        if f64_to_i64_round(f64_mul(f64_sub(load64(arc_ptr),target_mm),f64_from_i64(1000)))>=0 {ex=4;}
                        else {lo=hi;hi=f64_mul(hi,two);ex=ex+1;}
                    }
                    let bi=0;
                    while bi<10 {
                        let mid=f64_div(f64_add(lo,hi),two);
                        cm_cable_sample_slack(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom,mid,6,0,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
                        let lm=load64(arc_ptr);
                        if f64_to_i64_round(f64_mul(f64_sub(lm,target_mm),f64_from_i64(1000)))>=0 {hi=mid;}
                        else {lo=mid;}
                        bi=bi+1;
                    }
                    chosen_s=f64_div(f64_add(lo,hi),two);
                }
            }
        }
    }

    let npts=cm_cable_sample_slack(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom,chosen_s,12,1,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
    let arc=load64(arc_ptr);
    if out_stats {
        let min_r=f64_from_i64(999);
        let u=m_take(24);let v=m_take(24);let cr=m_take(24);
        let s=1;
        while s<npts-1 {
            let pa_s=out_pts+(s-1)*24;let pb_s=out_pts+s*24;let pc_s=out_pts+(s+1)*24;
            k=0;
            while k<3 {
                store64(u+k*8,f64_sub(load64(pb_s+k*8),load64(pa_s+k*8)));
                store64(v+k*8,f64_sub(load64(pc_s+k*8),load64(pb_s+k*8)));
                k=k+1;
            }
            let la=cm_cables_dist_f3(pa_s,pb_s);
            let lb=cm_cables_dist_f3(pb_s,pc_s);
            let lc=cm_cables_dist_f3(pa_s,pc_s);
            cm_cables_cross_f3(cr,u,v);
            let area2=f64_sqrt(cm_cables_dot_f3(cr,cr));
            if f64_to_i64_round(f64_mul(area2,f64_from_i64(100000)))>0 {
                let rad_cur=f64_div(f64_mul(la,f64_mul(lb,lc)),f64_mul(two,area2));
                if f64_to_i64_round(f64_mul(rad_cur,f64_from_i64(1000)))<f64_to_i64_round(f64_mul(min_r,f64_from_i64(1000))) {
                    min_r=rad_cur;
                }
            }
            s=s+1;
        }
        let mil=f64_from_i64(1000000);
        let arc_nm=f64_to_i64_round(f64_mul(arc,mil));
        let min_r_nm=f64_to_i64_round(f64_mul(min_r,mil));
        let taut_nm=arc_nm;
        if !is_taut_clamped {
            taut_nm=f64_to_i64_round(f64_mul(l_taut,mil));
            if taut_nm>arc_nm {taut_nm=arc_nm;}
        }
        let flags=0;
        if (phys_len_nm>0 && taut_nm>phys_len_nm+100000) || (max_len_nm>0 && arc_nm>max_len_nm+100000) {
            flags=flags|1;
        }
        if !(flags&1) && min_slack_nm>0 {
            if phys_len_nm>0 {
                if phys_len_nm-taut_nm<min_slack_nm {flags=flags|2;}
            }else if max_len_nm>0 {
                if max_len_nm-arc_nm<min_slack_nm {flags=flags|2;}
            }
        }
        if eff_bend_nm>0 && min_r_nm<eff_bend_nm {
            flags=flags|4;
        }
        store64(out_stats,arc_nm);
        store64(out_stats+8,min_r_nm);
        store64(out_stats+16,taut_nm);
        store64(out_stats+24,flags);
    }
    return npts;
}

fn cm_cables_trig_tab(nsegs,ca_out,sa_out) {
    if nsegs==5 {
        store64(ca_out,1000000);store64(sa_out,0);
        store64(ca_out+8,309017);store64(sa_out+8,951057);
        store64(ca_out+16,-809017);store64(sa_out+16,587785);
        store64(ca_out+24,-809017);store64(sa_out+24,-587785);
        store64(ca_out+32,309017);store64(sa_out+32,-951057);
        return 1;
    }
    if nsegs==6 {
        store64(ca_out,1000000);store64(sa_out,0);
        store64(ca_out+8,500000);store64(sa_out+8,866025);
        store64(ca_out+16,-500000);store64(sa_out+16,866025);
        store64(ca_out+24,-1000000);store64(sa_out+24,0);
        store64(ca_out+32,-500000);store64(sa_out+32,-866025);
        store64(ca_out+40,500000);store64(sa_out+40,-866025);
        return 1;
    }
    if nsegs==8 {
        store64(ca_out,1000000);store64(sa_out,0);
        store64(ca_out+8,707107);store64(sa_out+8,707107);
        store64(ca_out+16,0);store64(sa_out+16,1000000);
        store64(ca_out+24,-707107);store64(sa_out+24,707107);
        store64(ca_out+32,-1000000);store64(sa_out+32,0);
        store64(ca_out+40,-707107);store64(sa_out+40,-707107);
        store64(ca_out+48,0);store64(sa_out+48,-1000000);
        store64(ca_out+56,707107);store64(sa_out+56,-707107);
        return 1;
    }
    if nsegs==10 {
        store64(ca_out,1000000);store64(sa_out,0);
        store64(ca_out+8,809017);store64(sa_out+8,587785);
        store64(ca_out+16,309017);store64(sa_out+16,951057);
        store64(ca_out+24,-309017);store64(sa_out+24,951057);
        store64(ca_out+32,-809017);store64(sa_out+32,587785);
        store64(ca_out+40,-1000000);store64(sa_out+40,0);
        store64(ca_out+48,-809017);store64(sa_out+48,-587785);
        store64(ca_out+56,-309017);store64(sa_out+56,-951057);
        store64(ca_out+64,309017);store64(sa_out+64,-951057);
        store64(ca_out+72,809017);store64(sa_out+72,-587785);
        return 1;
    }
    let two_pi=0x401921fb54442d18;
    let fnseg=f64_from_i64(nsegs);
    let mil=f64_from_i64(1000000);
    let kt=0;
    while kt<nsegs {
        let ang=f64_div(f64_mul(two_pi,f64_from_i64(kt)),fnseg);
        store64(ca_out+kt*8,f64_to_i64_round(f64_mul(f64_cos(ang),mil)));
        store64(sa_out+kt*8,f64_to_i64_round(f64_mul(f64_sin(ang),mil)));
        kt=kt+1;
    }
    return 1;
}
