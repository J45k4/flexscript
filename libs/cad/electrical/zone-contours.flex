// Trace rectangular-cell boundaries and fracture interior holes with
// coincident bridges for KiCad's filled polygon representation.
import "zones.flex";

fn pcz_edge(edges,index,direction) {
    store8(edges+index,load8(edges+index)|(1<<direction));
}
fn pcz_stride(direction,pitch) {
    if direction==0 {return 1;}
    if direction==1 {return pitch;}
    if direction==2 {return -1;}
    return -pitch;
}
fn pcz_walk(grid,x0,y0,edges,pitch,start,first) {
    let ring=cg_array();let here=start;let direction=first;
    cg_push(ring,cg_v((x0+start%pitch)*grid,(y0+start/pitch)*grid,0));
    while !cg_error {
        cg_step();
        let options=load8(edges+here);
        if !(options&(1<<direction)) {return cg_fail("Copper zone boundary is open");}
        store8(edges+here,options&~(1<<direction));
        here=here+pcz_stride(direction,pitch);
        options=load8(edges+here);
        if here==start {options=options|(1<<first);}
        let next=(direction+1)%4;
        if !(options&(1<<next)) {next=direction;}
        if !(options&(1<<next)) {next=(direction+3)%4;}
        if !(options&(1<<next)) {return cg_fail("Copper zone boundary is open");}
        if here==start && next==first {return ring;}
        if next!=direction {
            cg_push_limit(ring,cg_v((x0+here%pitch)*grid,(y0+here/pitch)*grid,0),131072);
        }
        direction=next;
    }
    return 0;
}

fn pcz_boundaries(grid,runs) {
    // Limit temporary bitmaps to this island. Small disconnected fragments
    // must not each allocate another board-sized image.
    let x0=20001;let x1=0;let i=0;
    let y0=load64(cg_at(runs,0)+24);let h=load64(cg_at(runs,cg_count(runs)-1)+24)-y0+1;
    while i<cg_count(runs) {
        let run=cg_at(runs,i);x0=pc_min(x0,load64(run+8));x1=pc_max(x1,load64(run+16));i=i+1;
    }
    let w=x1-x0;
    let pitch=w+2;let size=pitch*(h+2);
    let cells=m_take(size);let edges=m_take(size);
    let at=0;while at<size {store8(cells+at,0);store8(edges+at,0);at=at+1;}
    i=0;
    while i<cg_count(runs) {
        let run=cg_at(runs,i);let offset=(load64(run+24)-y0+1)*pitch+1;
        let x=load64(run+8)-x0;let end=load64(run+16)-x0;
        while x<end {store8(cells+offset+x,1);x=x+1;}
        i=i+1;
    }
    i=0;
    while i<cg_count(runs) && !cg_error {
        let run=cg_at(runs,i);let y=load64(run+24)-y0;let origin=y*pitch;
        let x=load64(run+8)-x0;let end=load64(run+16)-x0;
        while x<end {
            let point=origin+x;let cell=cells+point+pitch+1;
            if !load8(cell-pitch) {pcz_edge(edges,point,0);}
            if !load8(cell+1) {pcz_edge(edges,point+1,1);}
            if !load8(cell+pitch) {pcz_edge(edges,point+pitch+1,2);}
            if !load8(cell-1) {pcz_edge(edges,point+pitch,3);}
            x=x+1;
        }
        i=i+1;
    }
    let rings=cg_array();at=0;
    while at<size && !cg_error {
        if load8(edges+at) {
            let direction=0;
            while !(load8(edges+at)&(1<<direction)) {direction=direction+1;}
            let ring=pcz_walk(grid,x0,y0,edges,pitch,at,direction);
            if !ring {return rings;}
            if cg_count(rings)>=8192 {cg_fail("Copper zone boundary exceeds 8192 loops");return rings;}
            cg_push(rings,ring);
        }else {at=at+1;}
    }
    return rings;
}
fn pcz_area(ring) {
    let sum=0;let i=0;let n=cg_count(ring);
    while i<n {
        let a=cg_at(ring,i);let b=cg_at(ring,(i+1)%n);
        sum=sum+load64(a)*load64(b+8)-load64(a+8)*load64(b);
        i=i+1;
    }
    return sum;
}

