// Fixed-axis rotations preserve both distance from the axis and axial height.
// Bounding those coordinates for each triangle gives a second, much tighter
// rejection test for turning wheels, rings and shafts inside nearby housings.
// A steered wheel has a tilted axis. For those rotations, project each
// triangle into a local orthogonal frame before building the same bounds.
// General motion uses the time-interval distance bound in swept-path.flex.

// Min projected radius is zero for a triangle containing the center. For
// other triangles it occurs at a vertex or inside a projected edge. Retain
// nm precision on small running fits. Beyond 1 m use micrometres to keep
// the squared lengths of edges (up to 2 m per component) in signed i64.
global cm_path_rc_on=0;
global cm_path_rc_buckets=0;
global cm_path_rc_bytes=0;

fn cm_path_rc_begin() {
    cm_path_rc_on=1;
    cm_path_rc_buckets=0;
    cm_path_rc_bytes=0;
    return 0;
}

fn cm_path_rc_end() {
    cm_path_rc_on=0;
    cm_path_rc_buckets=0;
    cm_path_rc_bytes=0;
    return 0;
}

fn cm_path_rc_hash(body,origin,axis_key) {
    let h=(body>>4)^(origin>>3)^(axis_key>>3);
    h=h^(h>>8);
    return h&255;
}

fn cm_path_rc_lookup(body,origin,axis_key) {
    if !cm_path_rc_on || !cm_path_rc_buckets {return 0;}
    let entry=load64(cm_path_rc_buckets+cm_path_rc_hash(body,origin,axis_key)*8);
    while entry {
        if load64(entry)==body && load64(entry+8)==origin && load64(entry+16)==axis_key {
            return load64(entry+24);
        }
        entry=load64(entry+32);
    }
    return 0;
}

fn cm_path_rc_bytes_for(body) {
    return load64(body+40)/2+load64(body+24)/9*2;
}

fn cm_path_rc_insert(body,origin,axis_key,buf,bytes) {
    if !cm_path_rc_on || !buf {return 0;}
    if !cm_path_rc_buckets {
        cm_path_rc_buckets=m_take(256*8);
        cad_clear_bytes(cm_path_rc_buckets,256*8);
    }
    let idx=cm_path_rc_hash(body,origin,axis_key);
    let entry=m_take(40);
    store64(entry,body);store64(entry+8,origin);store64(entry+16,axis_key);
    store64(entry+24,buf);store64(entry+32,load64(cm_path_rc_buckets+idx*8));
    store64(cm_path_rc_buckets+idx*8,entry);
    cm_path_rc_bytes=cm_path_rc_bytes+bytes;
    return buf;
}

fn cm_path_radial_triangle(tri,origin,k,out) {
    let a=(k+8)%24;let b=(k+16)%24;
    let scale=1;let i=0;
    while i<72 {
        if cg_abs(load64(tri+i+a)-load64(origin+a))>1000000000
            || cg_abs(load64(tri+i+b)-load64(origin+b))>1000000000 {scale=1000;}
        i=i+24;
    }
    let x=(load64(tri+48+a)-load64(origin+a))/scale;
    let y=(load64(tri+48+b)-load64(origin+b))/scale;
    let low=2000000000;let high=0;let pos=0;let neg=0;i=0;
    while i<72 {
        let u=(load64(tri+i+a)-load64(origin+a))/scale;
        let v=(load64(tri+i+b)-load64(origin+b))/scale;
        let r=cm_path_radius(x,y);
        if r<low {low=r;}if r>high {high=r;}
        let dx=u-x;let dy=v-y;let len2=dx*dx+dy*dy;
        let dot=-(x*dx+y*dy);let cross=x*dy-y*dx;
        if cross>0 {pos=1;}else if cross<0 {neg=1;}
        if dot>0 && dot<len2 {
            let sr=cm_path_isqrt(len2);
            let d=0;
            if sr>=1000 {
                if sr*sr<len2 {sr=sr+1;}
                d=cg_abs(cross)/sr;
            }else if len2>0 {
                let sr10=cm_path_isqrt(len2*1048576)+1;
                d=cg_abs(cross)*1024/sr10;
            }
            if d<low {low=d;}
        }
        x=u;y=v;i=i+24;
    }
    if pos!=neg {low=0;}
    store64(out,(low-3)*scale);store64(out+8,(high+3)*scale);
    return 0;
}

