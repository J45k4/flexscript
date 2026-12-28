// Sweep rigid triangle meshes along a chain of joint motions. Fractions use
// 1e8 units per interval, angles use microdegrees and coordinates use nm.
// A segment is split at every keyframe, so each input is monotone. Each step
// stores the next (parent) step, a displacement or a pivot, its world axis,
// a signed rotation and the easing interval. Shared tails are rigid motion.
global CM_PATH_TOL=50000;
global CM_PATH_MAX_PROBES=8192;

fn cm_path_op(parent,vec,axis,angle,easing) {
    let op=m_take(40);
    store64(op,parent);store64(op+8,vec);store64(op+16,axis);
    store64(op+24,angle);store64(op+32,easing);
    return op;
}

fn cm_path_ease(u,curve) {
    if !curve || !u || u==CM_PATH_ONE {return u;}
    if load64(curve+16) {return cm_path_bar_ease(cm_path_ease(u,load64(curve)),load64(curve+16));}
    // Normalized change of s(x) = 3x^2 - 2x^3 on [a,b]. Factoring
    // out (b-a) also handles very short subintervals near a flat endpoint.
    let a=load64(curve);let b=load64(curve+8);let x=a+cm_path_scalar(b-a,u);
    let num=3*(a+x)-2*((a*a+a*x+x*x)/CM_PATH_ONE);
    let den=3*(a+b)-2*((a*a+a*b+b*b)/CM_PATH_ONE);
    if den<=0 {return u;}
    return cad_clamp_int(u*num/den,0,CM_PATH_ONE);
}

fn cm_path_spin(origin,axis,angle) {
    let t=ca_identity();
    let rad=pc_radians(angle);
    let c=pc_sincos_component(f64_cos(rad));let s=pc_sincos_component(f64_sin(rad));
    let i=0;
    while i<3 {
        let j=0;
        while j<3 {
            let v=load64(axis+i*8)*load64(axis+j*8)*(1000000-c);
            if i==j {v=v+c*1000000000000;}
            else {
                let w=load64(axis+(3-i-j)*8)*s*1000000;
                if (i+1)%3==j {v=v-w;}else {v=v+w;}
            }
            store64(t+(i*3+j)*8,v/1000000000000);j=j+1;
        }
        i=i+1;
    }
    let p=ca_point(t,origin);i=0;
    while i<24 {store64(t+72+i,load64(origin+i)-load64(p+i));i=i+8;}
    return t;
}

fn cm_path_delta(chain,u) {
    let t=ca_identity();
    while chain {
        let v=load64(chain+8);let q=cm_path_ease(u,load64(chain+32));
        if load64(chain+16) {
            let r=cm_path_spin(v,load64(chain+16),cm_path_scalar(load64(chain+24),q));
            t=ca_product(r,t);
        }else {
            let k=0;
            while k<24 {
                store64(t+72+k,load64(t+72+k)+cm_path_scalar(load64(v+k),q));k=k+8;
            }
        }
        chain=load64(chain);
    }
    return t;
}

fn cm_path_length(x,y,z) {
    let a=(cg_abs(x)+999)/1000;let b=(cg_abs(y)+999)/1000;let c=(cg_abs(z)+999)/1000;
    if !a && !b && !c {return 0;}
    return (cg_sqrt(a*a+b*b+c*c)+1)*1000;
}

// A conservative bound on the distance any vertex can travel in a unit of
// path time. For a hinge this is radius * angle. For nested hinges the
// child's displacement also enlarges the parent's radius. The smoothstep
// derivative 6t(1-t) is nonnegative and concave on [0,1]. Its area on any
// subinterval is at least the triangle below its peak, so the peak speed
// is at most twice the average on that subinterval.
// Keep per-axis bounds so sliding along a flush face can be excluded cheaply.
fn cm_path_body(body,chain) {
    let rec=m_take(56);cad_clear_bytes(rec,56);store64(rec,body);store64(rec+8,chain);
    let op=chain;let speed=0;let shift=0;
    while op {
        let v=load64(op+8);let axis=load64(op+16);
        let factor=1;let curve=load64(op+32);
        if curve {factor=2;if load64(curve+16) {factor=load64(curve+8);}}
        let length=0;let k=0;
        if !axis {
            length=cm_path_length(load64(v),load64(v+8),load64(v+16));
            while k<24 {
                store64(rec+24+k,load64(rec+24+k)+cg_abs(load64(v+k))*factor);k=k+8;
            }
            shift=shift+length;
        }else {
            let ext=m_take(24);
            while k<24 {
                let d=cg_abs(load64(body+64+k)-load64(v+k));let e=cg_abs(load64(body+88+k)-load64(v+k));
                if e>d {d=e;}
                if !load64(axis+(k+8)%24) && !load64(axis+(k+16)%24) {d=0;}
                store64(ext+k,d);k=k+8;
            }
            let radius=cm_path_length(load64(ext),load64(ext+8),load64(ext+16))+shift;
            length=1+f64_to_i64_round(f64_mul(f64_from_i64(radius),pc_radians(cg_abs(load64(op+24)))));
            k=0;
            while k<24 {
                if load64(axis+(k+8)%24) || load64(axis+(k+16)%24) {
                    store64(rec+24+k,speed+length*factor);
                }
                k=k+8;
            }
            let extra=length;if extra>2*radius {extra=2*radius;}
            shift=shift+extra;
        }
        speed=speed+length*factor;
        if speed>1000000000000 {cg_fail("Motion exceeds sweep bounds");return rec;}
        op=load64(op);
    }
    store64(rec+16,speed);
    return rec;
}

