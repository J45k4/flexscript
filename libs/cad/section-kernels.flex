// Trace ordered XY polygons from an indexed mesh. XY is in micrometres,
// Z in nanometres. Each lane owns its own visit stamps and result rows.
// The line test intentionally retains short legs at sharp corners.
import "compute.flex";
// A loop starts at its first active face in input order. If a short
// walk in either direction must hit a lower ID on every plane in the
// interval, this edge cannot start a loop. Keep undecided candidates.
fn cs_may_start(edge,next,lo,hi,depth,base) {
    while next && next>=edge && hi>lo {
        if !depth || next==edge {return 1;}
        depth=depth-1;
        let p=next+base;let z=load64(p);
        if z>=hi {next=load64(p+8);}
        else {
            if z>lo {
                if cs_may_start(edge,load64(p+8),lo,z,depth,base) {return 1;}
                lo=z;
            }
            next=load64(p+16);
        }
    }
    return 0;
}
// Forward and inverse links both use a Z threshold followed by two pointers.
fn cs_seed(edge,a,top,base,depth) {
    let dir=edge+base;let z=load64(dir);let lo=a;let hi=top;
    if z>lo {lo=z;}if z<hi {hi=z;}
    return (hi>a && cs_may_start(edge,load64(dir+8),a,hi,depth,base))
        || (top>lo && cs_may_start(edge,load64(dir+16),lo,top,depth,base));
}
// Coefficients and possible starts depend solely on mesh topology.
// Each lane reads XYZ and successor links, writing only its own records.
// The owner tags the links with direction bits after all lanes finish.
fn cs_prepare(edges,start,stop) {
    let edge=edges+start*128;let end=edges+stop*128;
    while edge<end {
        let a=load64(edge+32);
        // The shifted product fits i64 for <=10 m XY. Since the Z
        // offset is <2^39 nm, the quotient is low by at most one.
        // cs_loop corrects that last bit using the original span.
        store64(edge+80,(load64(edge+16)<<39)/load64(edge+40));
        store64(edge+88,(load64(edge+24)<<39)/load64(edge+40));
        // At every active height the mate immediately precedes this
        // edge. An earlier mate always wins the starting position.
        let top=a+load64(edge+40);
        let seed=load64(edge+72)<=load64(edge+120)
            && cs_seed(edge,a,top,48,5) && cs_seed(edge,a,top,96,4);
        store64(edge+72,seed);
        edge=edge+128;
    }
    return 0;
}
fn cs_straight(ax,ay,bx,by,x,y) {
    let a=bx-ax;let b=by-ay;let c=x-bx;let d=y-by;
    let cross=a*d-b*c;
    if cross<0 {cross= -cross;}
    if a*c+b*d<cross {return 0;}
    return cross<=2*cg_abs(x-ax) || cross<=2*cg_abs(y-ay);
}
fn cs_corner(a,b,c) {
    return cs_straight(load64(a),load64(a+8),load64(b),load64(b+8),load64(c),load64(c+8));
}
fn cs_axis_step(edge,z) {
    let tag=load64(edge+48);
    if tag<0 {return -tag;}
    return load64(edge+56+(z>=tag)*8);
}
fn cs_loop(layer,start,seen,stamp,z,points,limit) {
    let cur=start;let end=points;
    // The mate check makes active edges a permutation. A traversal
    // always returns to its own start, even at a vertex height.
    let firstStep=1;
    while firstStep || cur!=start {
        firstStep=0;
        store8(seen+load64(cur+72),stamp);
        let offset=z-load64(cur+32);let span=load64(cur+40);
        // A wall diagonal D=P+t*(Q-P) has <1 um truncation error per
        // component. Here 1/16<=t<=15/16 and W=max(|Q-P|)>=96 um.
        // Both legs span at least 6 um before rounding, so their turn
        // is <45 degrees and |cross(PD,DQ)|<=2W. D is removable.
        // To elide it we must also retain P. For U=P-previous, the
        // determinant test below bounds |cross(U,PD)| from below by
        // t*|cross(U,Q-P)|-|U|_1 > 2*(|U|_1+t*W+1). Thus neither
        // appending D nor replacing it by Q can pop P from the stack.
        let q=load64(cur+96);let skipped=0;
        if q && end>=points+32 && offset*16>=span && (span-offset)*16>=span
            && q!=start && end<limit {
            let px=load64(cur+104)&4294967295;let py=load64(cur+104)>>32;
            if load64(end-16)==px && load64(end-8)==py {
                let x=load64(q);let y=load64(q+8);let u=px-load64(end-32);let v=py-load64(end-24);
                let det=u*(y-py)-v*(x-px);if det<0 {det= -det;}
                if u<0 {u= -u;}if v<0 {v= -v;}
                if det>48*(u+v)+load64(cur+120) {
                    store8(seen+load64(q+72),stamp);
                    store64(end,x);store64(end+8,y);end=end+16;
                    // A chain still visits both edges in each wall pair,
                    // respects the exact seed and appends every corner.
                    let r=load64(cur+112);
                    while r && r!=start && load64(r+96)!=start && end<limit {
                        q=load64(r+96);store8(seen+load64(r+72),stamp);store8(seen+load64(q+72),stamp);
                        store64(end,load64(q));store64(end+8,load64(q+8));end=end+16;
                        r=load64(r+112);
                    }
                    cur=load64(q+56+(z>=load64(q+48))*8)& -8;skipped=1;
                }
            }
        }
        if !skipped {
            let follow=load64(cur+56+(z>=load64(cur+48))*8);
            let x=load64(cur);let y=load64(cur+8);
            let dx=load64(cur+16);let dy=load64(cur+24);
            // The reciprocal truncates toward zero, then the signed
            // shift rounds down. Correct a positive slope at remainder
            // >=span, a negative one at remainder >=1 (truncate to zero).
            if dx {
                let q=(load64(cur+80)*offset)>>39;
                x=x+q+(dx*offset-q*span>=(span+((dx>>63)&(1-span))));
            }
            if dy {
                let q=(load64(cur+88)*offset)>>39;
                y=y+q+(dy*offset-q*span>=(span+((dy>>63)&(1-span))));
            }
            if end==points || x!=load64(end-16) || y!=load64(end-8) {
                let trimming=end>=points+32;
                while trimming {
                    let ax=load64(end-32);let ay=load64(end-24);let bx=load64(end-16);let by=load64(end-8);
                    let a=bx-ax;let b=by-ay;let c=x-bx;let d=y-by;
                    let cross=a*d-b*c;
                    cross=(cross^(cross>>63))-(cross>>63);
                    if a*c+b*d<cross {trimming=0;}
                    else if cross && cross>2*(x-ax) && cross>2*(ax-x) && cross>2*(y-ay) && cross>2*(ay-y) {trimming=0;}
                    else {end=end-16;trimming=end>=points+32;}
                }
                if end>=limit {return 0;}
                store64(end,x);store64(end+8,y);end=end+16;
            }
            let dir=follow&7;cur=follow& -8;
            if dir && cur!=start {
                // A turn >45 degrees retains the last point. For an
                // axial continuation, an earlier retained corner stays
                // retained as the final leg gets longer: for incoming
                // (u,v) and outgoing (t,0), t>0, removing the corner
                // requires u>=|v| and (|v|-2)*t<=2*u. No skipped point
                // can be needed to simplify the prefix differently.
                let can=end<points+32;
                if !can {
                    let u=load64(end-16)-load64(end-32);let v=load64(end-8)-load64(end-24);
                    if u<0 {u= -u;}if v<0 {v= -v;}
                    if dir<=2 {can= !v || v>u;}else {can= !u || u>v;}
                }
                if can {
                    let link=cs_axis_step(cur,z);
                    while (link&7)==dir && cur!=start {
                        store8(seen+load64(cur+72),stamp);cur=link& -8;
                        link=cs_axis_step(cur,z);
                    }
                }
            }
        }
    }

    let first=points;
    while end>=first+48 && cs_corner(end-32,end-16,first) {end=end-16;}
    while end>=first+48 && cs_corner(end-16,first,first+16) {first=first+16;}
    if end<first+48 {return end;}
    let edges=load64(layer);let begin=load64(edges);let at=load64(edges+16)+begin*8;
    let area=0;let prev=end-16;let ptr=first;
    while ptr<end {
        area=area+load64(prev)*load64(ptr+8)-load64(prev+8)*load64(ptr);
        store64(at,ptr);at=at+8;prev=ptr;ptr=ptr+16;
    }
    if area {
        let loops=load64(layer+32);let n=load64(loops);let row=load64(loops+16);
        let last=begin+(end-first)/16;
        let record=load64(loops+24)+n*24;
        store64(record,begin);store64(record+8,last);store64(record+16,area);
        store64(row+n*8,record);store64(loops,n+1);store64(edges,last);
        store64(layer+8,load64(layer+8)+area);
        store64(layer+16,n+1);if area<0 {store64(layer+24,load64(layer+24)+1);}
    }
    return end;
}
fn cs_trace(ctx,count,worker,lanes,i) {
    let base=load64(ctx);let seen=load64(ctx+8)+worker*load64(ctx+16);
    let stamp=0;
    while i<count {
        if stamp==255 {stamp=0;}
        if !stamp {
            let at=seen;let end=seen+load64(ctx+16);
            while at<end {
                store64(at,0);store64(at+8,0);store64(at+16,0);store64(at+24,0);at=at+32;
            }
        }
        stamp=stamp+1;
        let layer=base+i*128;let bucket=load64(layer+48);let z=load64(layer+40);
        let row=load64(bucket);let stop=row+load64(bucket+16)*8;
        let points=load64(layer+56);let limit=points+16*load64(bucket+8);
        while row<stop {
            let edge=load64(row);let offset=z-load64(edge+32);
            if offset>=0 && offset<load64(edge+40) && load8(seen+load64(edge+72))!=stamp {
                points=cs_loop(layer,edge,seen,stamp,z,points,limit);
                if !points {store64(layer+56,0);row=stop;}
            }
            row=row+8;
        }
        let n=load64(layer+64);let used=load64(layer+96);
        store64(layer+72,n);store64(layer+104,used);
        if lanes==1 && i+1<count && points {
            let next=layer+128;
            store64(next+80,load64(layer+80)+n*8);store64(next+56,points);
            store64(next+112,load64(layer+112)+used*8);store64(next+120,load64(layer+120)+used*24);
        }
        store64(layer+120,0);i=i+lanes;
    }
    return 0;
}