fn cm_path_aabb_cyl_separated(cb,origin,k,frame,r_lo,r_hi,z_lo,z_hi,pad) {
    if !frame {
        if load64(cb+64+k)>z_hi+pad || load64(cb+88+k)<z_lo-pad {return 1;}
        let a=(k+8)%24;let b=(k+16)%24;
        let x0=load64(cb+64+a)-load64(origin+a);let x1=load64(cb+88+a)-load64(origin+a);
        let y0=load64(cb+64+b)-load64(origin+b);let y1=load64(cb+88+b)-load64(origin+b);
        let dx0=0;if x0>0 {dx0=x0;}else if x1<0 {dx0=-x1;}
        let dy0=0;if y0>0 {dy0=y0;}else if y1<0 {dy0=-y1;}
        let dx1=cg_abs(x0);if cg_abs(x1)>dx1 {dx1=cg_abs(x1);}
        let dy1=cg_abs(y0);if cg_abs(y1)>dy1 {dy1=cg_abs(y1);}
        if dx1<=1000000000 && dy1<=1000000000 {
            if cm_path_radius(dx0,dy0)-1>r_hi+pad || cm_path_radius(dx1,dy1)+1+pad<r_lo {return 1;}
        }
        return 0;
    }
    let rx0=load64(cb+64)-load64(origin);let rx1=load64(cb+88)-load64(origin);
    let ry0=load64(cb+72)-load64(origin+8);let ry1=load64(cb+96)-load64(origin+8);
    let rz0=load64(cb+80)-load64(origin+16);let rz1=load64(cb+104)-load64(origin+16);
    if cg_abs(rx0)>5000000000 || cg_abs(rx1)>5000000000
        || cg_abs(ry0)>5000000000 || cg_abs(ry1)>5000000000
        || cg_abs(rz0)>5000000000 || cg_abs(rz1)>5000000000 {return 0;}
    let lo=0;let hi=0;let c0=0;let c1=0;let a_=0;let b_=0;
    // Z axis (row 2 of frame)
    c0=load64(frame+48);a_=rx0*c0;b_=rx1*c0;if a_<b_ {lo=a_;hi=b_;}else {lo=b_;hi=a_;}
    c0=load64(frame+56);a_=ry0*c0;b_=ry1*c0;if a_<b_ {lo=lo+a_;hi=hi+b_;}else {lo=lo+b_;hi=hi+a_;}
    c0=load64(frame+64);a_=rz0*c0;b_=rz1*c0;if a_<b_ {lo=lo+a_;hi=hi+b_;}else {lo=lo+b_;hi=hi+a_;}
    let z0=lo/100000000-2;let z1=hi/100000000+2;
    if z0>z_hi+pad || z1<z_lo-pad {return 1;}
    // X axis (row 0)
    c0=load64(frame);a_=rx0*c0;b_=rx1*c0;if a_<b_ {lo=a_;hi=b_;}else {lo=b_;hi=a_;}
    c0=load64(frame+8);a_=ry0*c0;b_=ry1*c0;if a_<b_ {lo=lo+a_;hi=hi+b_;}else {lo=lo+b_;hi=hi+a_;}
    c0=load64(frame+16);a_=rz0*c0;b_=rz1*c0;if a_<b_ {lo=lo+a_;hi=hi+b_;}else {lo=lo+b_;hi=hi+a_;}
    let x0=lo/100000000-2;let x1=hi/100000000+2;
    // Y axis (row 1)
    c0=load64(frame+24);a_=rx0*c0;b_=rx1*c0;if a_<b_ {lo=a_;hi=b_;}else {lo=b_;hi=a_;}
    c0=load64(frame+32);a_=ry0*c0;b_=ry1*c0;if a_<b_ {lo=lo+a_;hi=hi+b_;}else {lo=lo+b_;hi=hi+a_;}
    c0=load64(frame+40);a_=rz0*c0;b_=rz1*c0;if a_<b_ {lo=lo+a_;hi=hi+b_;}else {lo=lo+b_;hi=hi+a_;}
    let y0=lo/100000000-2;let y1=hi/100000000+2;
    let dx0=0;if x0>0 {dx0=x0;}else if x1<0 {dx0=-x1;}
    let dy0=0;if y0>0 {dy0=y0;}else if y1<0 {dy0=-y1;}
    let dx1=cg_abs(x0);if cg_abs(x1)>dx1 {dx1=cg_abs(x1);}
    let dy1=cg_abs(y0);if cg_abs(y1)>dy1 {dy1=cg_abs(y1);}
    if dx1<=1000000000 && dy1<=1000000000 {
        if cm_path_radius(dx0,dy0)-2>r_hi+pad || cm_path_radius(dx1,dy1)+2+pad<r_lo {return 1;}
    }
    return 0;
}