// A common rigid transform preserves distance. Drop shared parent motion
// for the search (e.g. a pane and its swinging door), while retaining the
// original paths for reconstructing world-space collision witnesses.
fn cm_path_relative(path,other) {
    let head=load64(path+8);let parent=load64(other+8);
    if !head || !parent {return path;}
    let shared=head;let found=0;
    while shared && !found {
        let p=parent;
        while p && p!=shared {p=load64(p);}
        if p {found=1;}
        else {shared=load64(shared);}
    }
    if !shared {return path;}
    let local=0;let tail=0;let p=head;
    while p!=shared {
        let copy=cm_path_op(0,load64(p+8),load64(p+16),load64(p+24),load64(p+32));
        if tail {store64(tail,copy);}else {local=copy;}
        tail=copy;p=load64(p);
    }
    return cm_path_body(load64(path),local);
}

fn cm_path_pose(rec,u) {
    let b=load64(rec);let chain=load64(rec+8);
    if !chain || !u {return b;}
    return cm_motion_transform_body(b,ca_identity(),cm_path_delta(chain,u));
}

fn cm_path_release(rec,body) {
    if body && body!=load64(rec) {
        syscall(11,load64(body+16),load64(body+24),0,0,0,0);
        syscall(11,load64(body+32),load64(body+40),0,0,0,0);
    }
    return 0;
}

fn cm_path_boxes(a,b,x,y,z) {
    return load64(a+24)+x>load64(b) && load64(b+24)+x>load64(a)
        && load64(a+32)+y>load64(b+8) && load64(b+32)+y>load64(a+8)
        && load64(a+40)+z>load64(b+16) && load64(b+40)+z>load64(a+16);
}

// Two independently driven bodies may undergo exactly the same motion.
// Such a pair neither needs subdivision nor exercises a closing gap.
fn cm_path_same(a,b) {
    let p=load64(a+8);let q=load64(b+8);
    while p!=q {
        if !p || !q || load64(p+24)!=load64(q+24) {return 0;}
        let u=load64(p+32);let v=load64(q+32);
        if u!=v && (!u || !v || load64(u+16) || load64(v+16)
            || load64(u)!=load64(v) || load64(u+8)!=load64(v+8)) {return 0;}
        let offset=8;
        while offset<=16 {
            let x=load64(p+offset);let y=load64(q+offset);
            if x!=y && (!x || !y || load64(x)!=load64(y) || load64(x+8)!=load64(y+8)
                || load64(x+16)!=load64(y+16)) {return 0;}
            offset=offset+8;
        }
        p=load64(p);q=load64(q);
    }
    return 1;
}

fn cm_path_candidate(a,b,limit) {
    if cm_path_same(a,b) {return 0;}
    return cm_path_boxes(load64(a)+64,load64(b)+64,
        limit+load64(a+24)+load64(b+24),limit+load64(a+32)+load64(b+32),limit+load64(a+40)+load64(b+40));
}

fn cm_path_bound(speed,half) {
    if !speed {return 0;}
    return cm_path_scalar(speed,half)+1;
}

// Rotate just the enclosing box before paying to transform the triangles.
// Each output coordinate attains its extrema at the input corner selected
// by the signs of its matrix row. The same integer rounding is applied to
// the full dot product in cm_motion_transform_body.
fn cm_path_probe_box(body,delta) {
    if !delta {return body+64;}
    let box=m_take(48);let i=0;
    while i<24 {
        let low=0;let high=0;let k=0;
        while k<24 {
            let coeff=load64(delta+i*3+k);
            let a=load64(body+64+k)*coeff;let b=load64(body+88+k)*coeff;
            if a<b {low=low+a;high=high+b;}else {low=low+b;high=high+a;}
            k=k+8;
        }
        store64(box+i,low/1000000+load64(delta+72+i));
        store64(box+24+i,high/1000000+load64(delta+72+i));i=i+8;
    }
    return box;
}

