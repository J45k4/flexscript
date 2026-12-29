// Deterministic single-face copper fill on the selected cell lattice.
// Rectangular cell coverage is conservative against continuous obstacles.
import "zone-thermal.flex";
import "regions.flex";
import "zone-obstacles.flex";
import "zone-islands.flex";

fn pcz_first(grid,center) {
    return pc_max(center+grid/2-1,0)/grid;
}
fn pcz_paint(grid,row,count,left,right,value) {
    let i=pc_min(pcz_first(grid,left),count);let end=pc_min(pcz_first(grid,right),count);
    let word=value*0x0101010101010101;
    while i+8<=end {store64(row+i,word);i=i+8;}
    while i<end {store8(row+i,value);i=i+1;}
    return 0;
}
fn pcz_x_at(ax,ay,bx,by,y) {
    if ay==by {return ax;}
    return ax+(bx-ax)*(y-ay)/(by-ay);
}
fn pcz_clip(grid,row,count,y,ax,ay,bx,by,margin) {
    let low=pc_max(pc_min(ay,by),y-margin);
    let high=pc_min(pc_max(ay,by),y+margin);
    if low>high {return 0;}
    let x0=pcz_x_at(ax,ay,bx,by,low);
    let x1=bx;
    if ay!=by {x1=pcz_x_at(ax,ay,bx,by,high);}
    pcz_paint(grid,row,count,pc_min(x0,x1)-margin,pc_max(x0,x1)+margin+1,0);
    return 0;
}
fn pcz_ring_cells(grid,row,count,y,ring,margin,points) {
    let n=cg_count(ring);let hits=0;let i=0;
    while i<n {
        let a=cg_at(ring,i);let b=cg_at(ring,(i+1)%n);
        let ax=load64(a)/1000;let ay=load64(a+8)/1000;let bx=load64(b)/1000;let by=load64(b+8)/1000;
        if (ay>y)!=(by>y) {
            let x=pcz_x_at(ax,ay,bx,by,y);let at=hits;
            while at>0 && load64(points+(at-1)*8)>x {
                store64(points+at*8,load64(points+(at-1)*8));at=at-1;
            }
            store64(points+at*8,x);hits=hits+1;
        }
        i=i+1;
    }
    i=0;
    while i+1<hits {
        pcz_paint(grid,row,count,load64(points+i*8),load64(points+(i+1)*8),1);i=i+2;
    }
    i=0;
    while i<n {
        let a=cg_at(ring,i);let b=cg_at(ring,(i+1)%n);
        pcz_clip(grid,row,count,y,load64(a)/1000,load64(a+8)/1000,load64(b)/1000,load64(b+8)/1000,margin);
        i=i+1;
    }
    return 0;
}
fn pcz_row(grid,row,usable,count,y,board,zone,points) {
    let margin=pc_max(j_integer(board,"clearance"),j_integer(zone,"rule_clearance"));
    pcz_paint(grid,row,count,0,count*grid,0);
    pcz_ring_cells(grid,row,count,y,j_integer(zone,"ring"),grid/2+1,points);
    let perimeter=j_integer(board,"outline_ring");let edge_gap=pc_max(margin,j_integer(j_get(board,"fab"),"min_edge_clearance"));
    if perimeter {
        pcz_paint(grid,usable,count,0,count*grid,0);
        pcz_ring_cells(grid,usable,count,y,perimeter,edge_gap+grid/2+2,points);
        let i=0;
        while i<count {
            if !load8(usable+i) {store8(row+i,0);}
            i=i+1;
        }
    }else {
        if y<edge_gap+grid/2 || y>j_integer(board,"height")-edge_gap-grid/2 {
            pcz_paint(grid,row,count,0,count*grid,0);return 0;
        }
        pcz_paint(grid,row,count,0,edge_gap+grid/2,0);
        pcz_paint(grid,row,count,j_integer(board,"width")-edge_gap-grid/2+1,count*grid,0);
    }
    return 0;
}

// Each row run starts with its parent and shape fields in integer cell units.
// Neighboring runs only conduct across a shared edge with positive width.
fn pcz_find(row) {
    let root=row;
    while load64(root)!=root {root=load64(root);}
    while row!=root {
        let next=load64(row);store64(row,root);row=next;
    }
    return root;
}
fn pcz_union(rows,start,middle,end) {
    let i=start;let j=middle;
    while i<middle && j<end {
        let below=cg_at(rows,i);let here=cg_at(rows,j);
        let l=load64(below+8);let r=load64(below+16);
        let a=load64(here+8);let b=load64(here+16);
        if l<b && a<r {
            let p=pcz_find(below);let q=pcz_find(here);
            if p!=q {store64(q,p);}
        }
        if r<=b {i=i+1;}else {j=j+1;}
    }
    return 0;
}