// Two intervals per record, radial distance and height along the axis.
// Use the original BVH topology. There is no need to rebuild a solid in
// this frame, or to allocate a transformed mesh at each angular probe.
fn cm_path_axis_frame(axis) {
    let x=load64(axis);let y=load64(axis+8);let z=load64(axis+16);
    let length2=x*x+y*y+z*z;
    if cg_abs(cg_sqrt(length2)-1000000)>20 {return 0;}
    // Keep eight decimal places in the projection basis. The axis in the
    // CAD model has six. Preserve its length error for outward padding.
    let norm=cg_sqrt(length2*1000000);
    let u=cg_v(0,-z,y);if cg_abs(x)>900000 {u=cg_v(z,0,-x);}
    let unorm=cg_sqrt((load64(u)*load64(u)+load64(u+8)*load64(u+8)+load64(u+16)*load64(u+16))*1000000);
    let frame=m_take(80);let i=0;
    while i<24 {
        store64(frame+i,load64(u+i)*100000000000/unorm);
        store64(frame+48+i,load64(axis+i)*100000000000/norm);
        i=i+8;
    }
    i=0;
    while i<24 {
        let j=(i+8)%24;let k=(i+16)%24;
        store64(frame+24+i,(load64(frame+48+j)*load64(frame+k)-load64(frame+48+k)*load64(frame+j))/100000000);
        i=i+8;
    }
    store64(frame+72,1+cg_abs(norm-1000000000));
    return frame;
}

fn cm_path_project_triangle(tri,origin,frame,buf) {
    let i=0;
    while i<72 {
        let x=load64(tri+i)-load64(origin);let y=load64(tri+i+8)-load64(origin+8);
        let z=load64(tri+i+16)-load64(origin+16);let k=0;
        while k<24 {
            let row=frame+k*3;
            store64(buf+i+k,(x*load64(row)+y*load64(row+8)+z*load64(row+16))/100000000);
            k=k+8;
        }
        i=i+24;
    }
    return buf;
}

fn cm_path_radial_tree(body,root,origin,k,buf,frame,scratch) {
    let node=load64(body+32)+root*64;let rec=buf+root*32;
    let child=load64(node+48);let other=load64(node+56);
    let lo=1000000000000;let hi=0;let bottom=lo;let top=-lo;
    if child<0 {
        let rows=buf+load64(body+40)/2;let i=0;
        while i< -child {
            let span=rows+(other+i)*32;
            let tri=load64(body+16)+(other+i)*144;let center=origin;
            if frame {
                tri=cm_path_project_triangle(tri,origin,frame,scratch);
                center=scratch+72;
            }
            cm_path_radial_triangle(tri,center,k,span);
            let low=load64(tri+k);let high=low;let j=24;
            while j<72 {
                let h=load64(tri+j+k);
                if h<low {low=h;}if h>high {high=h;}
                j=j+24;
            }
            store64(span+16,low);store64(span+24,high);
            if low<bottom {bottom=low;}if high>top {top=high;}
            if load64(span)<lo {lo=load64(span);}
            if load64(span+8)>hi {hi=load64(span+8);}
            i=i+1;
        }
    }else {
        let a=cm_path_radial_tree(body,child,origin,k,buf,frame,scratch);
        let b=cm_path_radial_tree(body,other,origin,k,buf,frame,scratch);
        lo=load64(a);hi=load64(a+8);bottom=load64(a+16);top=load64(a+24);
        if load64(b)<lo {lo=load64(b);}
        if load64(b+8)>hi {hi=load64(b+8);}
        if load64(b+16)<bottom {bottom=load64(b+16);}
        if load64(b+24)>top {top=load64(b+24);}
    }
    store64(rec,lo);store64(rec+8,hi);store64(rec+16,bottom);store64(rec+24,top);
    return rec;
}