fn cm_path_bvh_shift(a,b,na,nb,tx,ty,tz,x,y,z,axis,limit,scratch) {
    if load64(na+24)+tx+x<=load64(nb) || load64(nb+24)+x<=load64(na)+tx
        || load64(na+32)+ty+y<=load64(nb+8) || load64(nb+32)+y<=load64(na+8)+ty
        || load64(na+40)+tz+z<=load64(nb+16) || load64(nb+40)+z<=load64(na+16)+tz {return 0;}
    let la=load64(na+48);let lb=load64(nb+48);
    if la<0 && lb<0 {
        let i=0;
        while i< -la {
            let sa=load64(a+16)+(load64(na+56)+i)*144;let j=0;
            let ax0=load64(sa+72)+tx;let ay0=load64(sa+80)+ty;let az0=load64(sa+88)+tz;
            let ax1=load64(sa+96)+tx;let ay1=load64(sa+104)+ty;let az1=load64(sa+112)+tz;
            while j< -lb {
                let tb=load64(b+16)+(load64(nb+56)+j)*144+72;
                if ax1+x>load64(tb) && load64(tb+24)+x>ax0
                    && ay1+y>load64(tb+8) && load64(tb+32)+y>ay0
                    && az1+z>load64(tb+16) && load64(tb+40)+z>az0 {
                    if axis<0 {return 1;}
                    store64(scratch,load64(sa)+tx);store64(scratch+8,load64(sa+8)+ty);store64(scratch+16,load64(sa+16)+tz);
                    store64(scratch+24,load64(sa+24)+tx);store64(scratch+32,load64(sa+32)+ty);store64(scratch+40,load64(sa+40)+tz);
                    store64(scratch+48,load64(sa+48)+tx);store64(scratch+56,load64(sa+56)+ty);store64(scratch+64,load64(sa+64)+tz);
                    store64(scratch+120,load64(sa+120));store64(scratch+128,load64(sa+128));store64(scratch+136,load64(sa+136));
                    if !cm_path_slide_separated(scratch,tb-72,axis,x,y,z,limit) {return 1;}
                }
                j=j+1;
            }
            i=i+1;
        }
        return 0;
    }
    if la>=0 && (lb<0 || (load64(na+24)-load64(na)+load64(na+32)-load64(na+8)+load64(na+40)-load64(na+16))
        >=(load64(nb+24)-load64(nb)+load64(nb+32)-load64(nb+8)+load64(nb+40)-load64(nb+16))) {
        return cm_path_bvh_shift(a,b,load64(a+32)+la*64,nb,tx,ty,tz,x,y,z,axis,limit,scratch)
            || cm_path_bvh_shift(a,b,load64(a+32)+load64(na+56)*64,nb,tx,ty,tz,x,y,z,axis,limit,scratch);
    }
    return cm_path_bvh_shift(a,b,na,load64(b+32)+lb*64,tx,ty,tz,x,y,z,axis,limit,scratch)
        || cm_path_bvh_shift(a,b,na,load64(b+32)+load64(nb+56)*64,tx,ty,tz,x,y,z,axis,limit,scratch);
}

fn cm_path_interval_bound(rec,lo,mid,hi,out,local_out) {
    let body=load64(rec);let op=load64(rec+8);
    let dx=0;let dy=0;let dz=0;let reach=0;let shift=0;
    let op_count=0;let op_ok=local_out!=0;
    while op {
        let op_idx=op_count;
        op_count=op_count+1;
        let curve=load64(op+32);
        let q_lo=cm_path_ease(lo,curve);
        let q_mid=cm_path_ease(mid,curve);
        let q_hi=cm_path_ease(hi,curve);
        let dq=q_hi-q_mid;if q_mid-q_lo>dq {dq=q_mid-q_lo;}
        let v=load64(op+8);let axis=load64(op+16);
        if !axis {
            let tlen=cm_path_length(load64(v),load64(v+8),load64(v+16));
            let step_len=0;
            if dq {
                step_len=cm_path_bound(tlen,dq);
                dx=dx+cm_path_bound(cg_abs(load64(v)),dq);
                dy=dy+cm_path_bound(cg_abs(load64(v+8)),dq);
                dz=dz+cm_path_bound(cg_abs(load64(v+16)),dq);
            }
            let disp0=0;
            if q_hi {disp0=cm_path_bound(tlen,q_hi);}
            if op_ok && op_idx<8 {
                let e=local_out+8+op_idx*64;
                store64(e,0);store64(e+8,step_len);store64(e+16,disp0);
            }
            shift=shift+disp0;reach=reach+step_len;
        }else {
            let mx=load64(axis+8) || load64(axis+16);
            let my=load64(axis) || load64(axis+16);
            let mz=load64(axis) || load64(axis+8);
            let ex=0;let ey=0;let ez=0;
            if mx {
                let a_=cg_abs(load64(body+64)-load64(v));let b_=cg_abs(load64(body+88)-load64(v));
                ex=a_;if b_>ex {ex=b_;}
            }
            if my {
                let a_=cg_abs(load64(body+72)-load64(v+8));let b_=cg_abs(load64(body+96)-load64(v+8));
                ey=a_;if b_>ey {ey=b_;}
            }
            if mz {
                let a_=cg_abs(load64(body+80)-load64(v+16));let b_=cg_abs(load64(body+104)-load64(v+16));
                ez=a_;if b_>ez {ez=b_;}
            }
            let radius=cm_path_length(ex,ey,ez)+shift;
            let r_um=(radius+999)/1000;
            let step_len=0;let dtheta_urad=0;
            if dq {
                let dtheta=cm_path_scalar(cg_abs(load64(op+24)),dq)+1;
                dtheta_urad=(dtheta*17453293+999999999)/1000000000;
                step_len=(r_um*dtheta_urad+999)/1000+1;
            }
            if mx {dx=dx+step_len;}
            if my {dy=dy+step_len;}
            if mz {dz=dz+step_len;}
            let disp0=0;let qhi_urad=0;
            if q_hi {
                let ath=cm_path_scalar(cg_abs(load64(op+24)),q_hi)+1;
                qhi_urad=(ath*17453293+999999999)/1000000000;
                disp0=(r_um*qhi_urad+999)/1000+1;
                if disp0>2*radius {disp0=2*radius;}
            }
            if op_ok && op_idx<8 {
                let e=local_out+8+op_idx*64;
                let masks=0;if mx {masks=masks|1;}if my {masks=masks|2;}if mz {masks=masks|4;}
                store64(e,1);store64(e+8,load64(v));store64(e+16,load64(v+8));store64(e+24,load64(v+16));
                store64(e+32,masks);store64(e+40,dtheta_urad);store64(e+48,qhi_urad);
            }
            shift=shift+disp0;reach=reach+step_len;
        }
        op=load64(op);
    }
    store64(out,dx);store64(out+8,dy);store64(out+16,dz);store64(out+24,reach);
    if op_ok && op_count>=1 && op_count<=8 {
        store64(local_out,op_count);
        return local_out;
    }
    return 0;
}

