// Fast separation proof for small drives whose rotations share a time
// curve and preserve Z. A 3D overlap must occupy an open range of heights.
// At a height away from all vertices, the two closed cross sections start
// apart. They cannot begin to overlap without two boundary segments meeting.
// Every such segment lies in the projection of a non-horizontal triangle.
// We test those projections, including sloping faces, over continuous arcs.
// Any uncertainty sends the pair back to the full 3D solver.
fn cm_planar_join(a,b) {
    if !a {return b;}
    if !b {return a;}
    let r=m_take(128);let i=0;
    while i<24 {
        let lo=load64(a+i);let hi=load64(a+24+i);
        if load64(b+i)<lo {lo=load64(b+i);}
        if load64(b+24+i)>hi {hi=load64(b+24+i);}
        store64(r+i,lo);store64(r+24+i,hi);i=i+8;
    }
    store64(r+48,a);store64(r+56,b);store64(r+64,0);store64(r+72,0);
    return r;
}

// Preserve the existing BVH partitions, trimming both sides to their
// common open height interval. The last 56 bytes cache one swept box.
fn cm_planar_tree(body,index,lo,hi) {
    let n=load64(body+32)+index*64;
    if load64(n+40)<=lo || load64(n+16)>=hi {return 0;}
    let left=load64(n+48);let right=load64(n+56);
    if left>=0 {
        return cm_planar_join(cm_planar_tree(body,left,lo,hi),cm_planar_tree(body,right,lo,hi));
    }
    let out=0;let t=load64(body+16)+right*144;let end=t-left*144;
    while t<end {
        let z0=load64(t+88);let z1=load64(t+112);
        if z0<z1 && z1>lo && z0<hi {
            let item=m_take(128);m_copy(item,t+72,48);
            store64(item+48,0);store64(item+56,0);store64(item+64,t);store64(item+72,0);
            out=cm_planar_join(out,item);
        }
        t=t+144;
    }
    return out;
}

// A rotation about Z is exact in height. Between the two transforms,
// every XY vertex lies within pad of its chord. One separating projection
// certifies the entire convex hull of all six endpoint vertices.
fn cm_planar_axis(v,t,a,b,pad) {
    let x=load64(b+8)-load64(a+8);let y=load64(a)-load64(b);
    if !x && !y {return 0;}
    let p=load64(v)*x+load64(v+8)*y;let lo=p;let hi=p;let i=16;
    while i<96 {
        p=load64(v+i)*x+load64(v+i+8)*y;
        if p<lo {lo=p;}if p>hi {hi=p;}i=i+16;
    }
    let margin=(cg_abs(x)+cg_abs(y))*pad;
    lo=lo-margin;hi=hi+margin;
    let above=1;let below=1;i=0;
    while i<72 {
        p=load64(t+i)*x+load64(t+i+8)*y;
        if p<=hi {above=0;}if p>=lo {below=0;}
        i=i+24;
    }
    return above || below;
}

fn cm_planar_triangle(a,b,start,finish,pad,v) {
    let m=start;let j=0;
    while j<96 {
        let i=0;
        while i<72 {
            let x=load64(a+i);let y=load64(a+i+8);
            store64(v+j,(x*load64(m)+y*load64(m+8))/1000000+load64(m+72));
            store64(v+j+8,(x*load64(m+24)+y*load64(m+32))/1000000+load64(m+80));
            j=j+16;i=i+24;
        }
        m=finish;
    }
    let i=0;
    while i<3 {
        let k=(i+1)%3;
        if cm_planar_axis(v,b,b+i*24,b+k*24,pad)
            || cm_planar_axis(v,b,v+i*16,v+k*16,pad)
            || cm_planar_axis(v,b,v+48+i*16,v+48+k*16,pad)
            || cm_planar_axis(v,b,v+i*16,v+48+i*16,pad) {return 1;}
        i=i+1;
    }
    return 0;
}

fn cm_planar_clear(a,b,start,finish,pad,scratch) {
    if load64(a+40)<=load64(b+16) || load64(a+16)>=load64(b+40) {return 1;}
    let box=a+80;
    if load64(a+72)!=finish {
        cm_col_xform_box(a,start,box);cm_col_xform_box(a,finish,scratch);
        let i=0;
        while i<16 {
            if load64(scratch+i)<load64(box+i) {store64(box+i,load64(scratch+i));}
            if load64(scratch+i+24)>load64(box+i+24) {store64(box+i+24,load64(scratch+i+24));}
            i=i+8;
        }
        store64(a+72,finish);
    }
    if !cm_path_boxes(box,b,pad,pad,0) {return 1;}
    let left=load64(a+48);let right=load64(b+48);
    if !left && !right {return cm_planar_triangle(load64(a+64),load64(b+64),start,finish,pad,scratch);}
    if left && (!right || load64(box+24)-load64(box)+load64(box+32)-load64(box+8)
        >=load64(b+24)-load64(b)+load64(b+32)-load64(b+8)) {
        return cm_planar_clear(left,b,start,finish,pad,scratch)
            && cm_planar_clear(load64(a+56),b,start,finish,pad,scratch);
    }
    return cm_planar_clear(a,right,start,finish,pad,scratch)
        && cm_planar_clear(a,load64(b+56),start,finish,pad,scratch);
}