fn cm_path_radial_buffer(body,origin,k,frame) {
    let bytes=load64(body+40)/2+load64(body+24)/9*2;
    if bytes>=16777216 {return 0;}
    let buf=m_take(bytes);let scratch=m_take(96);cad_clear_bytes(scratch+72,24);
    cm_path_radial_tree(body,load64(body+48),origin,k,buf,frame,scratch);
    return buf;
}

fn cm_path_span_near(x,y,pad) {
    return load64(x+8)+pad>=load64(y) && load64(y+8)+pad>=load64(x)
        && load64(x+24)+pad>=load64(y+16) && load64(y+24)+pad>=load64(x+16);
}

// Axial spins preserve height exactly. A shoulder ending at the other
// solid's end face cannot penetrate that solid while turning. Use the
// full opposite solid here, not a local triangle (which could be an
// interior step). Keep the old padding for clearance and tilted axes.
fn cm_path_flush_end(a,b,x,y,axis) {
    if !axis || !load64(axis+160) {return 0;}
    let k=load64(axis+8);
    return load64(x+24)<=load64(b+64+k) || load64(x+16)>=load64(b+88+k)
        || load64(y+24)<=load64(a+64+k) || load64(y+16)>=load64(a+88+k);
}

fn cm_path_radial_bvh(a,b,ia,ib,ra,rb,pad,axis) {
    let x=ra+ia*32;let y=rb+ib*32;
    if !cm_path_span_near(x,y,pad) || cm_path_flush_end(a,b,x,y,axis) {return 0;}
    let na=load64(a+32)+ia*64;let nb=load64(b+32)+ib*64;
    let ca=load64(na+48);let cb=load64(nb+48);
    if ca<0 && cb<0 {
        let i=0;
        while i< -ca {
            let sa=ra+load64(a+40)/2+(load64(na+56)+i)*32;let j=0;
            while j< -cb {
                let sb=rb+load64(b+40)/2+(load64(nb+56)+j)*32;
                if cm_path_span_near(sa,sb,pad) && !cm_path_flush_end(a,b,sa,sb,axis)
                    && cm_path_cone_candidate(load64(a+16)+(load64(na+56)+i)*144,
                        load64(b+16)+(load64(nb+56)+j)*144,axis,pad) {return 1;}
                j=j+1;
            }
            i=i+1;
        }
        return 0;
    }
    if ca>=0 && (cb<0 || load64(x+8)-load64(x)>=load64(y+8)-load64(y)) {
        return cm_path_radial_bvh(a,b,ca,ib,ra,rb,pad,axis)
            || cm_path_radial_bvh(a,b,load64(na+56),ib,ra,rb,pad,axis);
    }
    return cm_path_radial_bvh(a,b,ia,cb,ra,rb,pad,axis)
        || cm_path_radial_bvh(a,b,ia,load64(nb+56),ra,rb,pad,axis);
}

