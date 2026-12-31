// Thermal RC graph in SI. Conductances are symmetric. Backward Euler
// reuses the inverse of G+C/dt for repeated time steps. Node order is
// the order of the user-supplied heat vector. No hidden convection path.
import "drive-common.flex";

fn drv_thermal_id(spec,id) {
    let p=drv_first(j_get(spec,"nodes"));let i=0;
    while p {
        if m_eq(j_string(p,"id"),id) {return i;}
        p=drv_next(p);i=i+1;
    }
    return -1;
}
// Either enter a measured lumped quantity or derive it from a declared
// material and geometry. Do not mix the two sources in one element.
fn drv_node_capacity(out,node) {
    let m=j_get(node,"massKg");let v=j_get(node,"volumeMm3");let rho=j_get(node,"densityKgM3");
    if !m && !v && !rho && !j_get(node,"specificHeatJPerKgK") {return drv_pos(out,node,"capacityJPerK");}
    if j_get(node,"capacityJPerK") || (m && (v || rho)) {
        drv_invalid(out,"capacityJPerK","Choose direct capacity, mass or volume and density");return 0;
    }
    let mass=0;
    if m {mass=drv_pos(out,node,"massKg");}
    else {mass=drv_ratio(f64_mul(drv_pos(out,node,"volumeMm3"),drv_pos(out,node,"densityKgM3")),1000000000);}
    return f64_mul(mass,drv_pos(out,node,"specificHeatJPerKgK"));
}
fn drv_ambient_link(out,node) {
    if !j_get(node,"surfaceMm2") && !j_get(node,"convectionWPerM2K") {return drv_nn(out,node,"ambientWPerK");}
    if j_get(node,"ambientWPerK") {drv_invalid(out,"ambientWPerK","Choose direct conductance or surface convection");return 0;}
    return drv_ratio(f64_mul(drv_pos(out,node,"surfaceMm2"),drv_nn(out,node,"convectionWPerM2K")),1000000);
}
fn drv_solid_link(out,link) {
    if !j_get(link,"conductivityWPerMK") && !j_get(link,"areaMm2") && !j_get(link,"lengthMm") {
        return drv_pos(out,link,"wPerK");
    }
    if j_get(link,"wPerK") {drv_invalid(out,"wPerK","Choose direct conductance or a solid heat path");return 0;}
    let k=drv_pos(out,link,"conductivityWPerMK");let area=drv_pos(out,link,"areaMm2");
    let length=drv_pos(out,link,"lengthMm");if !drv_ready(out) {return 0;}
    return f64_div(f64_mul(k,area),drv_scale(length,1000));
}
// State header contains n, ambient, last dt, G, inverse, scratch matrix,
// rhs, solution, C, ambient links, T, peak T, max T, external heat and time.
fn drv_thermal_init(out,spec) {
    let nodes=drv_items(out,spec,"nodes",1,24);let links=drv_items(out,spec,"links",0,256);
    let ambient=drv_num(out,spec,"ambientC");
    if !drv_ready(out) {return 0;}
    let n=cg_j_count(nodes);let state=drv_zeros(120);
    store64(state,n);store64(state+8,ambient);store64(state+16,cad_f64_neg(cad_f64_one()));
    let k=24;
    while k<112 {
        let bytes=n*8;if k<48 {bytes=bytes*n;}
        store64(state+k,drv_zeros(bytes));k=k+8;
    }
    let g=load64(state+24);let p=drv_first(nodes);let i=0;
    while p {
        let id=drv_name(out,p,"id");
        if drv_thermal_id(spec,id)!=i {drv_invalid(out,"id","Duplicate thermal node");return 0;}
        let c=drv_node_capacity(out,p);let leak=drv_ambient_link(out,p);
        let init=drv_opt(out,p,"initialC",ambient);let max=drv_num(out,p,"maxC");
        if !drv_ready(out) {return 0;}
        if f64_lt(cad_f64_min(max,cad_f64_min(ambient,init)),cad_f64_frac(-27315,100)) {
            drv_invalid(out,"initialC","Temperature below absolute zero");return 0;
        }
        store64(g+8*(n*i+i),leak);store64(load64(state+64)+i*8,c);
        store64(load64(state+72)+i*8,leak);store64(load64(state+80)+i*8,init);
        store64(load64(state+88)+i*8,init);store64(load64(state+96)+i*8,max);
        p=drv_next(p);i=i+1;
    }
    p=drv_first(links);
    while p {
        let a=drv_thermal_id(spec,j_string(p,"a"));let b=drv_thermal_id(spec,j_string(p,"b"));
        let w=drv_solid_link(out,p);
        if !drv_ready(out) {return 0;}
        if a<0 || b<0 || a==b {drv_invalid(out,"links","Expected two distinct known node IDs");return 0;}
        drv_acc(g+8*(a*n+a),w);drv_acc(g+8*(b*n+b),w);
        drv_acc(g+8*(a*n+b),cad_f64_neg(w));drv_acc(g+8*(b*n+a),cad_f64_neg(w));
        p=drv_next(p);
    }
    return state;
}
// A transient can store heat in an isolated component. A steady state
// needs an independent reference to ambient in every connected component.
// Check the graph explicitly before relying on floating-point pivots.
fn drv_has_sink(s) {
    let n=load64(s);let g=load64(s+24);let reach=drv_zeros(n*8);let i=0;
    while i<n {
        if f64_gt(load64(load64(s+72)+8*i),0) {store64(reach+8*i,1);}
        i=i+1;
    }
    let updated=1;
    while updated {
        updated=0;i=0;
        while i<n {
            if !load64(reach+8*i) {
                let j=0;
                while j<n {
                    if load64(reach+8*j) && f64_lt(load64(g+8*(n*i+j)),0) {
                        store64(reach+8*i,1);updated=1;j=n;
                    }
                    j=j+1;
                }
            }
            i=i+1;
        }
    }
    i=0;while i<n {if !load64(reach+8*i) {return 0;}i=i+1;}
    return 1;
}
fn drv_thermal_step(s,dt) {
    let n=load64(s);let g=load64(s+24);let inv=load64(s+32);let mat=load64(s+40);
    let rhs=load64(s+48);let x=load64(s+56);let i=0;let t=load64(s+80);
    if !f64_eq(dt,load64(s+16)) {
        cad_la_copy(mat,g,n*n);
        if f64_gt(dt,0) {
            while i<n {drv_acc(mat+8*(i*n+i),f64_div(load64(load64(s+64)+i*8),dt));i=i+1;}
        }
        // Factor only when the interval changes. Inverse is symmetric.
        i=0;
        while i<n {
            cad_la_zero(rhs,n);store64(rhs+i*8,cad_f64_one());
            if !cad_la_cholesky_solve(mat,rhs,inv+i*n*8,n) {return 0;}
            i=i+1;
        }
        store64(s+16,dt);
    }
    i=0;
    while i<n {
        let power=f64_add(load64(load64(s+104)+8*i),f64_mul(load64(s+8),load64(load64(s+72)+8*i)));
        if f64_gt(dt,0) {power=f64_add(power,f64_div(f64_mul(load64(t+i*8),load64(load64(s+64)+i*8)),dt));}
        store64(rhs+8*i,power);i=i+1;
    }
    cad_la_matvec(inv,rhs,x,n,n);
    i=0;
    while i<n {
        let u=load64(x+8*i);if !f64_is_finite(u) {return 0;}
        let peak=load64(s+88)+8*i;
        store64(peak,cad_f64_max(load64(peak),u));store64(t+i*8,u);i=i+1;
    }
    drv_acc(s+112,dt);return 1;
}
fn drv_thermal_report(out,s,spec) {
    let result=j_array();j_add(out,"temperatures",result);
    let i=0;let p=drv_first(j_get(spec,"nodes"));
    while p {
        let row=j_object();let id=j_string(p,"id");cg_j_text(row,"id",id);
        drv_put(row,"capacityJPerK",load64(load64(s+64)+8*i));drv_put(row,"ambientWPerK",load64(load64(s+72)+8*i));
        let max=load64(load64(s+96)+i*8);let peak=load64(load64(s+88)+i*8);
        drv_put(row,"peakC",peak);drv_put(row,"endC",load64(load64(s+80)+i*8));
        drv_put(row,"marginK",f64_sub(max,peak));drv_limit(out,m_cat(id,".maxC"),peak,max);
        j_add(result,0,row);i=i+1;p=drv_next(p);
    }
    drv_put(out,"durationS",load64(s+112));return out;
}
fn drv_intervals(dt,limit) {
    let ratio=f64_div(dt,limit);
    if !f64_is_finite(ratio) || f64_gt(ratio,drv_i(100000)) {return 0;}
    let count=f64_to_i64_trunc(ratio);if f64_lt(drv_i(count),ratio) {count=count+1;}
    return count;
}
fn cad_thermal_network(spec) {
    let out=drv_report("thermal_network","Lumped heat capacities and conductances, backward Euler");
    let s=drv_thermal_init(out,spec);
    if !s {return out;}
    let n=load64(s);let steady=j_get(spec,"steadyW");let steps=0;let limit=0;
    if steady {
        if j_get(spec,"steps") {return drv_invalid(out,"steps","Choose transient steps or steadyW");}
        steps=drv_items(out,spec,"steadyW",n,n);
    }else {
        let list=drv_items(out,spec,"steps",1,8192);steps=drv_first(list);
        limit=drv_pos(out,spec,"maxStepS");
    }
    if !drv_ready(out) {return out;}
    if steady && !drv_has_sink(s) {return drv_unknown(out,"links","Steady analysis needs a sink for every connected component");}
    if !steady && n>8 && cg_j_count(j_get(spec,"steps"))>128 {return drv_invalid(out,"steps","Larger networks accept up to 128 heat intervals");}
    let total=0;let joules=0;
    while steps {
        let dt=0;let cycles=1;let loads=steps;
        if !steady {
            let time=drv_pos(out,steps,"durationS");
            loads=drv_items(out,steps,"watts",n,n);
            if !drv_ready(out) {return out;}
            cycles=drv_intervals(time,limit);
            if !cycles || (cycles+total)*n*n>2000000 {
                return drv_invalid(out,"durationS","Thermal work budget exceeded");
            }
            dt=drv_ratio(time,cycles);
        }
        let p=drv_first(loads);let i=0;
        while p {
            let power=drv_check_num(out,p,"watts");
            if !drv_ready(out) {return out;}
            if f64_lt(power,0) {return drv_invalid(out,"watts","Heat sources must be non-negative");}
            store64(load64(s+104)+i*8,power);
            joules=f64_add(joules,f64_mul(power,drv_scale(dt,cycles)));
            p=drv_next(p);i=i+1;
        }
        while cycles>0 {
            if !drv_thermal_step(s,dt) {return drv_unknown(out,"thermal","Singular network or failed solve. Check paths to ambient");}
            total=total+1;cycles=cycles-1;
        }
        if steady {steps=0;}else {steps=drv_next(steps);}
    }
    if !steady {drv_put(out,"heatJ",joules);cg_j_int(out,"substeps",total);}
    else {cg_j_text(out,"mode","steady");}
    return drv_thermal_report(out,s,spec);
}