fn cm_path_chain_safe(chain,lo,mid,hi,safe,scale) {
    let op=chain;
    while op {
        let curve=load64(op+32);
        if curve {
            let q_lo=cm_path_ease(lo,curve);
            let q_mid=cm_path_ease(mid,curve);
            let q_hi=cm_path_ease(hi,curve);
            let dq=q_hi-q_mid;if q_mid-q_lo>dq {dq=q_mid-q_lo;}
            let qs_lo=q_mid-cm_path_ease(mid-safe,curve);
            let qs_hi=cm_path_ease(mid+safe,curve)-q_mid;
            let ds=qs_hi;if qs_lo>ds {ds=qs_lo;}
            if ds*1024>dq*scale {return 0;}
        }
        op=load64(op);
    }
    return 1;
}

// Clear, failing witness, or undecided. A midpoint farther than the full
// remaining relative travel certifies the entire interval. Never turn a
// budget/mesh failure into a pass. Evidence holds u, gap and probe count.
fn cm_path_midpoint(a,b,lo,hi,limit,evidence,safe_out) {
    let mid=(lo+hi)/2;let half=hi-mid;
    store64(safe_out,0);
    let ba=m_take(32);let bb_b=m_take(32);
    let la_buf=m_take(520);let lb_buf=m_take(520);
    let local_a=cm_path_interval_bound(a,lo,mid,hi,ba,la_buf);
    let local_b=cm_path_interval_bound(b,lo,mid,hi,bb_b,lb_buf);
    let x=limit+load64(ba)+load64(bb_b);
    let y=limit+load64(ba+8)+load64(bb_b+8);
    let z=limit+load64(ba+16)+load64(bb_b+16);
    let reach_a=load64(ba+24);let reach_b=load64(bb_b+24);
    let reach=reach_a+reach_b;
    let aa=load64(a);let bb=load64(b);
    let da=0;let db=0;
    if load64(a+8) {da=cm_path_delta(load64(a+8),mid);}
    if load64(b+8) {db=cm_path_delta(load64(b+8),mid);}
    store64(evidence+16,load64(evidence+16)+1);
    let box_a=cm_path_probe_box(aa,da);
    let box_b=cm_path_probe_box(bb,db);
    if !cm_path_boxes(box_a,box_b,x,y,z) {return 0;}
    let d_lb=cm_col_gjk_lower_bound(aa,da,box_a,bb,db,box_b,limit+reach);
    if d_lb>limit+reach {return 0;}
    let limit_clear=0;
    if d_lb<=0 {
        if cm_col_mesh_pair_overlap_xform(aa,da,box_a,bb,db,box_b,CM_PATH_TOL) {
            store64(evidence,mid);store64(evidence+8,0);return 1;
        }
    }else if limit>0 && d_lb>limit {limit_clear=1;}
    let proj_axis=cm_path_projection_axis(a,b);
    if proj_axis>=0 && da && !db {
        let scratch=m_take(144);
        if !cm_path_bvh_shift(aa,bb,load64(aa+32)+load64(aa+48)*64,load64(bb+32)+load64(bb+48)*64,
            load64(da+72),load64(da+80),load64(da+88),x,y,z,proj_axis,limit,scratch) {return 0;}
    }
    let resolution=CM_PATH_TOL/2;
    if limit {resolution=500;}
    if d_lb<=0 {
        let shallow=cm_path_boxes(box_a,box_b,0,0,0) && !cm_path_boxes(box_a,box_b,-CM_PATH_TOL,-CM_PATH_TOL,-CM_PATH_TOL)
            && cm_col_mesh_pair_overlap_xform(aa,da,box_a,bb,db,box_b,0);
        if limit {
            if shallow {store64(evidence,mid);store64(evidence+8,0);return 1;}
        }else if shallow {
            if reach>resolution {return 2;}
            return 0;
        }
    }
    if !limit && reach<=resolution {return 0;}
    let scale=0;
    let gjk_carve=0;
    if d_lb>limit && reach>resolution {
        let s_lb=((d_lb-limit-1)*1024)/reach;
        if s_lb>=256 {scale=s_lb;gjk_carve=1;}
    }
    if !gjk_carve {
        let gap_ptr=m_take(8);store64(gap_ptr,limit);
        let scale_ptr=m_take(8);store64(scale_ptr,0);
        let status=cm_col_xform_swept_distance(aa,da,bb,db,x,y,z,limit,reach_a,reach_b,local_a,local_b,resolution,limit_clear,gap_ptr,scale_ptr);
        if status==1 {store64(evidence,mid);store64(evidence+8,load64(gap_ptr));return 1;}
        if status==0 {return 0;}
        if reach<=resolution {return 0;}
        scale=load64(scale_ptr);
    }
    let safe=0;
    if scale>=256 && half>=4 {
        if scale>=768 {safe=(half*3)>>2;}
        else if scale>=512 {safe=half>>1;}
        else {safe=half>>2;}
        if half>=800 && !(mid%200) {safe=(safe/200)*200;}
        while safe>0 && (!cm_path_chain_safe(load64(a+8),lo,mid,hi,safe,scale)
            || !cm_path_chain_safe(load64(b+8),lo,mid,hi,safe,scale)) {
            safe=safe>>1;
            if half>=800 && !(mid%200) {safe=(safe/200)*200;}
        }
        if (mid-safe)-lo<2 || hi-(mid+safe)<2 {safe=0;}
    }
    store64(safe_out,safe);
    return 2;
}

