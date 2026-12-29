// Sweep the expanded X intervals in stable left-to-right order. Shape
// identities in reports, links and zone contacts always refer to input order.
import "geometry.flex";
import "endpoints.flex";
fn pc_sort_bounds(order,scratch,lo,hi) {
    if hi-lo<2 {return 0;}
    let mid=(lo+hi)/2;
    pc_sort_bounds(order,scratch,lo,mid);pc_sort_bounds(order,scratch,mid,hi);
    let i=lo;let j=mid;let k=lo;
    while k<hi {
        if i<mid && (j==hi || load64(load64(order+i*8))<=load64(load64(order+j*8))) {
            store64(scratch+k*8,load64(order+i*8));i=i+1;
        }else {store64(scratch+k*8,load64(order+j*8));j=j+1;}
        k=k+1;
    }
    bytes_copy(order+lo*8,scratch+lo*8,(hi-lo)*8);
    return 0;
}
fn pc_sweep(items,margin,holes) {
    let count=cg_j_count(items);let order=m_take(count*8);let i=0;
    let item=load64(items+16);
    while item {
        let r=j_integer(item,"radius");if holes {r=j_integer(item,"drill")/2;}
        let extra=pc_max(margin,j_integer(item,"rule_clearance"));
        let a=j_integer(item,"ax");let b=j_integer(item,"bx");
        let y=j_integer(item,"ay");let z=j_integer(item,"by");
        let row=m_take(48);
        store64(row,pc_min(a,b)-r-extra-2);store64(row+8,pc_max(a,b)+r+extra+2);
        store64(row+16,pc_min(y,z)-r-extra-2);store64(row+24,pc_max(y,z)+r+extra+2);
        store64(row+32,item);store64(row+40,i);store64(order+i*8,row);
        i=i+1;item=load64(item+24);
    }
    pc_sort_bounds(order,m_take(count*8),0,count);return order;
}
fn pc_sweep_y(a,b) {return load64(a+16)<=load64(b+24) && load64(a+24)>=load64(b+16);}
// The failing margin is a strict upper bound. Reuse the exact geometric
// predicate to find the largest whole micrometre of free space.
fn pc_measured_clearance(a,b,margin) {
    let lo=0;let hi=margin;
    while hi-lo>1 {
        let mid=(lo+hi)/2;
        if pc_pair_clearance(a,b,mid) {hi=mid;}else {lo=mid;}
    }
    return lo;
}
fn pc_pair_scan(board,parents,issues,links) {
    let shapes=j_get(board,"copper");let count=cg_j_count(shapes);let i=0;
    let order=pc_sweep(shapes,pc_max(j_integer(board,"clearance"),j_integer(board,"largest_layer_gap")),0);let contacts=0;
    if issues && j_integer(j_get(board,"fab"),"check_dangling") {contacts=cg_zero_words(count);}
    while i<count && !cg_error {
        let left=load64(order+i*8);let a=load64(left+32);let k=i+1;
        let layer=j_integer(a,"layers");let name=j_string(a,"net");
        while k<count && !cg_error && load64(load64(order+k*8))<=load64(left+8) {
            let right=load64(order+k*8);let b=load64(right+32);cg_step();
            if pc_sweep_y(left,right) && (layer&j_integer(b,"layers")) {
                let x=load64(left+40);let y=load64(right+40);
                let same=m_len(name) && m_eq(name,j_string(b,"net"));
                let radius=j_integer(a,"radius")+j_integer(b,"radius");
                if !links && !same {
                    let margin=pc_pair_margin(board,a,b);
                    if pc_pair_clearance(a,b,margin) {
                        let first=j_string(a,"id");let last=j_string(b,"id");
                        if x>y {first=j_string(b,"id");last=j_string(a,"id");}
                        let issue=pc_issue(issues,"copper_clearance",first,last);
                        cg_j_text(issue,"unit","um");cg_j_int(issue,"actual",pc_measured_clearance(a,b,margin));
                        cg_j_int(issue,"limit",margin);
                        if m_len(name) && m_len(j_string(b,"net")) && pc_conducts(a,b,radius) {
                            pc_issue(issues,"short_circuit",first,last);
                        }
                    }
                }else if (contacts || pc_root(parents,x)!=pc_root(parents,y)) && pc_conducts(a,b,radius) {
                    if contacts {
                        pc_end_touch(contacts+x*8,a,b,radius);
                        pc_end_touch(contacts+y*8,b,a,radius);
                    }
                    pc_join(parents,x,y);
                    if links {
                        let pair=j_array();j_add(pair,0,j_number(pc_min(x,y)));j_add(pair,0,j_number(pc_max(x,y)));j_add(links,0,pair);
                    }
                }
            }
            k=k+1;
        }
        i=i+1;
    }
    if contacts && !cg_error {pc_end_review(board,contacts,issues);}
    return !cg_error;
}
fn pc_drill_scan(board,issues,gap) {
    let holes=j_get(board,"holes");let count=cg_j_count(holes);let order=pc_sweep(holes,gap,1);let i=0;
    while i<count && !cg_error {
        let left=load64(order+i*8);let a=load64(left+32);let k=i+1;
        while k<count && !cg_error && load64(load64(order+k*8))<=load64(left+8) {
            let right=load64(order+k*8);let b=load64(right+32);cg_step();
            if pc_sweep_y(left,right) && pc_drill_layers(a,b) {
                if pc_overlapping_drills(a,b) {pc_issue(issues,"overlapping_drills",j_string(a,"id"),j_string(b,"id"));}
                else if gap && pc_close(a,b,j_integer(a,"drill")/2+j_integer(b,"drill")/2+gap,1) {
                    pc_issue(issues,"hole_to_hole_clearance",j_string(a,"id"),j_string(b,"id"));
                }
            }
            k=k+1;
        }
        i=i+1;
    }
    return !cg_error;
}

