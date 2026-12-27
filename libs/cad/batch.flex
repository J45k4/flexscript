// Host jobs only use caller-owned input and disjoint output spans.
import "compute.flex";
import "csg.flex";
import "section-kernels.flex";
global cp_hook=0;
global cp_width=1;
global cp_points=1;
global cp_indices=2;
global cp_line_job=3;
global cp_face_job=4;
global cp_normal_job=5;
global cp_vertex_job=6;
global cp_midpoint_job=7;
global cp_prefix_job=8;
global cp_repoint_job=9;
global cp_sine_job=10;
global cp_fan_job=11;
global cp_copy_job=12;
global cp_sweep_job=13;
global cp_section_job=14;
global cp_rotations_job=15;
global cp_rotated_edges_job=16;
global cp_section_index_job=17;
global cp_field_job=18;
global cp_verify_job=19;
global cp_shard_job=20;
global cp_repeats_job=21;
global cp_snapshot_job=22;

// Batch work is charged before dispatch. Also enforce the deadline after
// a cold device start or a long CPU pass, even for the final batch.
fn cg_batch_in_time() {
    if m_now()>cg_deadline {return cg_fail("Geometry build exceeded its time budget");}
    return !cg_error;
}

// A dense mesh has many different coordinates. Supply a private decimal
// buffer for each node and copy groups of three digits from a small table.
fn ct_digits() {
    let table=m_take(8000);let i=0;
    while i<1000 {
        store64(table+i*8,0x303030+i/100+((i/10%10)<<8)+((i%10)<<16));i=i+1;
    }
    return table;
}
fn ct_dense_decimal(table,p,n) {
    if n< -9999999999 || n>9999999999 {return cg_format_nm(p,n);}
    p=p+8;
    let neg=n<0;if neg {n= -n;}
    // Exact constant divisions. After the six-bit shift the quotient is
    // floor(m/15625) for m<156250000. Rounding the reciprocal upward
    // at 42 bits adds less than 1/15625, and likewise for the thousands.
    let whole=((n>>6)*281474977)>>42;let rest=n-whole*1000000;let first=(rest*1073742)>>30;
    store64(p+8,46|(load64(table+first*8)<<8)|(load64(table+(rest-first*1000)*8)<<32));
    let high=(whole*1073742)>>30;
    store64(p,load64(table+(whole-high*1000)*8)<<40);
    let at=p+5;
    if high {at=at-1;store8(at,48+high);}
    else if whole<10 {at=at+2;}
    else if whole<100 {at=at+1;}
    if neg {at=at-1;store8(at,45);}
    return at;
}
// Each worker owns a contiguous range of complete nodes, including the
// last node's link to its successor. No shared allocator in these loops.
fn ct_dense_points(rows,vertices,table,n) {
    let end=rows+n*264;
    while rows<end {
        let v=load64(vertices);
        store64(rows,3);store64(rows+8,0);store64(rows+16,rows+48);
        store64(rows+24,rows+264);store64(rows+32,0);store64(rows+40,rows+144);
        let at=rows+48;let k=0;
        while k<24 {
            let text=ct_dense_decimal(table,rows+192+k*3,load64(v+k));
            store64(at,6);store64(at+8,text);store64(at+16,0);store64(at+24,at+48);
            store64(at+32,0);store64(at+40,0);at=at+48;k=k+8;
        }
        store64(rows+168,0);
        rows=rows+264;vertices=vertices+8;
    }
    return 0;
}
fn ct_dense_indices(rows,src,n,order) {
    let end=rows+n*48;
    while rows<end {
        let index=load64(load64(src)+24);
        if order {index=load64(order+8*index)-1;}
        store64(rows,1);store64(rows+8,index);store64(rows+16,0);
        store64(rows+24,rows+48);store64(rows+32,0);store64(rows+40,0);
        rows=rows+48;src=src+8;
    }
    return 0;
}