fn cm_path_probe(a,b,lo,hi,limit,evidence) {
    if load64(evidence+16)>=CM_PATH_MAX_PROBES || hi-lo<2 {return -1;}
    let safe_ptr=m_take(8);store64(safe_ptr,0);
    let mark=m_mark();
    let result=cm_path_midpoint(a,b,lo,hi,limit,evidence,safe_ptr);
    let safe=load64(safe_ptr);
    m_reset(mark);
    if result!=2 {return result;}
    let mid=(lo+hi)/2;
    let left_hi=mid-safe;let right_lo=mid+safe;
    if left_hi>lo {
        result=cm_path_probe(a,b,lo,left_hi,limit,evidence);
        if result {return result;}
    }
    if right_lo<hi {
        return cm_path_probe(a,b,right_lo,hi,limit,evidence);
    }
    return 0;
}

// Two geared shafts can turn many revolutions between keyframes. A single
// probe budget for that entire move can run out even with well separated
// flanks. Partition the original time domain, preserving the easing, the
// unwrapped angles and the absolute witness time. Bound total work and
// propagate the first collision or inconclusive span without skipping it.
fn cm_path_search(a,b,lo,hi,limit,evidence) {
    if !limit && !lo && hi==CM_PATH_ONE {
        let intervals=cm_planar_intervals(a,b);
        if intervals {
            store64(evidence+16,load64(evidence+16)+intervals);
            return 0;
        }
    }
    let p=load64(a+8);let q=load64(b+8);
    if !p && q {return cm_path_probe(b,a,lo,hi,limit,evidence);}
    if !p || !q || load64(p) || load64(q) || !load64(p+16) || !load64(q+16) {
        return cm_path_probe(a,b,lo,hi,limit,evidence);
    }
    let angle=cg_abs(load64(p+24));let other=cg_abs(load64(q+24));
    if other>angle {angle=other;}
    let spans=cad_clamp_int(1+(angle-1)/1440000000,1,8);
    if spans==1 {return cm_path_probe(a,b,lo,hi,limit,evidence);}
    let start=lo;let i=1;let total=load64(evidence+16);
    while i<=spans {
        let end=lo+(hi-lo)*i/spans;
        store64(evidence+16,0);
        let result=cm_path_probe(a,b,start,end,limit,evidence);
        total=total+load64(evidence+16);store64(evidence+16,total);
        if result {return result;}
        start=end;i=i+1;
    }
    return 0;
}

fn cm_path_track(clip,mate) {
    let tr=pc_first(j_get(clip,"tracks"));
    while tr {
        let target=j_string(tr,"mateId");
        if m_eq(target,j_string(mate,"id")) || m_eq(target,j_string(mate,"name")) {return tr;}
        tr=load64(tr+24);
    }
    return 0;
}