// Clear cells whose rectangular copper would lie closer than the effective
// clearance to a higher-priority fill on another net. Row and column
// distances are measured between cell boundaries, in integer micrometres.
fn pcz_blockers(board,zone,filled) {
    let grid=j_integer(zone,"grid");
    let out=cg_array();let layer=j_integer(zone,"layers");let net=j_string(zone,"net");
    let margin=pc_max(j_integer(board,"clearance"),j_integer(zone,"rule_clearance"));
    let i=0;
    while i<cg_count(filled) && !cg_error {
        let other=cg_at(filled,i);
        if j_integer(other,"layers")==layer && !m_eq(j_string(other,"net"),net) {
            let gap=pc_max(margin,j_integer(other,"rule_clearance"));
            let item=m_take(32);store64(item,j_integer(other,"runs"));
            store64(item+8,j_integer(other,"row_offsets"));store64(item+16,gap);
            store64(item+24,(gap+grid-1)/grid);cg_push(out,item);
        }
        i=i+1;
    }
    return out;
}
fn pcz_prior_clearance(grid,row,w,y,h,blockers) {
    let i=0;
    while i<cg_count(blockers) && !cg_error {
        let item=cg_at(blockers,i);let runs=load64(item);let offsets=load64(item+8);
        let gap=load64(item+16);let bound=load64(item+24);
        let k=pc_max(0,y-bound);let last=pc_min(h-1,y+bound);
        while k<=last && !cg_error {
            let index=load64(offsets+k*8);let end=load64(offsets+(k+1)*8);
            if index<end {
                let dy=pc_max(0,cg_abs(y-k)-1)*grid;
                let square=gap*gap-dy*dy;let dx=cg_sqrt(square);
                if dx*dx<square {dx=dx+1;}
                let clear=(dx+grid-1)/grid;
                while index<end && !cg_error {
                    cg_step();
                    let run=cg_at(runs,index);
                    pcz_paint(grid,row,w,(load64(run+8)-clear)*grid,(load64(run+16)+clear)*grid,0);
                    index=index+1;
                }
            }
            k=k+1;
        }
        i=i+1;
    }
    return 0;
}

fn pcz_thermal_row(grid,row,w,y,targets) {
    let i=0;
    while i<cg_count(targets) {
        let pad=cg_at(targets,i);
        if y>=load64(pad+32) && y<load64(pad+40) && (y<load64(pad+64) || y>=load64(pad+72)) {
            pcz_paint(grid,row,w,load64(pad+16)*grid,load64(pad+48)*grid,0);
            pcz_paint(grid,row,w,load64(pad+56)*grid,load64(pad+24)*grid,0);
        }
        i=i+1;
    }
    return 0;
}

fn pcz_runs(board,zone,filled,cells) {
    let grid=j_integer(zone,"grid");
    let w=j_integer(board,"width")/grid;let h=j_integer(board,"height")/grid;
    let usable=m_take(w);let points=m_take(pc_max(cg_count(j_integer(board,"outline_ring")),cg_count(j_integer(zone,"ring")))*8);
    let blockers=pcz_blockers(board,zone,filled);
    let targets=0;
    if j_integer(zone,"thermal_gap") {
        targets=pct_targets(board,zone);cg_j_int(zone,"thermal_targets",targets);
    }
    let y=0;
    while y<h && !cg_error {
        cg_step();pcz_row(grid,cells+y*w,usable,w,y*grid+grid/2,board,zone,points);y=y+1;
    }
    pcz_obstacles(board,zone,cells,w,h);
    let out=cg_array();let start=0;y=0;let offsets=m_take((h+1)*8);
    while y<h && !cg_error {
        cg_step();
        let middle=cg_count(out);store64(offsets+y*8,middle);
        let row=cells+y*w;
        pcz_prior_clearance(grid,row,w,y,h,blockers);
        pc_keepout_row(grid,row,w,y*grid+grid/2,board,j_integer(zone,"layers"));
        if targets {pcz_thermal_row(grid,row,w,y,targets);}
        let x=0;
        while x<w && !cg_error {
            if load8(row+x) {
                let left=x;
                while x+8<=w && load64(row+x)==0x0101010101010101 {x=x+8;}
                while x<w && load8(row+x) {x=x+1;}
                if cg_count(out)>=131072 {cg_fail("Copper zone fill exceeds its run budget");return out;}
                let run=m_take(40);store64(run,run);
                store64(run+8,left);store64(run+16,x);store64(run+24,y);store64(run+32,0);
                cg_push_limit(out,run,131072);
            }else {
                while x+8<=w && !load64(row+x) {x=x+8;}
                while x<w && !load8(row+x) {x=x+1;}
            }
        }
        pcz_union(out,start,middle,cg_count(out));start=middle;y=y+1;
    }
    store64(offsets+h*8,cg_count(out));cg_j_int(zone,"row_offsets",offsets);
    cg_j_int(zone,"runs",out);cg_j_int(zone,"grid_width",w);cg_j_int(zone,"grid_height",h);
    return out;
}

