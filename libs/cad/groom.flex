// CAD guide arrays are ordered from root to tip. The solver is shared with
// runtime clients and lives in the same arena as the cage that follows it.
import "sculpt.flex";
import "../physics/strands.flex";

fn cad_groom(guides) {
    let count=cg_count(guides);let n=cg_count(cg_at(guides,0));
    let bytes=strand_bytes(count,n);
    if !bytes || !cg_charge(count*n) {return cg_fail("Expected 1..1024 guides of 3..32 points");}
    let s=strand_init(m_take(bytes),bytes,count,n);
    let i=0;
    while i<count {
        let line=cg_at(guides,i);
        if cg_count(line)!=n {return cg_fail("Groom guides need equal sample counts");}
        let k=0;
        while k<n {
            let p=cg_at(line,k);
            if !cfm_point_ok(p) || !strand_rest(s,i,k,loop_round(load64(p),1000),
                loop_round(load64(p+8),1000),loop_round(load64(p+16),1000)) {
                return cg_fail("Invalid guide position");
            }
            k=k+1;
        }
        i=i+1;
    }
    if !strand_bind(s) {return cg_fail("A groom needs distinct points at least 10 micrometres apart");}
    return s;
}
fn cad_groom_sphere(g,center,radius_um) {
    if !cfm_point_ok(center) || !strand_sphere(g,loop_round(load64(center),1000),
        loop_round(load64(center+8),1000),loop_round(load64(center+16),1000),radius_um) {
        return cg_fail("Invalid groom collision sphere");
    }
    return 1;
}
fn cad_groom_material(g,recovery,drag) {
    if !strand_material(g,recovery,drag) {return cg_fail("Groom recovery and drag must be 1..1000");}
    return 1;
}
fn cad_groom_step(g,ax,ay,az) {
    if !g || !cg_charge(4*load64(g)*load64(g+8)) || !strand_step(g,ax,ay,az) {
        return cg_fail("Groom needs local acceleration in mm per second squared");
    }
    return 1;
}
fn cad_groom_reset(g) {return strand_reset(g);}
fn cad_groom_guides(g) {if !g {return 0;}return load64(g);}
fn cad_groom_samples(g) {if !g {return 0;}return load64(g+8);}
// Return a copy in CAD nanometres. A saved point remains stable after a
// step, and an editor never needs to mutate the solver's internal storage.
fn cad_groom_point(g,guide,index) {
    let node=strand_particle(g,guide,index);
    if !node {return cg_fail("Invalid groom guide or point");}
    let p=cg_v(load64(node+24)*1000,load64(node+32)*1000,load64(node+40)*1000);
    if !cfm_point_ok(p) {return cg_fail("Guide point outside +/-5000 mm");}
    return p;
}
fn cad_groom_delta(g,guide,t) {
    let d=m_take(24);
    if !strand_sample(d,g,guide,t) {return cg_fail("Invalid groom guide or parameter");}
    return cg_v(load64(d)*1000,load64(d+8)*1000,load64(d+16)*1000);
}
fn cad_groom_binding(c,g) {
    if !cfm_valid(c) || !g {return cg_fail("A groom binding needs a cage and guides");}
    return cg_v(c,g,cg_zero_words(cad_cage_vertices(c)));
}
fn cad_groom_attach(binding,i,guide,t) {
    if !binding || i<0 || i>=cad_cage_vertices(load64(binding)) ||
        guide<0 || guide>=load64(load64(binding+8)) || t<0 || t>1000000 {
        return cg_fail("Expected a valid vertex, guide and root-to-tip parameter");
    }
    store64(load64(binding+16)+8*i,1+guide*1000001+t);
    return 1;
}
fn cad_groom_apply(c,binding) {
    if !cfm_valid(c) || !binding || !cfm_matches(c,load64(binding)) {
        return cg_fail("Groom binding needs its original topology");
    }
    let n=cad_cage_vertices(c);let points=cg_reserve(n);let i=0;
    while i<n && !cg_error {
        let p=cad_cage_point(c,i);
        let id=load64(load64(binding+16)+8*i)-1;
        if id>=0 {
            let delta=cad_groom_delta(load64(binding+8),id/1000001,id%1000001);
            if !delta {return 0;}
            p=cfm_offset(p,delta,1000000);
        }
        cg_push(points,p);i=i+1;
    }
    return cfm_result(c,points);
}