fn cm_path_curve(track,t0,t1) {
    if !track || m_eq(j_string(track,"easing"),"linear") {return 0;}
    let key=pc_first(j_get(track,"keyframes"));
    while key && load64(key+24) {
        let lo=cm_motion_num_ms(key,"t");let hi=cm_motion_num_ms(load64(key+24),"t");
        if t0>=lo && t1<=hi && hi>lo {
            return cg_v((t0-lo)*CM_PATH_ONE/(hi-lo),(t1-lo)*CM_PATH_ONE/(hi-lo),0);
        }
        key=load64(key+24);
    }
    return 0;
}

fn cm_path_distance(m) {
    let value=j_get(j_get(m,"electricDrive"),"positionMm");
    if !value {value=j_get(m,"sweepDistanceMm");}
    if value {return cg_number(value);}
    return 0;
}

// A geared follower inherits the driver's time curve, even across a train
// of gears. When both are keyed, equal endpoint angles alone are insufficient.
fn cm_path_drive_curve(data,right,id,track,clip,from,to) {
    let curve=cm_path_curve(track,from,to);
    let follower=0;let driven=id;
    let couplings=j_get(data,"couplings");let remaining=cg_j_count(couplings);
    while remaining>=0 {
        let cp=pc_first(couplings);let parent=0;
        while cp {
            if m_eq(j_string(cp,"type"),"four_bar") && cm_mrc_coupling_uses_mate(cp,id)
                && !m_eq(j_string(cp,"inputMateId"),id) {
                if parent || follower || track || !m_eq(id,driven) {
                    return cg_fail("Cannot bound a chained or independently keyed four-bar follower");
                }
                follower=cp;parent=j_string(cp,"inputMateId");
            }
            if m_eq(j_string(cp,"type"),"gear") && m_eq(j_string(cp,"slaveMateId"),id) {
                if parent {return cg_fail("Multiple drivers for the same gear");}
                parent=j_string(cp,"masterMateId");
            }
            cp=load64(cp+24);
        }
        if !parent {
            if follower {return cm_path_bar_curve(data,right,follower,driven,curve);}
            return curve;
        }
        id=parent;remaining=remaining-1;
        let driver=cm_path_track(clip,pc_find(j_get(data,"mates"),id));
        if driver {
            let other=cm_path_curve(driver,from,to);
            if track && curve!=other && (!curve || !other || load64(curve)!=load64(other)
                || load64(curve+8)!=load64(other+8)) {
                return cg_fail("Conflicting timing on geared tracks");
            }
            track=driver;curve=other;
        }
    }
    return cg_fail("Cyclic gear coupling");
}

fn cm_path_joint_step(left,right,m0,m1,poses,clip,from,to) {
    let id=j_string(m0,"id");let track=cm_path_track(clip,m0);
    let angle=0;let distance=0;
    if m_eq(j_string(m0,"type"),"revolute") {
        angle=cm_couplings_get_deg_nm(right,id)-cm_couplings_get_deg_nm(left,id);
    }else {distance=cm_path_distance(m1)-cm_path_distance(m0);}
    let key=pc_first(j_get(track,"keyframes"));
    let positional=j_get(key,"position") || j_get(key,"rotation");
    if !angle && !distance && !positional {
        // A rocker can reverse and finish at the same angle. Do not lose
        // such a motion by treating equal endpoints as a stationary part.
        let cp=pc_first(j_get(left,"couplings"));
        while cp {
            if m_eq(j_string(cp,"type"),"four_bar") && (m_eq(j_string(cp,"outputMateId"),id)
                || m_eq(j_string(cp,"couplerMateId"),id)) {
                let input=j_string(cp,"inputMateId");
                if cm_couplings_get_deg_nm(left,input)!=cm_couplings_get_deg_nm(right,input) {
                    return cg_fail("Cannot bound a four-bar follower with coincident endpoints");
                }
            }
            cp=load64(cp+24);
        }
        return 0;
    }
    let curve=cm_path_drive_curve(left,right,id,track,clip,from,to);
    if cg_error {return 0;}
    let ref=j_get(m0,"a");let owner=j_string(ref,"instanceId");let parent=ca_identity();
    if m_len(owner) {
        parent=cm_mrc_pose_for(poses,owner);
        if !parent {return cg_fail("Missing parent pose");}
    }
    let c0=pc_connector(left,ref);let frame=ca_product(parent,pc_pose_frame(c0,"position"));
    if angle {
        let axis=cg_v(load64(frame+16),load64(frame+40),load64(frame+64));
        return cm_path_op(0,frame+72,axis,angle,curve);
    }
    if distance {
        let vec=cm_mrc_world_dir(frame,0,0,distance);
        return cm_path_op(0,vec,0,0,curve);
    }
    let c1=pc_connector(right,j_get(m1,"a"));
    let finish=ca_product(parent,pc_pose_frame(c1,"position"));
    let dx=load64(finish+72)-load64(frame+72);let dy=load64(finish+80)-load64(frame+80);
    let dz=load64(finish+88)-load64(frame+88);
    let chain=0;
    if dx || dy || dz {chain=cm_path_op(0,cg_v(dx,dy,dz),0,0,curve);}
    // Connector rotation is intrinsic XYZ. Apply Z then Y then X about
    // their respective axes in the starting frame, then translate.
    let r0=pc_pose_vector(j_get(c0,"rotation"),0);let r1=pc_pose_vector(j_get(c1,"rotation"),0);
    let k=0;
    while k<24 {
        let delta=load64(r1+k)-load64(r0+k);
        if delta {
            let axis=cg_v(load64(frame+k),load64(frame+24+k),load64(frame+48+k));
            if !k {axis=cg_v(load64(parent),load64(parent+24),load64(parent+48));}
            else if k==8 {
                let rx=j_object();j_add(rx,"rotation",pc_pose_json(load64(r0),0,0));
                let fa=ca_product(parent,pc_pose_frame(rx,"position"));
                axis=cg_v(load64(fa+8),load64(fa+32),load64(fa+56));
            }
            chain=cm_path_op(chain,frame+72,axis,delta,curve);
        }
        k=k+8;
    }
    return chain;
}