// A contact list is sparse and preserves input order regardless of board size.
// Each shape visits only the filled rows in its own vertical extent.
fn pcz_contacts(board,zone,runs) {
    let grid=j_integer(zone,"grid");
    let offsets=j_integer(zone,"row_offsets");let h=j_integer(zone,"grid_height");
    let list=j_get(board,"copper");let shape=load64(list+16);let index=0;
    let touched=cg_zero_words((cg_j_count(list)+7)/8);cg_j_int(zone,"contact_flags",touched);
    let net=j_string(zone,"net");let layer=j_integer(zone,"layers");
    while shape && !cg_error {
        if (layer&j_integer(shape,"layers")) && m_eq(net,j_string(shape,"net")) {
            let r=j_integer(shape,"radius");let a=j_integer(shape,"ay");let b=j_integer(shape,"by");
            let y=pc_max(0,pct_floor_cell(grid,pc_min(a,b)-r));
            let end=pc_min(h,pct_ceil_cell(grid,pc_max(a,b)+r));
            while y<end && !cg_error {
                let k=load64(offsets+y*8);let next=load64(offsets+(y+1)*8);
                while k<next && !cg_error {
                    cg_step();
                    let run=cg_at(runs,k);let island=load64(pcz_find(run)+32);
                    if load64(island+32)!=index+1 && pc_shape_touches_rect(shape,load64(run+8)*grid,y*grid,load64(run+16)*grid,y*grid+grid) {
                        cg_push_limit(load64(island+8),index+1,pc_shape_limit());
                        store64(island+32,index+1);store8(touched+index,1);
                    }
                    k=k+1;
                }
                y=y+1;
            }
        }
        shape=load64(shape+24);index=index+1;
    }
    return !cg_error;
}
fn pcz_measure(board,zone,runs) {
    let islands=cg_array();let i=0;
    while i<cg_count(runs) && !cg_error {
        let run=cg_at(runs,i);let root=pcz_find(run);let island=load64(root+32);
        if !island {
            island=cg_zero_words(5);store64(island+8,cg_array());store64(island+16,cg_array());
            store64(root+32,island);cg_push(islands,island);
        }
        cg_push_limit(load64(island+16),run,131072);
        store64(island,load64(island)+load64(run+16)-load64(run+8));i=i+1;
    }
    if !cg_error {pcz_contacts(board,zone,runs);}
    return islands;
}

fn pcz_priority_order(source) {
    let out=cg_array();let zone=load64(source+16);
    while zone {
        cg_push(out,zone);
        let i=cg_count(out)-1;let data=load64(out+16);let priority=j_integer(zone,"priority");
        while i>0 && j_integer(cg_at(out,i-1),"priority")<priority {
            store64(data+i*8,cg_at(out,i-1));i=i-1;
        }
        store64(data+i*8,zone);zone=load64(zone+24);
    }
    return out;
}

fn pcz_join_row(ar,ra,br,rb,y,neighbor,parents,links) {
    let i=load64(ra+y*8);let end_a=load64(ra+(y+1)*8);
    let j=load64(rb+neighbor*8);let end_b=load64(rb+(neighbor+1)*8);
    let edge=0;if y==neighbor {edge=1;}
    while i<end_a && j<end_b && !cg_error {
        cg_step();
        let left=cg_at(ar,i);let right=cg_at(br,j);
        let x=load64(left+16);let z=load64(right+16);
        if load64(left+8)<z+edge && load64(right+8)<x+edge {
            let aa=load64(load64(pcz_find(left)+32)+24);
            let bb=load64(load64(pcz_find(right)+32)+24);
            let p=pcz_find(parents+aa*8);let q=pcz_find(parents+bb*8);
            if p!=q {
                store64(q,p);
                let pair=j_array();
                j_add(pair,0,j_number(aa));j_add(pair,0,j_number(bb));j_add(links,0,pair);
            }
        }
        if x<=z {i=i+1;}else {j=j+1;}
    }
    return 0;
}