// A spinning body on another hinge (e.g. a steered wheel) always remains
// inside its radial envelope. Sweep that envelope about the parent pivot.
// The inner angle can be arbitrary, so no relation between the two drives'
// timing is required. Failure to separate falls back to the full mesh path.
fn cm_path_nested_span(a,b,radius,pad,lo,hi,depth) {
    let op=load64(a+8);let parent=load64(op);let pivot=load64(parent+8);
    let ca=load64(a);let cb=load64(b);
    let ra=load64(a+48);let span=ra+load64(ca+48)*32;
    let mid=lo+(hi-lo)/2;
    let travel=1+f64_to_i64_round(f64_mul(f64_from_i64(radius),pc_radians(hi-mid)));
    let mark=m_mark();
    let t=cm_path_spin(pivot,load64(parent+16),mid);
    let center=ca_point(t,load64(op+8));let axis=load64(op+16);
    let frame=cm_path_axis_frame(cm_mrc_world_dir(t,load64(axis),load64(axis+8),load64(axis+16)));
    if !frame {m_reset(mark);return 1;}
    if cm_path_aabb_cyl_separated(cb,center,16,frame,load64(span),load64(span+8),load64(span+16),load64(span+24),pad+travel) {
        m_reset(mark);return 0;
    }
    let rb=cm_path_radial_buffer(cb,center,16,frame);
    if !rb {m_reset(mark);return 1;}
    let candidate=cm_path_radial_bvh(ca,cb,load64(ca+48),load64(cb+48),ra,rb,pad+travel,0);
    if !candidate {m_reset(mark);return 0;}
    if depth && hi-lo>=2 && cm_path_radial_bvh(ca,cb,load64(ca+48),load64(cb+48),ra,rb,pad,0) {
        m_reset(mark);return 1;
    }
    m_reset(mark);
    if !depth || hi-lo<2 {return 1;}
    return cm_path_nested_span(a,b,radius,pad,lo,mid,depth-1)
        || cm_path_nested_span(a,b,radius,pad,mid,hi,depth-1);
}

fn cm_path_nested_candidate(a,b,limit,op,parent) {
    if load64(parent) || !load64(parent+16) {return 1;}
    let frame=cm_path_axis_frame(load64(op+16));
    let outer=cm_path_axis_frame(load64(parent+16));
    if !frame || !outer {return 1;}
    let body=load64(a);let center=load64(op+8);let pivot=load64(parent+8);
    let ra=load64(a+48);let ra_mark=0;let ra_temp=0;
    if !ra {ra=cm_path_rc_lookup(body,center,load64(op+16));}
    if !ra {
        ra_mark=m_mark();
        ra=cm_path_radial_buffer(body,center,16,frame);
        let rbytes=cm_path_rc_bytes_for(body);
        if ra && cm_path_rc_on && cm_path_rc_bytes+rbytes<67108864 {
            cm_path_rc_insert(body,center,load64(op+16),ra,rbytes);
        }else {ra_temp=1;}
    }
    if !ra {if ra_temp {m_reset(ra_mark);}return 1;}
    store64(a+48,ra);
    let span=ra+load64(body+48)*32;
    let h=cg_abs(load64(span+16));if cg_abs(load64(span+24))>h {h=cg_abs(load64(span+24));}
    let size=cm_path_length(load64(span+8),h,0);
    let radius=size+cm_path_length(load64(center)-load64(pivot),load64(center+8)-load64(pivot+8),load64(center+16)-load64(pivot+16));
    // Outward allowance for two rounded transforms, reprojecting the axis
    // and translation at model scale. It only broadens the candidate set.
    let pad=limit+100000+(radius+limit)*(25000+12*(load64(frame+72)+load64(outer+72)))/1000000000;
    let other=load64(b);let k=0;let miss=0;
    while k<24 {
        if load64(other+64+k)>load64(pivot+k)+radius+pad || load64(other+88+k)<load64(pivot+k)-radius-pad {miss=1;}
        k=k+8;
    }
    let ok=0;
    if !miss {
        let angle=load64(parent+24);
        if angle>0 {ok=cm_path_nested_span(a,b,radius,pad,0,angle,6);}
        else {ok=cm_path_nested_span(a,b,radius,pad,angle,0,6);}
    }
    if ra_temp {store64(a+48,0);m_reset(ra_mark);}
    return ok;
}

