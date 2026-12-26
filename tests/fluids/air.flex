import "../../libs/physics/fluids/atlas.flex";
import "../../scripts/lib/host.flex";
fn metric(label,v) {h_print(1,h_cat3(label,h_int(v),"\n"));}
fn totals(s) {
    let n=0;let i=0;
    while i<air_count(s) {n=n+air_gas(air_active(s,i));i=i+1;}
    return n;
}
fn divergence(s) {
    let i=0;let n=0;
    while i<air_count(s) {n=n+gas_abs(air_divergence(s,air_active(s,i)));i=i+1;}
    return n;
}
fn advect() {
    let s=air_new(9,8,7,0);
    h_assert(!air_new(1,0,9,0) && !air_at(s,-1,0,0) && !air_at(s,0,8,0),"bounds");
    let c=air_at(s,4,3,2);
    h_assert(!air_open(c,-1,255,255) && !air_open(c,255,256,255) && load8(c+2)==255,"invalid aperture");
    air_feed(s,c,3000,70,900);air_push(s,c,1500,0,0);
    air_neighbours(s);
    let initial=totals(s);let d=divergence(s);
    air_project(s,6);
    h_assert(divergence(s)<d/2,"projection did not suppress divergence");
    air_transport(s);
    h_assert(totals(s)==initial,"sealed transport lost gas");
    h_assert(gas_smoke(air_gas(c+32))>200 && gas_smoke(air_gas(c+32))>gas_smoke(air_gas(c-32)),"directed transport");
    air_splat(s,4000,3000,2000,3100,0,0,0,26000);
    air_neighbours(s);air_transport(s);
    h_assert(totals(s)==initial,"strong blast overdrew a donor");
    let i=0;while i<air_count(s) {
        let q=air_gas(air_active(s,i));
        h_assert(gas_smoke(q)<=3000 && gas_energy(q)<=70 && gas_fuel(q)<=900,"lane overflow");i=i+1;
    }
}
// Measure an existing plume, not the instantaneous velocity or any gas
// emitted by the blast. The pulse must survive the pressure projection.
fn smoke_drift(x) {
    let s=air_new(21,12,17,0);
    air_feed(s,air_at(s,10,3,8),4000,3000,600);
    air_step(s);air_step(s);
    if x {air_splat(s,x,3000,8000,4100,0,0,0,23000);}
    let i=0;let balance=0;
    while i<air_count(s) {balance=balance+air_expansion(air_active(s,i));i=i+1;}
    h_assert(!balance,"expansion unbalanced in a sealed room");
    air_step(s);air_step(s);air_step(s);
    let mass=0;let moment=0;i=0;
    while i<air_count(s) {
        let c=air_active(s,i);let q=gas_smoke(air_gas(c));
        h_assert(!air_expansion(c),"transient pressure outlived the pulse");
        moment=moment+q*(air_index(s,c)%23-11);mass=mass+q;i=i+1;
    }
    h_assert(mass>2500,"lost plume during blast");
    return moment*1000/mass;
}
fn chamber(s,open) {
    air_clear(s,0);
    let z=0;
    while z<9 {
        let x=0;
        while x<9 {
            air_open(air_at(s,x,4,z),0,0,0);
            x=x+1;
        }
        z=z+1;
    }
    let hole=air_at(s,4,4,4);
    let i=0;let origin=air_at(s,4,0,4);
    while i<26 {
        if i==12 && open {air_open(hole,0,open,0);}
        air_feed(s,origin,1050,2750,400);air_step(s);
        i=i+1;
    }
    let top=0;let ceiling=0;i=0;
    while i<air_count(s) {
        let c=air_active(s,i);
        let y=(c-s-64)/air_dy(s)-1;
        if y>=5 {top=top+gas_smoke(air_gas(c));}
        if y==3 {ceiling=ceiling+gas_smoke(air_gas(c));}
        i=i+1;
    }
    metric("smoke under the ceiling: ",ceiling);metric("smoke upstairs: ",top);
    if !open {h_assert(ceiling>400 && !top,"closed ceiling leaked or hot gas did not rise");}
    return top;
}
fn atlas_checks() {
    let s=air_new(100,18,100,0);let a=air_atlas();
    h_assert(!air_atlas_bounds(s,a),"empty atmosphere allocated a dispatch");
    let c=air_at(s,0,0,0);air_feed(s,c,2048,2048,384);air_push(s,c,2048,0,-1024);
    h_assert(air_atlas_bounds(s,a)==4 && air_atlas_pack(s,a,128),"small plume");
    let p=a+64;let v=p+20*load64(a+24);
    h_assert(load8(p)==64 && load8(p+1)==32 && load8(p+2)==32 && load8(p+3)==255,"temporal gas blend");
    h_assert(load8(v)==160 && load8(v+1)==128 && load8(v+2)==112 && load8(v+3)==7,"centred velocity");
    air_open(c,0,0,127);air_atlas_pack(s,a,256);
    h_assert(load8(p+3)==127 && load8(v+3)==4,"directional aperture");
    air_feed(s,air_at(s,99,17,99),160,320,60);
    h_assert(air_atlas_bounds(s,a)==1 && air_atlas_pack(s,a,256),"wide plume");
    h_assert(air_atlas_width(a)<=1024 && air_atlas_height(a)<=512 &&
        air_fine_width(a)<=1024 && air_fine_height(a)<=1024,"atlas bounds");
    let last=a+64+4*((3*100+99)*1000+299);
    h_assert(load8(last)==10 && load8(last+1)==10 && load8(last+2)==10,"last slice");
    h_assert(!load64(last+4),"unused slice retained previous data");
}
fn main() {
    atlas_checks();
    advect();
    let left=smoke_drift(12000);let right=smoke_drift(8000);
    h_assert(gas_abs(smoke_drift(0))<30 && left< -260 && right>260 && gas_abs(left+right)<40,
        "a blast must move smoke away from either side");
    let s=air_new(9,9,9,0);chamber(s,0);
    let slot=chamber(s,88);let full=chamber(s,255);
    h_assert(slot>0 && full>slot,"permeability did not control flow");
    h_assert(chamber(s,255)==full,"reset retained old gas");
    air_clear(s,0);air_open(air_at(s,3,4,3),0,0,0);
    h_assert(!air_splat(s,-501,3000,3000,2000,400,0,0,0) && !air_count(s),"blast outside grid");
    air_splat(s,3000,3000,3000,3400,2000,3400,300,14000);
    h_assert(!air_gas(air_at(s,3,5,3)) && !air_gas(air_at(s,3,4,3)),"impulse crossed wall");
    let i=0;while i<240 && air_count(s) {air_step(s);i=i+1;}
    h_assert(!air_count(s),"empty room did not sleep");
    let c=air_at(s,4,4,4);
    air_feed(s,c,0,1200,580);air_react(s);
    let q=air_gas(c);
    h_assert(gas_energy(q)>1200 && gas_smoke(q)>0 && gas_fuel(q)<580,"ignited fuel");
    air_feed(s,c,0,-3000,-3000);air_react(s);
    h_assert(!gas_energy(air_gas(c)) && !gas_fuel(air_gas(c)),"extinguished fuel");
    air_clear(s,0);air_open(c,0,0,0);
    air_feed(s,c+32,1000,3800,0);
    air_breach(s,c,180,0,0);
    h_assert(gas_u(air_flow(c))< -1600 && gas_u(air_flow(c-32))< -1600,"breach draft direction");
    air_step(s);air_step(s);
    h_assert(gas_smoke(air_gas(c-32))>0,"smoke crossed pressure opening");
    air_clear(s,1);c=air_at(s,3,8,2);
    air_feed(s,c,1000,2000,0);air_push(s,c,0,1000,0);
    air_transport(s);h_assert(gas_smoke(air_gas(c))<900,"upper vent trapped outgoing gas");
    h_print(1,"Room air tests passed.\n");return 0;
}
