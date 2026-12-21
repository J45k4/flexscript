// Fixed-step operator splitting between the FEM and a live GPU gas grid.
// The host only reads back cell probes. Positions are signed Q16 metres.
// Both solvers and their lifetimes belong to the caller. A ruptured element
// vents a finite reservoir at its tear, then detached fragments exchange
// heat and experience drag in the evolving flow.
import "continuum/solver.flex";
import "fluids/gas.flex";

fn coupled_new(w,g,x,y,z,width) {
    if !w || !g || width<1024 || width>65536*1024 || !fem_prepare(w) {return 0;}
    let n=fem_element_count(w);
    if n<1 || n>gas_size(g)*gas_size(g)*gas_size(g) {return 0;}
    let bytes=192+96*n;let b=alloc(bytes);if b<=0 {return 0;}
    store64(b,w);store64(b+8,g);store64(b+16,x);store64(b+24,y);store64(b+32,z);store64(b+40,width);
    store64(b+48,n);store64(b+56,bytes);store64(b+64,b+192);
    store64(b+72,b+192+40*n);store64(b+80,b+192+48*n);
    store64(b+136,4096);store64(b+144,4096);
    return b;
}
fn coupled_close(b) {if !b {return 0;}return syscall(11,b,load64(b+56),0,0,0,0);}
fn coupled_clock(b) {return load64(b+88);}
fn coupled_ruptures(b) {return load64(b+96);}
fn coupled_first(b) {return load64(b+104);}
fn coupled_heat_j(b) {return load64(b+112);}
fn coupled_glow(b) {return load64(b+120);}
fn coupled_events(b) {return load64(b+64);}
fn coupled_rates(b,charge,feedback) {
    if !b || charge<0 || charge>16384 || feedback<0 || feedback>16384 {return 0;}
    store64(b+136,charge);store64(b+144,feedback);return 1;
}
fn coupled_coordinate(b,e,k) {
    let v=0;
    if fem_state(e) {v=load64(fem_fragment(e)+k);}
    else {
        let i=0;
        while i<fem_arity(e) {v=f64_add(v,load64(load64(e+i*8)+k));i=i+1;}
        v=f64_div(v,fem_i(i));
    }
    let position=f64_to_i64_nearest(f64_mul(v,fem_i(65536)));
    return ((position-load64(b+16+k))*4096)/load64(b+40);
}
fn coupled_inside(x,y,z) {return x>=0 && x<4096 && y>=0 && y<4096 && z>=0 && z<4096;}
// Optional pressurised backing chamber. Point source XYZ in Q16 metres,
// nominal pressure integral in Pa s, finite total impulse in N s. Opening
// more area depletes the store. The casing takes the opposing reaction.
fn coupled_chamber(b,x,y,z,pressure,capacity) {
    if !b || pressure<0 || capacity<0 || pressure>10000000 || capacity>10000000 {return 0;}
    store64(b+152,fem_ratio(x,65536));store64(b+160,fem_ratio(y,65536));store64(b+168,fem_ratio(z,65536));
    store64(b+176,fem_i(pressure));store64(b+184,fem_i(capacity));return 1;
}
fn coupled_burst(b,e) {
    if !load64(b+184) || !fem_remaining(e) || fem_arity(e)!=3 {return 0;}
    let body=fem_fragment(e);let normal=load64(load64(b)+104);
    fem_diff(normal,body,b+152);
    if !fem_unit(normal) {return 0;}
    let area=f64_div(fem_volume(e),load64(e+56));
    let impulse=fem_min(load64(b+184),f64_mul(load64(b+176),area));
    fem_axpy(body+24,f64_div(impulse,fem_remaining(e)),normal);
    store64(b+184,f64_sub(load64(b+184),impulse));return 1;
}
fn coupled_release(b,i,event,ms) {
    let age=coupled_clock(b)-load64(event);
    if age>=820 || !load64(b+136) {return 1;}
    let x=load64(event+8);let y=load64(event+16);let z=load64(event+24);
    if !coupled_inside(x,y,z) {return 1;}
    let seed=(i*7517+23563)&4095;
    let rate=(820-age)*load64(b+136)/820;
    let r=gas_max(6500/gas_size(load64(b+8)),164+seed/36);
    let strength=0;
    // The first impulse carries hot gas out of the breach. A subset of
    // apertures continue venting until their local charge runs out.
    if !age {strength=rate;}else if seed<550 {strength=rate*ms/100;}else {return 1;}
    if !strength {return 1;}
    let source=gas_velocity(1730*strength>>12,2360*strength>>12,1240*strength>>12);
    let kick=gas_velocity(((seed-2048)*5*strength)>>12,(((((seed*79)&4095)-1200)*4)*strength)>>12,
        ((8300+seed*3)*strength)>>12);
    return !gas_inject(load64(b+8),x,y,z,r,source,kick,1);
}
fn coupled_probe(b,ms) {
    let n=load64(b+48);let g=load64(b+8);let size=gas_size(g);
    let count=0;let i=0;
    while i<n {
        let e=fem_element(load64(b),i);let event=coupled_events(b)+40*i;
        let x=coupled_coordinate(b,e,0);let y=coupled_coordinate(b,e,8);let z=coupled_coordinate(b,e,16);
        if fem_state(e) && !load64(event) {
            store64(event,coupled_clock(b));store64(event+8,x);store64(event+16,y);store64(event+24,z);
            store64(b+96,coupled_ruptures(b)+1);
            coupled_burst(b,e);
            if !coupled_first(b) {store64(b+104,coupled_clock(b));}
        }
        if load64(event) && !coupled_release(b,i,event,ms) {return -1;}
        store64(event+32,-1);
        if fem_state(e)<3 && coupled_inside(x,y,z) {
            let at=gas_xyz(x*size>>12,y*size>>12,z*size>>12);
            store64(load64(b+72)+count*8,at);store64(event+32,count);count=count+1;
        }
        i=i+1;
    }
    return count;
}
fn coupled_drag(body,component,velocity,width,k) {
    let p=body+24+component;
    let relative=f64_sub(fem_ratio(velocity*width,4294967296),load64(p));
    fem_acc(p,f64_mul(relative,fem_ratio(k,65536)));return 0;
}
fn coupled_feedback(b,ms) {
    let w=load64(b);let i=0;let light=0;let feedback=load64(b+144);
    while i<load64(b+48) {
        let index=load64(coupled_events(b)+i*40+32);
        if index>=0 {
            let sample=load64(b+80)+index*48;
            let heat=gas_temperature(load64(sample));let smoke=gas_smoke(load64(sample));
            let e=fem_element(w,i);
            light=light+gas_min(16384,heat);
            if feedback && heat>0 {
                let t=293+gas_min(4500,heat/2);
                let delta=t-f64_to_i64_nearest(fem_temperature(e));
                // Effective contact conductance of this element. Only the
                // hot phase heats the shell. Ambient cooling lives in FEM.
                let joules=gas_max(0,delta)*ms*feedback/16384;
                if joules {
                    if !fem_heat(w,e,fem_i(joules)) {return 0;}
                    store64(b+112,coupled_heat_j(b)+joules);
                }
                if fem_state(e)>0 && fem_state(e)<3 {
                    let u=load64(sample+8);let width=load64(b+40);
                    let k=gas_min(8192,(gas_min(smoke,8192)*ms*feedback)>>16);
                    let body=fem_fragment(e);
                    coupled_drag(body,0,gas_u(u),width,k);
                    coupled_drag(body,8,gas_v(u),width,k);
                    coupled_drag(body,16,gas_w(u),width,k);
                }
            }
        }
        i=i+1;
    }
    store64(b+120,(3*coupled_glow(b)+light)/4);return 1;
}
// Call after stepping the FEM world by ms. The grid can stay dormant
// before first breach when there is no ambient gas to simulate.
fn coupled_exchange(b,ms,dormant) {
    if !b || ms<1 || ms>100 || fem_element_count(load64(b))!=load64(b+48) {return 0;}
    store64(b+88,coupled_clock(b)+ms);
    let g=load64(b+8);let w=load64(b);
    if dormant && !fem_breaks(w) && !fem_melts(w) {return 1;}
    let count=coupled_probe(b,ms);
    if count<0 || gas_step(g,ms) || gas_probe_many(g,load64(b+72),count,load64(b+80)) {return 0;}
    return coupled_feedback(b,ms);
}