fn cm_path_radial_candidate(a,b,limit) {
    let op=load64(a+8);
    if !op || !load64(op+16) {return 1;}
    let other=load64(b+8);
    if (other || cm_path_axial(op)<0) && !cm_path_spin_candidate(a,b,op,other,limit) {return 0;}
    if load64(op) {
        if !cm_path_orbit_candidate(a,b,op,load64(op),limit) {return 0;}
        if other {return 1;}
        return cm_path_nested_candidate(a,b,limit,op,load64(op));
    }
    let k=cm_path_axial(op);let frame=0;
    if other {
        if !cm_path_coaxial(op,other,k) {return 1;}
        // Both surfaces preserve radius and height. Include the second
        // rotation's rounding error even at the full 5 m project scale.
        limit=limit+100000;
    }
    if k<0 {
        frame=cm_path_axis_frame(load64(op+16));if !frame {return 1;}
        k=16;
    }
    let ca=load64(a);let cb=load64(b);let center=load64(op+8);let axis_key=load64(op+16);
    let ra=load64(a+48);let ra_mark=0;let ra_temp=0;
    if !ra {ra=cm_path_rc_lookup(ca,center,axis_key);}
    if !ra {
        ra_mark=m_mark();
        ra=cm_path_radial_buffer(ca,center,k,frame);
        let rabytes=cm_path_rc_bytes_for(ca);
        if ra && cm_path_rc_on && cm_path_rc_bytes+rabytes<67108864 {
            cm_path_rc_insert(ca,center,axis_key,ra,rabytes);
        }else {ra_temp=1;}
    }
    if !ra {if ra_temp {m_reset(ra_mark);}return 1;}
    if !ra_temp {store64(a+48,ra);}
    let span=ra+load64(ca+48)*32;let d=load64(span+8);
    // Rotation coefficients use six decimal places. Scale the roundoff
    // allowance with the rotating part, so a small bearing's running
    // clearance does not incur the same uncertainty as a full vehicle.
    let ppb=5000;
    if frame {
        // Bound conversion and rotation rounding outwards. A tilted frame
        // can mix height and radius, so use a sphere for the first rejection.
        let h=cg_abs(load64(span+16));if cg_abs(load64(span+24))>h {h=cg_abs(load64(span+24));}
        d=d+h;
        // Rodrigues' terms linear and quadratic in the axis contribute
        // at most 5 times its length error. Reserve a further 5 ppm for
        // the rounded sines, cosines, matrix entries and projection basis.
        ppb=ppb+6*load64(frame+72);
    }
    let pad=limit+25+(d+limit)*ppb/1000000000;
    d=d+pad;let i=0;let miss=0;
    while i<24 {
        if (frame || i!=k) && (load64(cb+64+i)>load64(center+i)+d || load64(cb+88+i)<load64(center+i)-d) {miss=1;}
        i=i+8;
    }
    if !miss && cm_path_aabb_cyl_separated(cb,center,k,frame,load64(span),load64(span+8),load64(span+16),load64(span+24),pad) {miss=1;}
    if miss {if ra_temp {m_reset(ra_mark);}return 0;}
    let rb=cm_path_rc_lookup(cb,center,axis_key);
    let rbbytes=cm_path_rc_bytes_for(cb);
    if !ra_temp && !rb && cm_path_rc_on && rbbytes<16777216 && cm_path_rc_bytes+rbbytes<67108864 {
        rb=cm_path_radial_buffer(cb,center,k,frame);
        if rb {cm_path_rc_insert(cb,center,axis_key,rb,rbbytes);}
    }
    let mark=m_mark();
    if !rb {rb=cm_path_radial_buffer(cb,center,k,frame);}
    let axis=0;
    if !frame {axis=m_take(168);store64(axis,center);store64(axis+8,k);store64(axis+160,!limit);}
    let ok=!rb || cm_path_radial_bvh(ca,cb,load64(ca+48),load64(cb+48),ra,rb,pad,axis);
    m_reset(mark);
    if ra_temp {m_reset(ra_mark);}
    return ok;
}

