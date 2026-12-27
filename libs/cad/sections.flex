import "batch.flex";

// The reusable index depends only on mesh topology and placement, never
// on layer spacing or the set of requested planes. For each nonhorizontal
// mesh edge, the incident descending triangle identifies the next edge
// on either side of its third vertex. Preserve face order within each
// coarse height bucket. The exact height test is made at cut time.
fn cs_find(table,mask,lo,hi) {
    let slot=(lo*73856093+hi*19349663)&mask;let key=(lo<<24)|hi;
    while load64(table+slot*8) && load64(load64(table+slot*8)+80)!=key {
        if !cg_step() {return 0;}
        slot=(slot+1)&mask;
    }
    return table+slot*8;
}
// Every two adjacent cut edges share either their starting vertex or
// their ending vertex. If both lie on one axial wall, the difference
// of their slopes gives a fixed traversal direction at every height.
// Rounding toward the start preserves weak order from the lower
// endpoint (truncation) or from the upper endpoint (away from zero).
// Put the direction in the three free low bits of the successor.
fn cs_link(edge,q,high) {
    if !q {return 0;}
    let axis=0;let dir=1;
    if load64(edge+24) || load64(q+24) {
        if load64(edge+16) || load64(q+16) {return q;}
        axis=8;dir=3;
    }
    let cross=load64(q+16+axis)*load64(edge+40)-load64(edge+16+axis)*load64(q+40);
    if !cross {return q;}
    if high {cross= -cross;}
    return q+dir+(cross<0);
}
// If a wall turn P -> Q was retained, both points are known exactly.
// For an adjacent wall with the same height interval we can prove the
// next turn Q -> N once, using the same determinant test as cs_loop.
// The links may already carry direction bits from the owner's pass.
fn cs_next_turn(edge,q,a) {
    let span=load64(edge+40);let z=load64(q+48);
    if z>a && z<a+span {return 0;}
    let r=load64(q+56+(a>=z)*8)& -8;
    if !r || load64(r+32)!=a || load64(r+40)!=span {return 0;}
    let n=load64(r+96);let x=load64(q);let y=load64(q+8);
    if !n || load64(r+104)!=(x|(y<<32)) {return 0;}
    let u=x-(load64(edge+104)&4294967295);let v=y-(load64(edge+104)>>32);
    let det=u*(load64(n+8)-y)-v*(load64(n)-x);
    if cg_abs(det)>48*(cg_abs(u)+cg_abs(v))+load64(r+120) {return r;}
    return 0;
}
fn cs_wall(edge,a) {
    // A diagonal joining the projected endpoints of a vertical
    // wall may be redundant. Keep a conservative interior interval.
    let span=load64(edge+40);let q=load64(edge+56);let top=a+span;
    if load64(edge+48)<=a {q=load64(edge+64);}
    let dx=load64(edge+16);let dy=load64(edge+24);
    let widthXY=cg_abs(dx);if cg_abs(dy)>widthXY {widthXY=cg_abs(dy);}
    store64(edge+96,0);
    if q && !load64(q+16) && !load64(q+24) && widthXY>=96
        && (load64(edge+48)<=a || load64(edge+48)>=top) {
        let px=load64(edge);let py=load64(edge+8);
        let aligned=px+dx==load64(q) && py+dy==load64(q+8);
        if px==load64(q) && py==load64(q+8) {px=px+dx;py=py+dy;aligned=1;}
        if aligned {
            store64(edge+96,q);store64(edge+104,px|(py<<32));store64(edge+112,0);store64(edge+120,2*widthXY+32);
        }
    }
    return 0;
}
// For a constant successor, keep the ordinary target in the upper
// slot. Store a negated axial link in place of the third Z. All cuts
// are nonnegative, so they still select the ordinary upper slot.
// A skip follows only a fixed direction and cannot pass a loop seed.
fn cs_axis_link(link,a,b) {
    let dir=link&7;let left=4;
    while dir && left {
        let q=link& -8;
        if load64(q+72) {return link;}
        let z=load64(q+48);
        if z>a && z<b {return link;}
        let next= -z;
        if z>=0 {next=load64(q+56+(a>=z)*8);}
        if (next&7)!=dir {return link;}
        link=next;left=left-1;
    }
    return link;
}
// Vertices are placed XYZ triples in nm. Faces contain three byte
// offsets and a body ID. Unsupported meshes use the ordinary cutter.
// A 128-byte edge holds XY, delta XY, low Z, span, third Z or a
// negated axial link, two successors, visit ID, two interpolation
// factors and the optional wall shortcut. While matching, the last
// four words hold the inverse links and the ascending mate triangle.
// Packed XY uses two 32-bit words. Each coordinate is 0..10^7 um.
fn cad_section_index(v,vertices,faces,n) {
    if !v || !faces || vertices<3 || vertices>65536 || n<4 || n>32768 {return 0;}
    if !cg_charge(vertices+3*n) {return 0;}
    let top=0;let i=0;
    while i<vertices*24 {
        let x=load64(v+i);let y=load64(v+i+8);let z=load64(v+i+16);
        if x<0 || y<0 || z<0 || x>10000000000 || y>10000000000 || z>10000000000 {return 0;}
        if z>top {top=z;}
        i=i+24;
    }
    if !top {return 0;}
    let size=16;while size<4*n {size=size*2;}
    let edges=m_take(2*n*128);let count=0;i=0;
    let bins=cg_zero_words(128*3);
    let mark=m_mark();let table=cg_zero_words(size);let mask=size-1;
    while i<n {
        let tri=faces+i*32;let k=0;
        if load64(tri+24)!=load64(faces+24) {return 0;}
        while k<24 {
            let a=load64(tri+k);let b=load64(tri+(k+8)%24);
            if a<0 || b<0 || a>=vertices*24 || b>=vertices*24 || a%24 || b%24 {return 0;}
            if load64(v+a+16)>load64(v+b+16) {
                let slot=cs_find(table,mask,b/24,a/24);if !slot || load64(slot) {return 0;}
                let edge=edges+count*128;store64(slot,edge);
                let x=(load64(v+b)+500)/1000;let y=(load64(v+b+8)+500)/1000;
                store64(edge,x);store64(edge+8,y);
                store64(edge+16,(load64(v+a)+500)/1000-x);store64(edge+24,(load64(v+a+8)+500)/1000-y);
                store64(edge+32,load64(v+b+16));store64(edge+40,load64(v+a+16)-load64(v+b+16));
                store64(edge+72,tri);store64(edge+80,((b/24)<<24)|(a/24));
                store64(edge+88,load64(tri+(k+16)%24));store64(edge+120,0);count=count+1;
            }
            k=k+8;
        }
        i=i+1;
    }
    if !count || !cg_charge(3*n) {return 0;}
    // Each ascending edge is a successor of at least one descending
    // edge in the same triangle. Both can lead to it when the opposite
    // vertex lies strictly between its endpoints. Count that mate once
    // and reject a second triangle, an unknown edge or a missing mate.
    let matched=0;
    let buckets=128;if buckets*count>524288 {buckets=524288/count;}
    let width=(top+buckets-1)/buckets;
    let slots=0;i=0;
    while i<count {
        let edge=edges+i*128;let key=load64(edge+80);let third=load64(edge+88);let tri=load64(edge+72);
        let a=load64(edge+32);let b=a+load64(edge+40);let z=load64(v+third+16);
        store64(edge+48,z);store64(edge+56,0);store64(edge+64,0);
        if z>a {
            let link=cs_find(table,mask,key>>24,third/24);
            if !link || !load64(link) {return 0;}
            let q=load64(link);let mate=load64(q+120);
            if !mate {store64(q+120,tri);matched=matched+1;}else if mate!=tri {return 0;}
            store64(edge+56,q);
            // Each ascending edge has exactly one mate. Its two possible
            // predecessors meet at the opposite vertex of this triangle.
            store64(q+96,b);store64(q+104,edge);
        }
        if z<b {
            let link=cs_find(table,mask,third/24,key&16777215);
            if !link || !load64(link) {return 0;}
            let q=load64(link);let mate=load64(q+120);
            if !mate {store64(q+120,tri);matched=matched+1;}else if mate!=tri {return 0;}
            store64(edge+64,q);
            store64(q+96,a);store64(q+112,edge);
        }
        let lo=a/width;let hi=(b-1)/width;
        slots=slots+hi-lo+1;
        store64(bins+lo*24+8,load64(bins+lo*24+8)+1);
        if hi+1<buckets {store64(bins+hi*24+32,load64(bins+hi*24+32)-1);}
        i=i+1;
    }
    if matched!=count {return 0;}
    // The mate table is scratch. Return its pages before allocating
    // persistent bucket members and independent per-request contours.
    m_reset(mark);
    if !cg_charge(slots+count*8) {return 0;}
    cp_run(cp_section_index_job,edges,count,1024);
    let visits=1;let members=0;i=0;
    while i<count {
        let edge=edges+i*128;let a=load64(edge+32);
        if load64(edge+72) {
            store64(edge+72,visits);visits=visits+1;
            let lo=a/width;let hi=(a+load64(edge+40)-1)/width;
            store64(bins+lo*24,load64(bins+lo*24)+1);
            if hi+1<buckets {store64(bins+hi*24+24,load64(bins+hi*24+24)-1);}
            members=members+hi-lo+1;
        }
        // The inverse links are dead after the start proof. Use their
        // slots for the wall data consumed by the tracing workers.
        cs_wall(edge,a);
        store64(edge+56,cs_link(edge,load64(edge+56),0));
        store64(edge+64,cs_link(edge,load64(edge+64),1));
        i=i+1;
    }
    // Only possible loop starts belong in the bucket lists. Preserve
    // the separate upper bound on all crossings for contour capacity.
    let ptr=m_take(members*8);let active=0;let seeds=0;i=0;
    while i<buckets {
        let bin=bins+i*24;active=active+load64(bin+8);seeds=seeds+load64(bin);
        store64(bin,ptr);store64(bin+8,active);store64(bin+16,0);ptr=ptr+8*seeds;i=i+1;
    }
    i=0;
    while i<count {
        let edge=edges+i*128;
        let a=load64(edge+32);let b=a+load64(edge+40);let z=load64(edge+48);
        if z<=a || z>=b {
            let link=load64(edge+56+(a>=z)*8);
            store64(edge+64,link);store64(edge+48,-cs_axis_link(link,a,b));
        }
        if load64(edge+96) {store64(edge+112,cs_next_turn(edge,load64(edge+96),a));}
        if load64(edge+72) {
            let bin=bins+(a/width)*24;let end=bins+((b-1)/width)*24;
            while bin<=end {
                let used=load64(bin+16);store64(load64(bin)+8*used,edge);store64(bin+16,used+1);
                bin=bin+24;
            }
        }
        i=i+1;
    }
    let index=m_take(40);
    store64(index,bins);store64(index+8,top);store64(index+16,width);store64(index+24,visits);
    store64(index+32,cg_zero_words(3));return index;
}
// Materialize an ordered stack of closed contour loops, with all XY
// points and signed double areas in the caller's arena. A large stack
// can be submitted as bounded batches of consecutive layers.
fn cad_section_batch(index,planes,count) {
    if !index || !planes || count<1 || count>16384 || count>cg_vertex_limit {return 0;}
    let bins=load64(index);let top=load64(index+8);let width=load64(index+16);
    let stack=cg_reserve(count);let entries=load64(stack+16);let rows=m_take(128*count);
    let total=0;let loops_cap=0;let i=0;
    while i<count {
        let z=load64(planes+i*8);let bin=load64(index+32);
        if z>=0 && z<top {bin=bins+24*(z/width);}
        let layer=rows+i*128;
        store64(entries+i*8,layer);store64(layer+40,z);store64(layer+48,bin);
        let capacity=load64(bin+8);
        if capacity>cg_vertex_limit || total+capacity>524288 {return 0;}
        // Every emitted loop starts with a distinct seed and keeps
        // at least three points. Both bounds apply at any height.
        let cap=load64(bin+16);if cap>capacity/3 {cap=capacity/3;}
        store64(layer+104,cap);loops_cap=loops_cap+cap;
        total=total+capacity;i=i+1;
    }
    if !cg_charge(3*total+count) {return 0;}
    // Reserve disjoint upper bounds for each plane. A worker can
    // pack adjacent planes within its assigned range more tightly.
    let ptr=m_take(total*24);let xy=ptr+total*8;
    let loops=m_take(loops_cap*32);let records=loops+loops_cap*8;i=0;
    while i<count {
        let layer=rows+i*128;let capacity=load64(load64(layer+48)+8);
        store64(layer,layer+64);store64(layer+8,0);store64(layer+16,0);store64(layer+24,0);
        store64(layer+32,layer+96);store64(layer+56,xy);
        store64(layer+64,0);store64(layer+72,capacity);store64(layer+80,ptr);store64(layer+88,0);
        store64(layer+96,0);store64(layer+112,loops);store64(layer+120,records);
        ptr=ptr+capacity*8;xy=xy+capacity*16;
        let cap=load64(layer+104);loops=loops+cap*8;records=records+cap*24;i=i+1;
    }
    let n=(load64(index+24)+31)& -32;let ctx=cg_v(rows,m_take(cp_width*n),n);
    cp_run(cp_section_job,ctx,count,4);
    i=0;
    while i<count {
        if !load64(rows+i*128+56) {return cg_fail("Open contour in slice");}
        i=i+1;
    }
    if !cg_batch_in_time() {return 0;}
    store64(stack,count);return stack;
}
