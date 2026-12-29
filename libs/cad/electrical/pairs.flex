// Differential constraints are measured edge to edge, on a shared layer.
// Coupled distance is the UNION of valid parallel projections on each trace.
// Splitting a track at a routing waypoint cannot double-count its coverage.
import "fabrication.flex";
import "sweep.flex";
fn pc_pair_interval(a,b,length,gap,spans) {
    if !length {return 0;}
    let ax=j_integer(a,"ax");let ay=j_integer(a,"ay");
    let dx=j_integer(a,"bx")-ax;let dy=j_integer(a,"by")-ay;
    let x=j_integer(b,"ax")-ax;let y=j_integer(b,"ay")-ay;
    let r=j_integer(b,"bx")-ax;let t=j_integer(b,"by")-ay;
    if dx*(t-y)!=dy*(r-x) {return 0;}
    let center=gap+j_integer(a,"radius")+j_integer(b,"radius");
    if !pc_perpendicular(cg_abs(dx*y-dy*x),dx*dx+dy*dy,center,0) {return 0;}
    let p=(x*dx+y*dy)/length;let q=(r*dx+t*dy)/length;
    let first=pc_max(0,pc_min(p,q));let last=pc_min(length,pc_max(p,q));
    if last>first {cg_push_limit(spans,cg_v(first,last,0),pc_shape_limit());}
    return 0;
}
fn pc_pair_coverage(spans) {
    let n=cg_count(spans);if !n {return 0;}
    let data=load64(spans+16);pc_sort_bounds(data,m_take(n*8),0,n);
    let covered=0;let end=0;let i=0;
    while i<n {
        let span=cg_at(spans,i);let start=pc_max(end,load64(span));let last=load64(span+8);
        if last>start {covered=covered+last-start;end=last;}
        i=i+1;
    }
    return covered;
}
fn pc_pair_uncoupled(a,b,minimum,maximum,issues) {
    let first=j_integer(a,"tracks");let other=j_integer(b,"tracks");
    let i=0;let uncovered=0;let too_close=0;
    while i<cg_count(first) && !cg_error {
        let left=cg_at(first,i);let length=pc_trace_length(left);let j=0;let ranges=cg_array();
        let mask=j_integer(left,"layers");
        while j<cg_count(other) && !cg_error {
            cg_step();let right=cg_at(other,j);
            if j_integer(right,"layers")==mask {
                let r=j_integer(left,"radius")+j_integer(right,"radius");
                if minimum && !too_close && pc_close(left,right,r+minimum,1) {
                    pc_issue(issues,"diff_pair_min_gap",j_string(left,"id"),j_string(right,"id"));too_close=1;
                }
                if maximum {pc_pair_interval(left,right,length,maximum,ranges);}
            }
            j=j+1;
        }
        if maximum {uncovered=uncovered+length-pc_pair_coverage(ranges);}
        i=i+1;
    }
    return uncovered;
}
fn pc_pair_record(rule,a,b,default_skew,results,issues) {
    let ma=j_integer(a,"metrics");let mb=j_integer(b,"metrics");
    let name=j_string(ma,"net");let mate=j_string(mb,"net");
    let id=m_cat(name,m_cat("/",mate));let pair=j_object();cg_j_text(pair,"pair",id);j_add(results,0,pair);
    let skew=cg_abs(j_integer(ma,"length_um")-j_integer(mb,"length_um"));
    let tolerance=pc_field(rule,"max_skew",default_skew,0,5000000);
    cg_j_int(pair,"skew_um",skew);
    if !j_integer(ma,"trace_um") || !j_integer(mb,"trace_um") {pc_issue(issues,"diff_pair_unrouted",name,mate);}
    if skew>tolerance {pc_measure(issues,"diff_pair_skew",id,"skew_um",skew,tolerance);}
    let mask=j_integer(ma,"layers");let mask_b=j_integer(mb,"layers");
    if mask!=mask_b || (mask&(mask-1)) || (mask_b&(mask_b-1)) {
        if pc_setting(rule,"single_layer",0) {pc_issue(issues,"diff_pair_layer_change",name,mate);}
        else {pc_advice(issues,"diff_pair_layer_change",name,mate);}
    }
    let minimum=pc_field(rule,"min_gap",0,0,100000);let maximum=pc_field(rule,"max_gap",0,0,100000);
    if (j_get(rule,"max_gap") && (!maximum || maximum<minimum)) || (j_get(rule,"max_uncoupled") && !maximum) {
        return cg_fail("Differential coupling needs a positive max_gap at least as large as min_gap");
    }
    if minimum || maximum {
        let x=pc_pair_uncoupled(a,b,minimum,maximum,issues);
        if maximum {
            let y=pc_pair_uncoupled(b,a,0,maximum,issues);
            let uncovered=pc_max(x,y);let limit=pc_field(rule,"max_uncoupled",0,0,5000000);
            cg_j_int(pair,"uncoupled_positive_um",x);cg_j_int(pair,"uncoupled_negative_um",y);
            if uncovered>limit {
                let code="diff_pair_max_gap";if j_get(rule,"max_uncoupled") {code="diff_pair_uncoupled";}
                pc_measure(issues,code,id,"uncoupled_um",uncovered,limit);
            }
        }
    }
    if j_get(rule,"max_skew_ps") {
        let limit=er_integer(rule,"max_skew_ps",0,1000000000);
        if !j_get(ma,"delay_ps") || !j_get(mb,"delay_ps") {pc_advice(issues,"unknown_pair_delay",name,mate);}
        else {
            let delta=cg_abs(j_integer(ma,"delay_ps")-j_integer(mb,"delay_ps"));
            cg_j_int(pair,"skew_ps",delta);
            if delta>limit {pc_measure(issues,"diff_pair_delay_skew",id,"skew_ps",delta,limit);}
        }
    }
    return !cg_error;
}
fn pc_auto_mate(name) {
    let n=m_len(name);
    if n>3 && m_eq(name+n-3,"_DP") {return m_cat(m_slice(name,n-3),"_DM");}
    if n>2 && m_eq(name+n-2,"_P") {return m_cat(m_slice(name,n-2),"_N");}
    if n>1 && load8(name+n-1)==43 {return m_cat(m_slice(name,n-1),"-");}
    return "";
}
fn pc_pairs(board,index,out,issues) {
    let substrate=j_get(j_integer(board,"source_record"),"board");let explicit=er_list(substrate,"differential_pairs");
    let paired=j_object();let results=j_array();let skew=j_integer(j_get(board,"fab"),"max_diff_skew");
    while explicit && !cg_error {
        if !pc_fields(explicit,"[\"positive\",\"negative\",\"max_skew\",\"min_gap\",\"max_gap\",\"max_uncoupled\",\"single_layer\",\"max_skew_ps\"]") {return 0;}
        let name=j_string(explicit,"positive");let mate=j_string(explicit,"negative");
        let a=j_get(index,name);let b=j_get(index,mate);
        if !a || !b || a==b || j_get(paired,name) || j_get(paired,mate) {
            return cg_fail("Differential pair requires two distinct declared, unpaired nets");
        }
        cg_j_int(paired,name,1);cg_j_int(paired,mate,1);
        pc_pair_record(explicit,a,b,skew,results,issues);explicit=load64(explicit+24);
    }
    let net=er_first(j_get(board,"nets"));
    while net && !cg_error {
        let name=j_string(net,"name");let mate=pc_auto_mate(name);let a=j_get(index,name);let b=j_get(index,mate);
        if b && !j_get(paired,name) && !j_get(paired,mate) && cg_count(j_integer(a,"tracks")) && cg_count(j_integer(b,"tracks")) {
            pc_pair_record(0,a,b,skew,results,issues);
        }
        net=load64(net+24);
    }
    if er_first(results) {j_add(out,"differential_pairs",results);}
    return !cg_error;
}
fn pc_length_groups(board,index,out,issues) {
    let substrate=j_get(j_integer(board,"source_record"),"board");let group=er_list(substrate,"length_groups");let rows=j_array();
    while group && !cg_error {
        if !pc_fields(group,"[\"name\",\"nets\",\"max_skew\"]") || !j_get(group,"max_skew") {return cg_fail("Length groups require max_skew");}
        let min=0;let max=0;let seen=j_object();let n=0;let net=er_list(group,"nets");
        while net && !cg_error {
            if j_kind(net)!=2 || !j_get(index,j_value(net)) || j_get(seen,j_value(net)) {
                return cg_fail("Length group contains an unknown or duplicate net");
            }
            cg_j_int(seen,j_value(net),1);
            let metrics=j_integer(j_get(index,j_value(net)),"metrics");let length=j_integer(metrics,"length_um");
            if !n || length<min {min=length;}
            max=pc_max(max,length);n=n+1;net=load64(net+24);
        }
        if n<2 {return cg_fail("Length group needs at least two nets");}
        let limit=pc_field(group,"max_skew",0,0,5000000);let name=j_string(group,"name");let row=j_object();
        cg_j_text(row,"name",name);cg_j_int(row,"skew_um",max-min);j_add(rows,0,row);
        if max-min>limit {pc_measure(issues,"length_group_skew",name,"skew_um",max-min,limit);}
        group=load64(group+24);
    }
    if er_first(rows) {j_add(out,"length_groups",rows);}
    return !cg_error;
}