// An axial translation cannot shrink a gap in its perpendicular plane.
// A separating axis of either projected triangle proves separation for
// the entire stroke, even inside a pocket whose bounding box surrounds it.
fn cm_path_projected_separation(a,b,k,limit) {
    let x=(k+8)%24;let y=(k+16)%24;let i=0;
    while i<72 {
        let v=a+i;let w=a+(i+24)%72;
        let nx=(load64(w+y)-load64(v+y))/1000;
        let ny=(load64(v+x)-load64(w+x))/1000;
        if nx || ny {
            let pad=limit;
            if limit {
                let d=nx*nx+ny*ny;let len=cm_path_radius(nx,ny);
                if len*len<d {len=len+1;}
                pad=limit*len;
            }
            let alo=0;let ahi=0;let blo=0;let bhi=0;let j=0;
            while j<72 {
                let pa=nx*load64(a+j+x)+ny*load64(a+j+y);
                let pb=nx*load64(b+j+x)+ny*load64(b+j+y);
                if !j || pa<alo {alo=pa;}if !j || pa>ahi {ahi=pa;}
                if !j || pb<blo {blo=pb;}if !j || pb>bhi {bhi=pb;}
                j=j+24;
            }
            if ahi+pad<=blo || bhi+pad<=alo {return 1;}
        }
        i=i+24;
    }
    return 0;
}

fn cm_path_projection_axis(a,b) {
    let op=load64(a+8);
    if !op || load64(op) || load64(op+16) || load64(b+8) {return -1;}
    let v=load64(op+8);let k=0;
    while k<24 {
        if load64(v+k) && !load64(v+(k+8)%24) && !load64(v+(k+16)%24) {return k;}
        k=k+8;
    }
    return -1;
}

// A sliding triangle sweeps a triangular prism. A sloping window edge
// can be separated from a frame in 3D even when their front and top views
// overlap. Project both triangles onto each candidate axis. Expand only
// the moving projection by the stroke, plus the required isotropic gap.
fn cm_path_slide_plane(a,b,k,stroke,limit,nx,ny,nz) {
    let largest=cg_abs(nx);
    if cg_abs(ny)>largest {largest=cg_abs(ny);}
    if cg_abs(nz)>largest {largest=cg_abs(nz);}
    if !largest {return 0;}
    let scale=largest/1000000+1;
    nx=nx/scale;ny=ny/scale;nz=nz/scale;
    let along=nx;if k==8 {along=ny;}else if k==16 {along=nz;}
    let pad=cg_abs(along)*stroke;
    if limit {
        let d=nx*nx+ny*ny+nz*nz;
        let len=f64_to_i64_round(f64_sqrt(f64_from_i64(d)));
        if len*len<d {len=len+1;}
        pad=pad+len*limit;
    }
    let alo=0;let ahi=0;let blo=0;let bhi=0;let i=0;
    while i<72 {
        let p=nx*load64(a+i)+ny*load64(a+i+8)+nz*load64(a+i+16);
        let q=nx*load64(b+i)+ny*load64(b+i+8)+nz*load64(b+i+16);
        if !i || p<alo {alo=p;}if !i || p>ahi {ahi=p;}
        if !i || q<blo {blo=q;}if !i || q>bhi {bhi=q;}
        i=i+24;
    }
    return ahi+pad<blo || bhi+pad<alo;
}

fn cm_path_slide_separated(a,b,k,x,y,z,limit) {
    let stroke=x-limit;if k==8 {stroke=y-limit;}else if k==16 {stroke=z-limit;}
    if cm_path_slide_plane(a,b,k,stroke,limit,load64(a+120),load64(a+128),load64(a+136))
        || cm_path_slide_plane(a,b,k,stroke,limit,load64(b+120),load64(b+128),load64(b+136))
        || cm_path_projected_separation(a,b,k,limit) || cm_path_projected_separation(b,a,k,limit) {return 1;}
    // Edge-edge axes complete the prism/triangle separation test.
    let i=0;
    while i<72 {
        let v=a+i;let w=a+(i+24)%72;
        let ax=(load64(w)-load64(v))/1000;
        let ay=(load64(w+8)-load64(v+8))/1000;
        let az=(load64(w+16)-load64(v+16))/1000;
        let j=0;
        while j<72 {
            v=b+j;w=b+(j+24)%72;
            let bx=(load64(w)-load64(v))/1000;
            let by=(load64(w+8)-load64(v+8))/1000;
            let bz=(load64(w+16)-load64(v+16))/1000;
            if cm_path_slide_plane(a,b,k,stroke,limit,ay*bz-az*by,az*bx-ax*bz,ax*by-ay*bx) {return 1;}
            j=j+24;
        }
        i=i+24;
    }
    return 0;
}