fn pcz_left_edge(ring) {
    let found=-1;let left=1000001;let i=0;let n=cg_count(ring);
    while i<n {
        let a=cg_at(ring,i);let b=cg_at(ring,(i+1)%n);
        let x=load64(a);
        if x<left && x==load64(b) && load64(a+8)!=load64(b+8) {left=x;found=i;}
        i=i+1;
    }
    return found;
}
// Keep a circular list while fracturing holes. Rebuilding the entire
// polygon after every insertion made hundreds of clearances quadratic
// in arena space. A ray through the middle of a cell never hits a corner.
fn pcz_chain(ring) {
    let n=cg_count(ring);let list=m_take(16*n);let i=0;
    while i<n {
        store64(list+16*i,cg_at(ring,i));store64(list+16*i+8,list+16*((i+1)%n));
        i=i+1;
    }
    return list;
}
fn pcz_bridge(list,n,hole,edge,grid) {
    let count=cg_count(hole);let a=cg_at(hole,edge);let b=cg_at(hole,(edge+1)%count);
    let x=load64(a);let y=pc_min(load64(a+8),load64(b+8))+grid/2;
    let hit=0;let best=-1;let i=0;let link=list;
    while i<n && !cg_error {
        let from=load64(link);let next=load64(link+8);let to=load64(next);let px=load64(from);
        if px==load64(to) && px<x && px>best
            && pc_min(load64(from+8),load64(to+8))<y && y<pc_max(load64(from+8),load64(to+8)) {
            hit=link;best=px;
        }
        if !(i%64) {cg_step();}
        i=i+1;link=next;
    }
    if !hit {return cg_fail("A copper void could not be joined to its contour");}
    let inner=pcz_chain(hole)+edge*16;let joins=m_take(64);
    let outer_point=cg_v(best,y,0);let inner_point=cg_v(x,y,0);
    store64(joins,outer_point);store64(joins+8,joins+16);
    store64(joins+16,inner_point);store64(joins+24,load64(inner+8));
    store64(joins+32,inner_point);store64(joins+40,joins+48);
    store64(joins+48,outer_point);store64(joins+56,load64(hit+8));
    store64(hit+8,joins);store64(inner+8,joins+32);
    return 1;
}
fn pcz_island_polygon(board,island) {
    let grid=j_integer(board,"grid");
    let rings=pcz_boundaries(grid,load64(island+16));
    let outline=0;let holes=cg_array();let i=0;
    while i<cg_count(rings) && !cg_error {
        let ring=cg_at(rings,i);let area=pcz_area(ring);
        if area>0 {
            if outline {return cg_fail("A copper island has multiple external contours");}
            outline=ring;
        }else if area<0 {
            let edge=pcz_left_edge(ring);
            if edge<0 {return cg_fail("A copper void has no vertical boundary");}
            let row=m_take(24);store64(row,ring);store64(row+8,edge);
            store64(row+16,load64(cg_at(ring,edge)));cg_push(holes,row);
        }else {return cg_fail("A copper contour has zero area");}
        i=i+1;
    }
    if !outline || cg_error {return cg_fail("Copper island has no closed exterior");}
    i=1;
    while i<cg_count(holes) {
        let row=cg_at(holes,i);let k=i;let data=load64(holes+16);
        while k>0 && load64(cg_at(holes,k-1)+16)>load64(row+16) {
            store64(data+k*8,cg_at(holes,k-1));k=k-1;
        }
        store64(data+k*8,row);i=i+1;
    }
    if cg_count(holes) {
        let chain=pcz_chain(outline);let n=cg_count(outline);i=0;
        while i<cg_count(holes) && !cg_error {
            let row=cg_at(holes,i);let added=cg_count(load64(row))+4;
            if n+added>131072 {return cg_fail("PCB zone export exceeds 131072 contour vertices");}
            if !pcz_bridge(chain,n,load64(row),load64(row+8),grid) {return 0;}
            n=n+added;i=i+1;
        }
        let link=chain;outline=cg_array();i=0;
        while i<n && !cg_error {
            cg_push_limit(outline,load64(link),131072);link=load64(link+8);i=i+1;
        }
        if link!=chain {return cg_fail("Copper zone fracture is open");}
    }
    if pcz_area(outline)!=load64(island)*grid*grid*2 {
        return cg_fail("Copper contour area differs from the computed cells");
    }
    return outline;
}