// Hash the sum of two rational intercepts onto a common axis. Every
// segment of a line has this key even when reversed or rescaled. The
// dense box bounds the numerator by 4.1e18. A hash hit is only a
// candidate, checked by ct_same_line before any intervals are joined.
fn cp_edge(a,b) {
    let u=load64(a);let v=load64(a+8);let w=load64(a+16);
    let x=load64(b)-u;let y=load64(b+8)-v;let z=load64(b+16)-w;let axis=0;
    if y*y>x*x {let t=x;x=y;y=t;t=u;u=v;v=t;axis=1;}
    if z*z>x*x {let t=x;x=z;z=t;t=u;u=w;w=t;axis=2;}
    if !x {return 0;}
    let intercept=((u+31415927)*y+(u-27182819)*z-(v+w)*x)/x;
    let h=intercept*73856093+axis;
    h=h^(h>>23)^(h<<17);
    return (((h<<2)|axis)<<32)|(load64(a+24)<<16)|load64(b+24);
}
// Partition a stream of nonzero unoriented-edge keys into independent
// tables. Each lane owns its own slice of each of the 16 buckets.
fn cp_scatter_lines(ctx,start,stop,worker) {
    let heads=ctx+1088+256*worker;let stride=load64(ctx+16);
    let at=load64(ctx+8)+worker*stride*16;
    let j=heads;
    while j<heads+256 {
        store64(j,at);at=at+stride;store64(j+8,at);j=j+16;
    }
    let p=load64(ctx)+8*start;let end=load64(ctx)+8*stop;
    while p<end {
        let v=load64(p);
        if v {
            let hash=v>>32;
            let ptr=heads+(((hash^(hash>>15))>>14)&15)*16;
            let q=load64(ptr);
            if q>=load64(ptr+8) {store64(heads+8,0);return 0;}
            store64(q,v);store64(ptr,q+8);
        }
        p=p+8;
    }
    return 0;
}
// Uniqueness of a hash excludes a second segment on the same line.
// Forward all members of every repeated hash in their original order.
// A high word followed by (1,0) cannot encode a real edge (i < j).
fn cp_repeats(ctx,start,stop) {
    let lanes=load64(ctx+24);let stride=load64(ctx+16);let size=load64(ctx+40);
    let mask=size-1;
    while start<stop {
        let table=load64(ctx+32)+start*size*8;let row=ctx+64+start*64;
        let dst=load64(ctx+48)+start*load64(ctx+56);let limit=dst+load64(ctx+56);
        let p=table;let end=table+size*8;
        while p<end {store64(p,0);p=p+8;}
        // Allow two probes per face split evenly between shards.
        // Each output slice holds floor(n/16) words plus a guard.
        let j=0;let budget=(load64(ctx+56)/8-1)*2;let count=0;store64(row,0);
        let head=ctx+1088+start*16;let base=load64(ctx+8)+start*stride;
        while j<lanes {
            p=base;end=load64(head);count=count+(end-p)/8;
            while p<end {
                let v=load64(p);let hash=v>>32;
                let slot=table+((hash^(hash>>15))&mask)*8;
                let old=load64(slot);
                while old && old>>32!=hash {
                    budget=budget-1;if !budget {return 0;}
                    slot=slot+8;if slot==table+size*8 {slot=table;}
                    old=load64(slot);
                }
                if !old {store64(slot,v);}
                else {
                    if dst+16>limit {return 0;}
                    if old&65535 {
                        store64(dst,old);dst=dst+8;store64(slot,(hash<<32)|65536);
                    }
                    store64(dst,v);dst=dst+8;
                }
                p=p+8;
            }
            head=head+256;base=base+16*stride;j=j+1;
        }
        store64(row,dst);store64(row+8,count);start=start+1;
    }
    return 1;
}
fn cp_snapshot(ctx,start,stop) {
    let dst=load64(ctx)+32*start;let data=load64(ctx+8)+8*start;
    let end=load64(ctx+8)+8*stop;
    while data<end {
        let p=load64(data);store64(dst,p);store64(dst+8,load64(p));
        store64(dst+16,load64(p+8));store64(dst+24,load64(p+16));
        data=data+8;dst=dst+32;
    }
    return 0;
}
fn cp_lines(ctx,start,stop) {
    let row=load64(ctx)+24*start;let dst=load64(ctx+8)+16*start;
    let end=load64(ctx)+24*stop;
    while row<end {
        let a=load64(row);let b=load64(row+8);let c=load64(row+16);
        let x=load64(a+24);let y=load64(b+24);let z=load64(c+24);
        let first=0;let second=0;
        if x<y {first=cp_edge(a,b);}
        if y<z {
            let code=cp_edge(b,c);
            if first {second=code;}else {first=code;}
        }
        if z<x {
            let code=cp_edge(c,a);
            if first {second=code;}else {first=code;}
        }
        store64(dst,first);store64(dst+8,second);
        dst=dst+16;row=row+24;
    }
    return 0;
}
fn cp_pack_normal(ctx,start,stop) {
    let row=load64(ctx)+24*start;let dst=load64(ctx+8)+48*start;
    let end=load64(ctx)+24*stop;
    while row<end {
        let a=load64(row);let b=load64(row+8);let c=load64(row+16);
        let x=load64(a);let y=load64(a+8);let z=load64(a+16);
        store64(dst,load64(b)-x);store64(dst+8,load64(b+8)-y);store64(dst+16,load64(b+16)-z);
        store64(dst+24,load64(c)-x);store64(dst+32,load64(c+8)-y);store64(dst+40,load64(c+16)-z);
        row=row+24;dst=dst+48;
    }
    return 0;
}
// A normal has three components smaller than 1e9 after scaling.
// Interpolate floor roots at multiples of 2^53. For t >= 24, the
// chord error on [t,t+1] is <= sqrt(t*2^53)/(32*t^2) < 25230.
// Table and interpolation rounding add less than 3. One integer
// Newton step therefore overshoots by <1 ((error^2)/(2*r)), and a
// single comparison recovers the exact floor, even at square-1.
fn cp_normal_table() {
    let table=m_take(335*8);let j=24;
    while j<335 {store64(table+j*8,cg_sqrt(j<<53));j=j+1;}
    return table;
}
fn cp_normal_length(sum,table) {
    if sum<216172782113783808 || sum>3000000000000000000 {return cg_sqrt(sum);}
    let t=table+((sum>>53)<<3);let r=load64(t);
    r=r+(((load64(t+8)-r)*((sum>>21)&4294967295))>>32);
    let length=(r+sum/r)>>1;
    return length-(length*length>sum);
}
// Dense input already has component spans <= 1 m. This is the exact
// integer normalization used by cm_normal, with caller-owned storage.
fn cp_face_normal(a,b,c,dst,table) {
    let ux=load64(b)-load64(a);let uy=load64(b+8)-load64(a+8);let uz=load64(b+16)-load64(a+16);
    let vx=load64(c)-load64(a);let vy=load64(c+8)-load64(a+8);let vz=load64(c+16)-load64(a+16);
    let x=uy*vz-uz*vy;let y=uz*vx-ux*vz;let z=ux*vy-uy*vx;
    let n=x;if n<0 {n= -n;}
    if y>n {n=y;}else if -y>n {n= -y;}
    if z>n {n=z;}else if -z>n {n= -z;}
    if n {
        if (!x && !y) || (!y && !z) || (!x && !z) {
            x=x/n*1000000000;y=y/n*1000000000;z=z/n*1000000000;
        }else {
            let divisor=n/1000000000+1;
            x=x/divisor;y=y/divisor;z=z/divisor;
            let sum=x*x+y*y+z*z;
            let length=cp_normal_length(sum,table);
            x=x*1000000000/length;y=y*1000000000/length;z=z*1000000000/length;
        }
    }
    store64(dst,x);store64(dst+8,y);store64(dst+16,z);return 0;
}
// Make ordinary mutable polygon records and supporting planes without
// sharing the original triangle pointer array with the returned rings.
fn cp_make_faces(ctx,start,stop,worker) {
    let src=load64(ctx)+start*24;let end=load64(ctx)+stop*24;
    let r=load64(ctx+8)+start*80;let out=load64(ctx+16)+start*8;
    let normal=load64(ctx+24)+start*24;let ok=1;let scalar=load64(ctx+40);
    let sum=0;let carry=0;let x=load64(ctx+32);
    while src<end {
        let a=load64(src);let b=load64(src+8);let c=load64(src+16);
        if scalar {cp_face_normal(a,b,c,normal,load64(ctx+48));}
        if !(load64(normal)|load64(normal+8)|load64(normal+16)) {ok=0;}
        store64(r,3);store64(r+8,3);store64(r+16,r+32);store64(r+24,0);
        store64(r+32,a);store64(r+40,b);store64(r+48,c);
        store64(r+56,r);store64(r+64,normal);
        store64(r+72,(load64(normal)*load64(a)+load64(normal+8)*load64(a+8)+load64(normal+16)*load64(a+16))/1000000000);
        store64(out,r+56);
        let dx=(load64(a)-x)+(load64(b)-x)+(load64(c)-x);
        let y=load64(a+8);let z=load64(a+16);
        let area=(load64(b+8)-y)*(load64(c+16)-z)-(load64(b+16)-z)*(load64(c+8)-y);
        let high=area/1000000000;
        let det=dx*high+dx*(area-high*1000000000)/1000000000;
        let q=det/6000;sum=sum+q;carry=carry+det-q*6000;
        src=src+24;normal=normal+24;out=out+8;r=r+80;
    }
    let entry=ctx+64+worker*64;
    store64(entry,ok);store64(entry+8,sum);store64(entry+16,carry);
    return 0;
}
// For tolerances up to 1e9 nm, reject a large component before squaring.
// The remaining sum fits in a signed word. Match rm_stage_mid's division
// toward zero even for odd negative sums.
fn rm_chord_exceeds(a,b,actual,limit) {
    let x=load64(actual)-(load64(a)+load64(b))/2;
    let y=load64(actual+8)-(load64(a+8)+load64(b+8))/2;
    let z=load64(actual+16)-(load64(a+16)+load64(b+16))/2;
    if x>limit || x< -limit || y>limit || y< -limit || z>limit || z< -limit {return 1;}
    return x*x+y*y+z*z>limit*limit;
}
// A private rotation table per worker avoids shared writes and repeated
// fixed-point trigonometry along a ring of vertices.
fn cp_rotate(table,warp,p,dst,a) {
    let slot=table+((a^(a>>8))&255)*24;let tag=a*2+1;
    if load64(slot)!=tag {
        store64(slot,tag);store64(slot+8,cg_sin(a));store64(slot+16,cg_cos(a));
    }
    let origin=load64(warp);
    return rm_rotate_to(dst,p,load64(origin),load64(origin+8),load64(origin+16),
        load64(warp+24),load64(slot+8),load64(slot+16));
}
fn cp_rotate_vertices(ctx,start,stop,worker) {
    let list=load64(ctx);let warp=load64(ctx+8);let out=load64(ctx+16);
    let angles=load64(warp+112);let targets=load64(warp+48);
    let cache=load64(ctx+32)+worker*6208;
    let i=start;
    while i<stop {
        let v=load64(list+i*8);let dst=out+i*24;
        cp_rotate(cache,warp,v,dst,load64(angles+i*8));store64(targets+i*8,dst);i=i+1;
    }
    return 0;
}
// Inspect a single direction per paired edge. A constant axial coordinate
// means a common affine map. Rounding the input midpoint, the two targets
// and their average changes that chord by < 8 nm, below the 1000 nm minimum.
fn cp_rotate_edges(ctx,start,stop,worker) {
    let warp=load64(ctx+8);let targets=load64(ctx+16);let data=load64(ctx+24);
    let cache=load64(ctx+32)+worker*6208;let tmp=cache+6144;
    let axis=16;if load64(warp+24) {axis=0;}
    let base=load64(load64(warp)+axis);let angle=load64(warp+16);let span=load64(warp+8);
    let angles=load64(warp+112);let limit=load64(warp+32);
    let radius=load64(ctx+40);let budget=load64(ctx+48);
    let row=data+24*start;let end=data+24*stop;
    let status=ctx+64+worker*8;store64(status,0);
    while row<end {
        let a=load64(row+16);let k=0;
        while k<24 {
            let b=load64(row+k);
            let i=load64(a+24);let j=load64(b+24);
            if i<j && load64(a+axis)!=load64(b+axis) {
                let delta=load64(angles+i*8)-load64(angles+j*8);
                if delta<0 {delta= -delta;}
                if delta>90000 {return 0;}
                // For the rotation at the mean endpoint angle, the
                // chord error is bounded by R*theta^2/8 + D*theta/4:
                // 1-cos(theta/2) for the mean radial vector and
                // sin(theta/2) for half their difference. q bounds
                // theta in microradians. R is in um, D in nm, and
                // budget is the remaining tolerance in nm times 8e9.
                let test=1;
                if budget && delta<=5000 {
                    let distance=0;
                    if axis {distance=cg_abs(load64(a)-load64(b))+cg_abs(load64(a+8)-load64(b+8));}
                    else {distance=cg_abs(load64(a+16)-load64(b+16));}
                    let q=delta*18;
                    test=q*(radius*q+2000*distance)>budget;
                }
                if test {
                    store64(tmp,(load64(a)+load64(b))/2);
                    store64(tmp+8,(load64(a+8)+load64(b+8))/2);
                    store64(tmp+16,(load64(a+16)+load64(b+16))/2);
                    cp_rotate(cache,warp,tmp,tmp+24,(load64(tmp+axis)-base)*angle/span);
                    if rm_chord_exceeds(targets+24*i,targets+24*j,tmp+24,limit) {return 0;}
                }
            }
            a=b;k=k+8;
        }
        row=row+24;
    }
    store64(status,1);return 0;
}
// Per-round angle and target arrays share the original vertex indices.
fn cp_pack_vertices(ctx,start,stop) {
    let v=load64(ctx)+start*8;let warp=load64(ctx+8);let dst=load64(ctx+16);
    let angles=load64(ctx+24)+start*8;let targets=load64(ctx+32);
    let axial=16;if load64(warp+24) {axial=0;}
    let origin=load64(load64(warp)+axial);let angle=load64(warp+16);let span=load64(warp+8);
    let end=load64(ctx)+stop*8;
    if dst {
        dst=dst+start*24;
        while v<end {
            let pt=load64(v);
            store64(angles,(load64(pt+axial)-origin)*angle/span);
            store64(dst,load64(pt));store64(dst+8,load64(pt+8));store64(dst+16,load64(pt+16));
            v=v+8;angles=angles+8;dst=dst+24;
        }
    }else {
        targets=targets+start*8;
        while v<end {
            store64(angles,(load64(load64(v)+axial)-origin)*angle/span);
            store64(targets,0);
            v=v+8;angles=angles+8;targets=targets+8;
        }
    }
    return 0;
}
fn cp_pack_midpoints(ctx,start,stop) {
    let row=load64(ctx)+start*24;let end=load64(ctx)+stop*24;let dst=load64(ctx+8)+start*72;
    while row<end {
        let a=load64(row);let b=load64(row+8);let c=load64(row+16);
        let x=load64(a);let y=load64(a+8);let z=load64(a+16);
        let u=load64(b);let v=load64(b+8);let w=load64(b+16);
        let r=load64(c);let s=load64(c+8);let t=load64(c+16);
        store64(dst,(x+u)/2);store64(dst+8,(y+v)/2);store64(dst+16,(z+w)/2);
        store64(dst+24,(u+r)/2);store64(dst+32,(v+s)/2);store64(dst+40,(w+t)/2);
        store64(dst+48,(r+x)/2);store64(dst+56,(s+y)/2);store64(dst+64,(t+z)/2);
        row=row+24;dst=dst+72;
    }
    return 0;
}
fn cp_prefix(ctx,start,stop,worker) {
    let data=load64(ctx)+start*24;let i=start;
    let mapped=load64(ctx+8);let actual=load64(ctx+16)+start*72;
    let angles=load64(ctx+24);let limit=load64(ctx+32);let paired=load64(ctx+40);
    while i<stop {
        let a=load64(load64(data)+24);let b=load64(load64(data+8)+24);let c=load64(load64(data+16)+24);
        let x=load64(angles+a*8);let y=load64(angles+b*8);let z=load64(angles+c*8);
        if x-y>90000 || y-x>90000 || y-z>90000 || z-y>90000 || z-x>90000 || x-z>90000 {stop=i;}
        else {
            let u=mapped+24*a;let v=mapped+24*b;let w=mapped+24*c;
            if ((!paired || a<b) && rm_chord_exceeds(u,v,actual,limit))
                || ((!paired || b<c) && rm_chord_exceeds(v,w,actual+24,limit))
                || ((!paired || c<a) && rm_chord_exceeds(w,u,actual+48,limit)) {stop=i;}
            else {data=data+24;actual=actual+72;i=i+1;}
        }
    }
    store64(ctx+64+worker*8,i);
    return 0;
}
fn cp_repoint(ctx,start,stop) {
    let refs=load64(ctx)+start*8;let end=load64(ctx)+stop*8;let points=load64(ctx+8);
    let dst=load64(ctx+16)+start*8;
    while refs<end {
        store64(dst,load64(points+load64(load64(refs)+24)*8));
        refs=refs+8;dst=dst+8;
    }
    return 0;
}
fn cp_sines(table,start,stop) {
    while start<stop {store64(table+start*8,cg_sin(start));start=start+1;}
    return 0;
}
// A triangle at vertex a gives a successor b -> c. Require a *single*
// cycle over distinct neighbours. A duplicate face, a gap, or separate
// fans fail this check. Reserve the high half of the private incident
// head for a list of fans that outgrow this lane's local table.
fn cp_fans(ctx,start,stop,worker) {
    let heads=load64(ctx);let links=load64(ctx+8);let entry=ctx+64+worker*2112;
    let marks=entry+64;let p=marks;
    while p<marks+2048 {store64(p,0);p=p+8;}
    let i=start;let spill=0;store64(entry,0);
    while i<stop {
        let link=load64(heads+i*8);let degree=0;let first=0;let stamp=(i+1)<<32;
        while link && degree<128 {
            let item=load64(links+link*8);let b=(item>>16)&65535;
            let slot=(b*40503)>>8;let mark=marks+(slot&255)*8;
            let key=stamp|(b<<16);
            while (load64(mark)>>32)==i+1 {
                if (load64(mark)& -65536)==key {return 0;}
                slot=slot+1;mark=marks+(slot&255)*8;
            }
            store64(mark,key|(item&65535));first=b;
            degree=degree+1;
            link=(item>>32)&1048575;
        }
        if link {
            let head=heads+8*i;
            store64(head,load64(head)|(spill<<32));spill=i+1;
        }else {
            // Opposite copies of one triangle would have degree two.
            if degree<3 {return 0;}
            let b=first;
            while degree {
                let slot=(b*40503)>>8;let mark=marks+(slot&255)*8;
                let key=stamp|(b<<16);
                while (load64(mark)& -65536)!=key {
                    if (load64(mark)>>32)!=i+1 {return 0;}
                    slot=slot+1;mark=marks+(slot&255)*8;
                }
                b=load64(mark)&65535;degree=degree-1;
                if b==first && degree {return 0;}
            }
            if b!=first {return 0;}
        }
        i=i+1;
    }
    store64(entry+8,spill);store64(entry,1);return 1;
}
// The low 12 bits of an event hold its ID. Sort strictly by the
// remaining bits, which include the open/close bit for mixed extents.
// A depleted budget restarts this frame with the direct pair test.
fn cp_insert_event(link,event,key,budget) {
    let other=load64(link);
    while other && (load64(other)>>12)<(key>>12) {
        link=other+8;other=load64(link);
        budget=budget-1;if !budget {return 0;}
    }
    store64(event,key);store64(event+8,other);store64(link,event);
    return budget;
}
fn cp_filter_row(masks,id,stride,f) {
    let dst=masks+id*stride*8;let j=(id>>5)*8;
    while j+32<=stride*8 {
        store64(dst+j,load64(dst+j)&load64(f+j));store64(dst+j+8,load64(dst+j+8)&load64(f+j+8));
        store64(dst+j+16,load64(dst+j+16)&load64(f+j+16));store64(dst+j+24,load64(dst+j+24)&load64(f+j+24));
        j=j+32;
    }
    while j<stride*8 {store64(dst+j,load64(dst+j)&load64(f+j));j=j+8;}
    return 0;
}
// For a repeated extent E the order of both endpoints is the same.
// Sort starts once, then slide a bit set over x-E-margin < start < x+E+margin.
// A key reserves 12 low bits for the box ID. Move each strict lower
// boundary past *all* starts at that coordinate, including tied boxes.
fn cp_slide(data,n,masks,stride,k,heads,lo,width,gap) {
    let nodes=heads+n*16;let keys=nodes+n*16;let i=0;let budget=4*n;
    while i<n {
        let d=load64(load64(data+i*8)+k)-lo;let key=(d<<12)|i;
        budget=cp_insert_event(heads+(d>>width)*8,nodes+i*16,key,budget);
        if !budget {return 0;}
        i=i+1;
    }
    let end=keys;let bucket=heads;
    while bucket<nodes {
        let event=load64(bucket);
        while event {store64(end,load64(event));end=end+8;event=load64(event+8);}
        bucket=bucket+8;
    }
    let active=end;let p=active;
    while p<active+stride*8 {store64(p,0);p=p+8;}
    let lower=keys;let upper=keys;let at=keys;let dist=gap<<12;
    while at<end {
        let key=load64(at);let x=key& -4096;
        while upper<end && load64(upper)<x+dist {
            let id=load64(upper)&4095;let word=active+8*(id>>5);
            store64(word,load64(word)|(1<<(id&31)));upper=upper+8;
        }
        // A positive gap includes this key, so lower cannot pass at.
        while load64(lower)<x-dist+4096 {
            let id=load64(lower)&4095;let word=active+8*(id>>5);
            store64(word,load64(word)^(1<<(id&31)));lower=lower+8;
        }
        cp_filter_row(masks,key&4095,stride,active);at=at+8;
    }
    return 1;
}
// Sweep each axis over the lower and expanded upper endpoints. At a
// lower endpoint retain boxes whose upper endpoint is still ahead. At
// an upper endpoint retain boxes whose lower endpoint has already passed.
// Process ends before starts at a tie for strict comparisons, including
// zero-width intervals. Rows always keep only the upper triangle.
fn cp_sweep_axis(data,n,margin,masks,stride,k,tmp) {
    let extent=load64(load64(data)+k+24)-load64(load64(data)+k);let equal=1;
    let lo=5000000000;let hi= -5000000000;let last=hi;let first=lo;let i=0;
    while i<n {
        let v=load64(data+i*8)+k;let x=load64(v);let y=load64(v+24);
        if y-x!=extent {equal=0;}
        if x<lo {lo=x;}if y>hi {hi=y;}if x>last {last=x;}if y<first {first=y;}
        i=i+1;
    }
    // A common open interval means every pair passes this axis.
    if last<first+margin {return 1;}
    let width=0;let span=hi-lo+margin;
    while span>=n*2 {span=span>>1;width=width+1;}
    let heads=tmp;let nodes=heads+n*16;let passed=nodes+n*32;
    let open=passed+stride*8;i=0;
    while i<n {store64(heads+i*16,0);store64(heads+i*16+8,0);i=i+1;}
    if equal && extent+margin>0 {return cp_slide(data,n,masks,stride,k,heads,lo,width,extent+margin);}
    i=0;let budget=4*n;
    while i<n*2 {
        let p=load64(data+(i>>1)*8)+k;let d=load64(p)-lo;
        if !(i&1) {d=load64(p+24)+margin-lo;}
        let key=(d<<13)|((i&1)<<12)|(i>>1);
        budget=cp_insert_event(heads+(d>>width)*8,nodes+i*16,key,budget);
        if !budget {return 0;}
        i=i+1;
    }
    let p=passed;
    while p<open {store64(p,0);store64(p+stride*8,4294967295);p=p+8;}
    let bucket=heads;
    while bucket<nodes {
        let event=load64(bucket);
        while event {
            let code=load64(event);let id=code&4095;
            let block=(id>>5)*8;let bit=1<<(id&31);
            let f=passed;
            if code&4096 {
                store64(passed+block,load64(passed+block)|bit);f=open;
            }else {store64(open+block,load64(open+block)^bit);}
            cp_filter_row(masks,id,stride,f);
            event=load64(event+8);
        }
        bucket=bucket+8;
    }
    return 1;
}
// When box starts and ends are both sorted, every upper-triangle row
// has one contiguous interval on this axis. Positive expanded widths
// guarantee overlap at the left endpoint even when starts tie.
fn cp_sorted(data,n,margin,k) {
    let v=load64(data)+k;let lo=load64(v);let hi=load64(v+24)+margin;
    if lo==hi {return 0;}
    let at=data+8;let end=data+n*8;
    while at<end {
        v=load64(at)+k;
        let x=load64(v);let y=load64(v+24)+margin;
        if x<lo || y<hi || x==y {return 0;}
        lo=x;hi=y;at=at+8;
    }
    return 1;
}
fn cp_seed_rows(data,n,margin,masks,stride) {
    let k=0;
    while k<24 && !cp_sorted(data,n,margin,k) {k=k+8;}
    let row=masks;let i=0;let last=n;
    if k<24 {last=0;}
    while i<n {
        if k<24 {
            let stop=load64(load64(data+i*8)+k+24)+margin;
            while last<n && load64(load64(data+last*8)+k)<stop {last=last+1;}
        }
        let j=0;
        while j<(i>>5) {store64(row+j*8,0);j=j+1;}
        let head=2<<(i&31);let end=last>>5;
        if j==end {
            store64(row+j*8,(1<<(last&31))-head);j=j+1;
        }else {
            store64(row+j*8,4294967296-head);j=j+1;
            while j<end {store64(row+j*8,4294967295);j=j+1;}
            if j<stride {store64(row+j*8,(1<<(last&31))-1);j=j+1;}
        }
        while j<stride {store64(row+j*8,0);j=j+1;}
        i=i+1;row=row+stride*8;
    }
    return k;
}
fn cp_sweep(ctx,start,stop,worker) {
    let n=load64(ctx+16);let margin=load64(ctx+24);let stride=(n+31)>>5;
    let data=load64(ctx)+start*n*8;let masks=load64(ctx+8)+start*stride*n*8;
    let tmp=load64(ctx+32)+worker*56*n;
    while start<stop {
        let sorted=cp_seed_rows(data,n,margin,masks,stride);let k=0;
        while k<24 && (k==sorted || cp_sweep_axis(data,n,margin,masks,stride,k,tmp)) {k=k+8;}
        if k<24 {
            // Pathological bucket occupancy. Fall back to the bounded
            // direct scan for this frame instead of quadratic sorting.
            let at=masks;let i=0;
            while i<n {
                let j=0;while j<stride {store64(at+j*8,0);j=j+1;}
                j=i+1;let a=load64(data+i*8);
                while j<n {
                    if cg_box_near(a,load64(data+j*8),margin) {
                        let p=at+(j>>5)*8;store64(p,load64(p)|(1<<(j&31)));
                    }
                    j=j+1;
                }
                at=at+stride*8;i=i+1;
            }
        }
        masks=masks+n*stride*8;data=data+n*8;start=start+1;
    }
    return 0;
}
// Crossing coordinates are independent. Use the same signed interpolation
// in both scan orders, including exact half-nanometre tie handling.
fn cp_crossing(point,px,py,pz,first,offsets,level,edge) {
    let a=load64(edge);let b=load64(edge+8);
    let da=load64(first+load64(offsets+a*8))-level;
    let db=load64(first+load64(offsets+b*8))-level;
    let den=da-db;
    store64(point,cg_lerp_nm(load64(px+(a&1)*8),load64(px+(b&1)*8),da,den));
    store64(point+8,cg_lerp_nm(load64(py+(a&2)*4),load64(py+(b&2)*4),da,den));
    store64(point+16,cg_lerp_nm(load64(pz+(a&4)*2),load64(pz+(b&4)*2),da,den));
    return 0;
}
fn cp_field(ctx,start,stop) {
    let row=load64(ctx)+start*40;let end=load64(ctx)+stop*40;
    let axes=load64(ctx+8);let offsets=load64(ctx+16);let level=load64(ctx+24);let data=load64(ctx+32);
    while row<end {
        let pattern=load64(row);let xyz=load64(row+8);
        let px=axes+(xyz&255)*8;let py=axes+520+((xyz>>8)&255)*8;let pz=axes+1040+(xyz>>16)*8;
        let edge=pattern+800;let last=edge+load64(pattern);let point=data+load64(row+24);
        while edge<last {
            cp_crossing(point,px,py,pz,load64(row+16),offsets,level,edge);
            point=point+24;edge=edge+24;
        }
        row=row+40;
    }
    return 0;
}
// Both the ring pointers and the complete XYZ snapshots must agree.
// Ranges cover faces and points separately, so a change to an isolated
// vertex is visible even if no live triangle references it.
fn cp_verify(ctx,start,stop,worker,lanes) {
    let entry=ctx+40+worker*8;store64(entry,0);
    let at=load64(ctx)+24*start;let f=load64(ctx+8)+8*start;
    let end=load64(ctx)+24*stop;
    while at<end {
        let ring=load64(load64(f));let corners=load64(ring+16);
        if load64(ring)!=3 || load64(corners)!=load64(at) || load64(corners+8)!=load64(at+8)
            || load64(corners+16)!=load64(at+16) {return 0;}
        f=f+8;at=at+24;
    }
    let n=load64(ctx+16);let i=n*worker/lanes;let last=n*(worker+1)/lanes;
    let snapshot=load64(ctx+24)+i*32;let list=load64(ctx+32);
    while i<last {
        let p=load64(snapshot);
        if (list && load64(list+i*8)!=p) || load64(p+24)!=i || load64(p)!=load64(snapshot+8)
            || load64(p+8)!=load64(snapshot+16) || load64(p+16)!=load64(snapshot+24) {return 0;}
        snapshot=snapshot+32;i=i+1;
    }
    store64(entry,1);return 1;
}
fn cp_range(task,ctx,n,worker,lanes) {
    let start=n*worker/lanes;let stop=n*(worker+1)/lanes;
    let length=stop-start;
    if task==cp_shard_job {return cp_scatter_lines(ctx,start,stop,worker);}
    if task==cp_repeats_job {return cp_repeats(ctx,start,stop);}
    if task==cp_snapshot_job {return cp_snapshot(ctx,start,stop);}
    if task==cp_line_job {return cp_lines(ctx,start,stop);}
    if task==cp_face_job {return cp_make_faces(ctx,start,stop,worker);}
    if task==cp_normal_job {return cp_pack_normal(ctx,start,stop);}
    if task==cp_vertex_job {return cp_pack_vertices(ctx,start,stop);}
    if task==cp_midpoint_job {return cp_pack_midpoints(ctx,start,stop);}
    if task==cp_prefix_job {return cp_prefix(ctx,start,stop,worker);}
    if task==cp_repoint_job {return cp_repoint(ctx,start,stop);}
    if task==cp_rotations_job {return cp_rotate_vertices(ctx,start,stop,worker);}
    if task==cp_rotated_edges_job {return cp_rotate_edges(ctx,start,stop,worker);}
    if task==cp_section_job {return cs_trace(ctx,n,worker,lanes,worker);}
    if task==cp_verify_job {return cp_verify(ctx,start,stop,worker,lanes);}
    if task==cp_field_job {return cp_field(ctx,start,stop);}
    if task==cp_section_index_job {return cs_prepare(ctx,start,stop);}
    if task==cp_sweep_job {return cp_sweep(ctx,start,stop,worker);}
    if task==cp_copy_job {
        bytes_copy(load64(ctx)+start*8,load64(ctx+8)+start*8,length*8);return 1;
    }
    if task==cp_fan_job {return cp_fans(ctx,start,stop,worker);}
    if task==cp_sine_job {return cp_sines(ctx,start,stop);}
    if task==cp_points {return ct_dense_points(load64(ctx)+264*start,load64(ctx+8)+8*start,load64(ctx+16),length);}
    if task==cp_indices {return ct_dense_indices(load64(ctx)+48*start,load64(ctx+8)+8*start,length,load64(ctx+16));}
    return 0;
}
fn cp_run(task,ctx,n,minimum) {
    if cp_hook && cp_width>1 && n>=minimum {
        let used=ffi_call(cp_hook,task,ctx,n,0,0,0);
        if used {return used;}
    }
    cp_range(task,ctx,n,0,1);
    return 1;
}