fn pcz_join_zones(a,b,h,parents,links) {
    let first=j_integer(a,"islands");let second=j_integer(b,"islands");
    if !cg_count(first) || !cg_count(second) {return 0;}
    let pa=0;let pb=0;
    if cg_count(first)==1 && cg_count(second)==1 {
        pa=parents+load64(cg_at(first,0)+24)*8;
        pb=parents+load64(cg_at(second,0)+24)*8;
    }
    let ar=j_integer(a,"runs");let br=j_integer(b,"runs");
    let ra=j_integer(a,"row_offsets");let rb=j_integer(b,"row_offsets");
    let y=0;
    while y<h && !cg_error && (!pa || pcz_find(pa)!=pcz_find(pb)) {
        if load64(ra+y*8)!=load64(ra+(y+1)*8) {
            let near=pc_max(0,y-1);let last=pc_min(h-1,y+1);
            while near<=last && !cg_error {
                pcz_join_row(ar,ra,br,rb,y,near,parents,links);near=near+1;
            }
        }
        y=y+1;
    }
    return 0;
}
fn pcz_zone_links(board) {
    let grid=j_integer(board,"grid");
    // Island indices follow authored order, independent of fill priority.
    let count=0;let zones=j_get(board,"zones");let zone=load64(zones+16);
    while zone {
        let islands=j_integer(zone,"islands");let i=0;
        while i<cg_count(islands) {
            store64(cg_at(islands,i)+24,count);i=i+1;count=count+1;
        }
        zone=load64(zone+24);
    }
    if count>pc_shape_limit() {return cg_fail("Zone island budget exceeded");}
    cg_j_int(board,"zone_island_count",count);
    let parents=m_take(count*8);let i=0;
    while i<count {let p=parents+i*8;store64(p,p);i=i+1;}
    let links=j_array();let h=j_integer(board,"height")/grid;zone=load64(zones+16);
    while zone && !cg_error {
        let other=load64(zone+24);
        while other && !cg_error {
            if j_integer(zone,"layers")==j_integer(other,"layers") && m_eq(j_string(zone,"net"),j_string(other,"net")) {
                pcz_join_zones(zone,other,h,parents,links);
            }
            other=load64(other+24);
        }
        zone=load64(zone+24);
    }
    if j_integer(j_get(board,"fab"),"remove_islands") && !cg_error {links=pcz_prune(board,parents,links,count);}
    if cg_j_count(links) {j_add(board,"zone_links",links);}
    return !cg_error;
}

fn pc_zone_fill(board) {
    let grid=j_integer(board,"grid");
    let cells=m_take((j_integer(board,"width")/grid)*(j_integer(board,"height")/grid));
    let order=pcz_priority_order(j_get(board,"zones"));let filled=cg_array();let i=0;
    while i<cg_count(order) && !cg_error {
        let zone=cg_at(order,i);
        let runs=pcz_runs(board,zone,filled,cells);let islands=pcz_measure(board,zone,runs);
        cg_j_int(zone,"islands",islands);cg_push(filled,zone);i=i+1;
    }
    if cg_error {return 0;}
    return pcz_zone_links(board) && pct_report(board);
}

fn pcz_summary(board) {
    let zones=j_array();let zone=load64(j_get(board,"zones")+16);
    while zone {
        let result=j_object();cg_j_text(result,"id",j_string(zone,"id"));
        cg_j_text(result,"layer",j_string(zone,"layer"));cg_j_text(result,"net",j_string(zone,"net"));
        let all=j_integer(zone,"islands");let islands=j_array();let i=0;
        while i<cg_count(all) {
            let island=cg_at(all,i);let row=j_object();let contacts=j_array();let k=0;
            cg_j_int(row,"cells",load64(island));j_add(row,"contacts",contacts);
            let indices=load64(island+8);
            while k<cg_count(indices) {j_add(contacts,0,j_number(cg_at(indices,k)-1));k=k+1;}
            j_add(islands,0,row);i=i+1;
        }
        j_add(result,"islands",islands);
        if j_integer(zone,"removed_islands") {cg_j_int(result,"removed_islands",j_integer(zone,"removed_islands"));}
        let thermals=j_get(zone,"thermals");if thermals {j_add(result,"thermals",cg_json_copy(thermals));}
        j_add(zones,0,result);
        zone=load64(zone+24);
    }
    return zones;
}