// The physical union-find contains exactly one intended net per root. Count
// roots that touch a pad once, then identify orphan tracks and vias in O(n).
fn pc_connections(board,parents,pointers,count,issues,unrouted) {
    let nets=j_get(board,"nets");let groups=cg_zero_words(cg_j_count(nets)+1);
    let marked=cg_zero_words(count+j_integer(board,"zone_island_count"));let i=0;
    while i<count && !cg_error {
        let shape=load64(pointers+i*8);
        if m_eq(j_string(shape,"kind"),"pad") && m_len(j_string(shape,"net")) {
            let at=marked+pc_root(parents,i)*8;
            if !load64(at) {
                let net=pc_net(nets,j_string(shape,"net"));let index=groups+j_integer(net,"id")*8;
                store64(index,load64(index)+1);store64(at,1);
            }
        }
        i=i+1;
    }
    let net=load64(nets+16);let needed=0;let split=j_object();
    while net && !cg_error {
        let n=load64(groups+j_integer(net,"id")*8);
        if cg_j_count(j_get(net,"nodes"))<2 {pc_issue(issues,"net_has_fewer_than_two_pins",j_string(net,"name"),"");}
        if n>1 {
            let row=j_object();cg_j_text(row,"net",j_string(net,"name"));cg_j_int(row,"groups",n);
            let pads=j_array();j_add(row,"pad_groups",pads);cg_j_int(split,j_string(net,"name"),pads);
            cg_j_int(row,"connections_needed",n-1);j_add(unrouted,0,row);needed=needed+n-1;
        }
        net=load64(net+24);
    }
    i=0;
    while i<count && !cg_error {
        let shape=load64(pointers+i*8);let net=j_string(shape,"net");
        let at=marked+pc_root(parents,i)*8;
        if m_len(net) && !load64(at) {
            pc_issue(issues,"isolated_copper",j_string(shape,"id"),net);
        }else if needed && m_eq(j_string(shape,"kind"),"pad") {
            let pads=j_integer(split,net);
            if pads {
                if load64(at)==1 {store64(at,j_array());j_add(pads,0,load64(at));}
                j_add(load64(at),0,j_text(j_string(shape,"id")));
            }
        }
        i=i+1;
    }
    return needed;
}

// Spatial candidate pass for the net-independent editor spacing view.
// Each pair is stored once on its lower input index even when its geometry
// was visited in the opposite order. Sorting rows keeps the wire format stable.
fn pc_spacing_add(table,keys,i,j) {
    let at=table+pc_min(i,j)*8;
    if !load64(at) {store64(at,cg_array());}
    cg_push_limit(load64(at),keys+pc_max(i,j)*8,pc_shape_limit());return 1;
}
fn pc_spacing_scan(board,pairs,holes) {
    let items=j_get(board,"copper");let n=cg_j_count(items);
    let margin=pc_max(j_integer(board,"largest_layer_gap"),j_integer(board,"clearance"));
    let order=pc_sweep(items,margin,0);let keys=m_take(n*8);let i=0;let total=0;
    while i<n {store64(keys+i*8,i);i=i+1;}
    i=0;
    while i<n && !cg_error {
        let left=load64(order+i*8);let a=load64(left+32);let k=i+1;
        while k<n && !cg_error && load64(load64(order+k*8))<=load64(left+8) {
            let right=load64(order+k*8);cg_step();
            if pc_sweep_y(left,right) {
                let b=load64(right+32);let x=load64(left+40);let y=load64(right+40);
                if (j_integer(a,"layers")&j_integer(b,"layers")) && pc_pair_clearance(a,b,pc_pair_margin(board,a,b)) {
                    total=total+pc_spacing_add(pairs,keys,x,y);
                }
                if j_integer(a,"drill") && j_integer(b,"drill") && pc_drill_layers(a,b) && pc_overlapping_drills(a,b) {
                    total=total+pc_spacing_add(holes,keys,x,y);
                }
                if total>524288 {return cg_fail("Too many spacing pairs for a single report");}
            }
            k=k+1;
        }
        i=i+1;
    }
    return !cg_error;
}
fn pc_spacing_row(table,index,wide) {
    let entries=load64(table+index*8);let n=cg_count(entries);let i=0;
    let bits=0;let list=j_array();
    if wide && n>1 {pc_sort_bounds(load64(entries+16),m_take(n*8),0,n);}
    while i<n {
        let other=load64(cg_at(entries,i));
        if wide {j_add(list,0,j_number(other));}else {bits=bits|(1<<other);}
        i=i+1;
    }
    if wide {return list;}
    return j_number(bits);
}