fn cm_planar_op(op,curve) {
    let v=load64(op+16);let p=load64(op+8);
    if !v || load64(v) || load64(v+8) || cg_abs(load64(v+16))!=1000000
        || cg_abs(load64(p))>60000000 || cg_abs(load64(p+8))>60000000
        || cg_abs(load64(op+24))>1440000000 {return 0;}
    let t=load64(op+32);
    if t && load64(t+16) {return 0;}
    return t==curve || (t && curve && load64(t)==load64(curve) && load64(t+8)==load64(curve+8));
}

fn cm_planar_angle(op) {
    if load64(load64(op+16)+16)<0 {return -load64(op+24);}
    return load64(op+24);
}

// In the second body's frame a vertex is a sum of rotating vectors:
// (vertex - first pivot), (first pivot - next pivot), ..., plus the last
// pivot. Each vector rotates through the sum of its remaining signed angles.
// Its second derivative has norm radius * angle^2. The interpolation
// error over 1/n of a turn command is at most that value divided by 8n^2.
fn cm_planar_steps(body,chain) {
    let angle=0;let op=chain;
    while op {angle=angle+cm_planar_angle(op);op=load64(op);}
    let total=0;let prev=0;op=chain;
    while op {
        let center=load64(op+8);let radius=0;let k=0;
        while k<16 {
            let x=load64(center+k);let r=0;
            if prev {r=cg_abs(load64(prev+k)-x);}
            else {
                r=cg_abs(load64(body+64+k)-x);
                let d=cg_abs(load64(body+88+k)-x);if d>r {r=d;}
            }
            radius=radius+r;k=k+8;
        }
        let rad=pc_radians(angle);
        total=f64_add(total,f64_mul(f64_from_i64(radius),f64_mul(rad,rad)));
        angle=angle-cm_planar_angle(op);prev=center;op=load64(op);
    }
    // Reserve 4000 nm for chord error. One extra step covers time rounding.
    return 2+f64_to_i64_round(f64_sqrt(f64_div(total,f64_from_i64(32000))));
}

fn cm_planar_proof(a,b) {
    let op=load64(a+8);let other=load64(b+8);
    if !op || (other && load64(other)) {return 0;}
    let aa=load64(a);let bb=load64(b);
    // Keep integer projections in range, and limit this optimisation to
    // detailed, local meshes. Larger assemblies retain the general solver.
    if load64(aa+24)<128*144 || load64(bb+24)<128*144
        || load64(aa+24)>8192*144 || load64(bb+24)>8192*144 {return 0;}
    let i=0;
    while i<16 {
        if load64(aa+64+i)< -80000000 || load64(aa+88+i)>80000000
            || load64(bb+64+i)< -80000000 || load64(bb+88+i)>80000000 {return 0;}
        i=i+8;
    }
    let curve=load64(op+32);let parent=load64(op);
    if !cm_planar_op(op,curve) || (parent && (load64(parent) || !cm_planar_op(parent,curve)))
        || (other && !cm_planar_op(other,curve)) {return 0;}
    // Traverse the shared monotone easing parameter directly. Compose the
    // inverse of the last spin so the opposing triangles remain stationary.
    let chain=0;
    if other {chain=cm_path_op(0,load64(other+8),load64(other+16),-load64(other+24),0);}
    if parent {chain=cm_path_op(chain,load64(parent+8),load64(parent+16),load64(parent+24),0);}
    chain=cm_path_op(chain,load64(op+8),load64(op+16),load64(op+24),0);
    let count=cm_planar_steps(aa,chain);
    if count>2048 || !cm_geo_gap(aa,bb,1) {return 0;}
    let lo=load64(aa+80);let hi=load64(aa+104);
    if load64(bb+80)>lo {lo=load64(bb+80);}if load64(bb+104)<hi {hi=load64(bb+104);}
    let x=cm_planar_tree(aa,load64(aa+48),lo,hi);
    let y=cm_planar_tree(bb,load64(bb+48),lo,hi);
    if !x || !y {return 0;}
    // Besides the chord, allow 8000 nm for rounded transforms. Each planar
    // rotation has <= 1 ppm coefficient error, each product adds <= 2 ppm.
    // With at most three spins and the coordinate limits above, even the
    // sum of the forward and relative-frame errors stays within that pad.
    let start=ca_identity();let scratch=m_take(96);i=1;
    while i<=count {
        let finish=cm_path_delta(chain,i*CM_PATH_ONE/count);
        if !cm_planar_clear(x,y,start,finish,12000,scratch) {return 0;}
        start=finish;i=i+1;
    }
    return count;
}

fn cm_planar_intervals(a,b) {
    let mark=m_mark();let n=0;
    if !load64(a+8) || (load64(b+8) && load64(load64(b+8))) {n=cm_planar_proof(b,a);}
    else {n=cm_planar_proof(a,b);}
    m_reset(mark);return n;
}