fn cm_path_pose_matches(start,finish,chain) {
    if !start || !finish {return 0;}
    let expected=start;
    if chain {expected=ca_product(cm_path_delta(chain,CM_PATH_ONE),start);}
    let k=0;
    while k<96 {
        let tol=24;if k>=72 {tol=CM_PATH_TOL;}
        if cg_abs(load64(expected+k)-load64(finish+k))>tol {return 0;}
        k=k+8;
    }
    return 1;
}

// Construct a linked motion chain for every occurrence. The underlying
// solver supplies both anchors. A reversed, cyclic or otherwise unsupported
// mechanism must not silently pass as a straight chord between its anchors.
fn cm_path_build(bodies,left,right,p0,p1,clip,from,to,driver,interval) {
    let n=cg_count(bodies);let parents=m_take(n*8);let changes=m_take(n*8);
    let i=0;
    while i<n {store64(parents+i*8,-1);store64(changes+i*8,0);i=i+1;}
    let a=pc_first(j_get(left,"mates"));let b=pc_first(j_get(right,"mates"));
    while a && b {
        if !m_eq(j_string(a,"id"),j_string(b,"id")) {return cg_fail("Changing mate topology");}
        let child=cm_geo_index(bodies,j_string(j_get(a,"b"),"instanceId"));
        if child>=0 {
            let par=cm_geo_index(bodies,j_string(j_get(a,"a"),"instanceId"));
            let step=cm_path_joint_step(left,right,a,b,p0,clip,from,to);
            if cg_error {return 0;}
            // A sweep commanded from the output rocker traverses the same
            // locus as an input sweep, at a different rate. Report the
            // actual commanded angle at a collision, including back-drive.
            if driver && step && m_eq(j_string(a,"id"),driver) {store64(interval+16,load64(step+32));}
            if step || !load64(changes+child*8) {
                store64(parents+child*8,par);store64(changes+child*8,step);
            }
        }
        a=load64(a+24);b=load64(b+24);
    }
    if a || b {return cg_fail("Changing mate count");}
    // Link each operation's original tail once, before sharing these
    // chains with fixed children. Check for cycles before following links.
    let heads=m_take(n*8);i=0;
    while i<n {
        let cursor=load64(parents+i*8);let hops=0;let upper=0;
        while cursor>=0 && hops<n {
            if !upper {upper=load64(changes+cursor*8);}
            cursor=load64(parents+cursor*8);hops=hops+1;
        }
        if cursor>=0 {return cg_fail("Cyclic mate chain");}
        let local=load64(changes+i*8);let head=upper;
        if local {
            head=local;
            while load64(local) {local=load64(local);}
            store64(local,upper);
        }
        store64(heads+i*8,head);i=i+1;
    }
    let paths=cg_array();i=0;
    while i<n {
        let body=cg_at(bodies,i);let id=load64(body);let chain=load64(heads+i*8);
        let r0=cg_at(p0,i);let r1=cg_at(p1,i);
        if !r0 || !m_eq(load64(r0),id) {r0=ca_find(p0,id);}
        if !r1 || !m_eq(load64(r1),id) {r1=ca_find(p1,id);}
        if !r0 || !r1 || !cm_path_pose_matches(load64(r0+24),load64(r1+24),chain) {
            return cg_fail(m_cat("Unbounded trajectory for ",id));
        }
        cg_push(paths,cm_path_body(body,chain));
        if cg_error {return 0;}
        i=i+1;
    }
    return paths;
}

// Interval descriptors hold the command's response curve in their third
// slot. Clip times and single-frame labels are already in command units.
fn cm_path_value(desc,from,to,u) {
    if m_eq(load64(desc+8),"ms") {return from*1000000+cm_path_scalar((to-from)*1000000,u);}
    return from+cm_path_scalar(to-from,cm_path_ease(u,load64(desc+16)));
}

fn cm_path_label(desc,from,to,u) {
    let at=j_encode(cg_json_number(cm_path_value(desc,from,to,u)));
    if m_eq(load64(desc+8),"ms") {at=m_cat(at,"ms");}
    return m_cat(load64(desc),m_cat("@",at));
}

fn cm_path_unverified(plan,issues,message,a,b) {
    store64(plan+56,load64(plan+56)+1);
    return cm_mrc_add_issue(issues,"error","sweep_unverified",message,"",a,b);
}

fn cm_path_possible(a,b,limit) {
    return cm_path_candidate(a,b,limit) && cm_path_radial_candidate(a,b,limit)
        && cm_path_radial_candidate(b,a,limit);
}

fn cm_path_check_pair(plan,world_a,world_b,key,desc,from,to,issues,hits) {
    let minimum=load64(plan+16);let stack=load64(plan+24)*2;
    let limit=minimum+stack;
    if load8(key)&(CM_GEO_CONTACT|CM_GEO_SMALL_GAP) {limit=0;}
    if !cm_path_candidate(world_a,world_b,limit) {return 0;}
    let a=cm_path_relative(world_a,world_b);let b=cm_path_relative(world_b,world_a);
    if !cm_path_possible(a,b,limit) {return 0;}
    // A close running fit may be separated for the entire revolution
    // even when a clearance violation is possible. Prove these separately.
    let evidence=cg_v(0,0,0);let result=0;let collision=0;
    if !limit {
        result=cm_path_search(a,b,0,CM_PATH_ONE,0,evidence);
        collision=result==1;
    }else {
        result=cm_path_search(a,b,0,CM_PATH_ONE,limit,evidence);
        if result && cm_path_possible(a,b,0) {
            let ev0=cg_v(0,0,0);
            let r0=cm_path_search(a,b,0,CM_PATH_ONE,0,ev0);
            store64(evidence+16,load64(evidence+16)+load64(ev0+16));
            if r0 {
                store64(evidence,load64(ev0));
                store64(evidence+8,load64(ev0+8));
                result=r0;
                collision=r0==1;
            }
        }
    }
    store64(plan+40,load64(plan+40)+load64(evidence+16));
    if !result {return 0;}
    let na=load64(load64(a)+8);let nb=load64(load64(b)+8);
    if result<0 {
        return cm_path_unverified(plan,issues,m_cat("Cannot resolve interval of ",load64(desc)),na,nb);
    }
    let u=load64(evidence);let label=cm_path_label(desc,from,to,u);
    let issue=0;
    if collision {
        let aa=cm_path_pose(world_a,u);let bb=cm_path_pose(world_b,u);
        if aa && bb {
            issue=cm_geo_collision(aa,bb,label,issues,hits);
            store8(key,load8(key)|CM_GEO_HIT);
        }
        cm_path_release(world_a,aa);cm_path_release(world_b,bb);
        if !issue {return cm_path_unverified(plan,issues,"Cannot reconstruct collision",na,nb);}
    }else {
        issue=cm_geo_gap_issue(load64(a),load64(b),label,issues,load64(evidence+8),minimum,stack);
        store8(key,load8(key)|CM_GEO_SMALL_GAP);
    }
    let field=load64(desc+8);let value=cm_path_value(desc,from,to,u);
    j_add(issue,"betweenSamples",j_new(5,1));j_add(issue,field,cg_json_number(value));
    if collision {
        let row=load64(hits+40);
        j_add(row,"betweenSamples",j_new(5,1));j_add(row,field,cg_json_number(value));
    }
    return issue;
}

fn cm_path_check(plan,bodies,left,right,p0,p1,command,from,to,issues,hits,product,driver) {
    cg_begin();
    let desc=cg_v(load64(command),load64(command+8),0);
    let paths=cm_path_build(bodies,left,right,p0,p1,load64(command+16),from,to,driver,desc);
    if !paths || cg_error {
        let reason=cg_error;if !reason {reason="Cannot bound motion";}
        cg_begin();
        return cm_path_unverified(plan,issues,m_cat(load64(desc),m_cat(" - ",reason)),"","");
    }
    store64(plan+48,load64(plan+48)+1);
    if !product {cm_extra_interval(plan,paths,desc,from,to,issues);}
    let n=cg_count(paths);let i=0;
    cm_path_rc_begin();
    while i<n {
        let a=cg_at(paths,i);
        if load64(a+8) && (product || load64(load64(a)+56)) {
            let j=0;
            while j<n {
                let b=cg_at(paths,j);
                if (i<j || !load64(b+8)) && (product || load64(load64(b)+56)) && load64(a+8)!=load64(b+8) {
                    let key=cm_geo_pair(plan,i,j);
                    let threads=load64(plan+72);
                    if !(load8(key)&(CM_GEO_EXEMPT|CM_GEO_HIT)) && !(threads && cm_thread_pair(threads,i,j)
                        && cm_thread_stroke(threads,i,j,bodies,p0,a,b)) {
                        let found=cm_path_check_pair(plan,a,b,key,desc,from,to,issues,hits);
                        if product && found {cm_path_rc_end();return found;}
                    }
                }
                j=j+1;
            }
        }
        i=i+1;
    }
    cm_path_rc_end();
    return 0;
}
