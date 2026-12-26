// A surface exchanges heat with a source and its surroundings. One unit
// of capacity is 1000, so a dose of 350 chills a normal body by 35%.
// State is portable between native and Wasm: cold, liquid film and a short
// insulation time in steps. Only changes in phase release water or vapour.
fn thermal_min(a,b) {if a<b {return a;}return b;}
fn thermal_max(a,b) {if a>b {return a;}return b;}
fn thermal_unit(q) {return thermal_max(0,thermal_min(q,1000));}
fn thermal_cold(q) {return q&1023;}
fn thermal_water(q) {return (q>>10)&1023;}
fn thermal_hold(q) {return q>>20;}
fn thermal_state(ice,water,hold) {
    return thermal_unit(ice)|(thermal_unit(water)<<10)|(thermal_max(0,thermal_min(hold,255))<<20);
}
// Positive energy melts the surface first. Excess heat evaporates the
// resulting film. A cold source can freeze that film again. The supply
// of condensate for a fresh deposit is part of the cold source.
fn thermal_exchange(q,energy,capacity,hold) {
    if capacity<=0 || !energy {return q;}
    let ice=thermal_cold(q);let water=thermal_water(q);
    let dose=energy*1000/capacity;
    if !dose {return q;}
    if dose<0 {
        let added=thermal_min(1000-ice,-dose);
        return thermal_state(ice+added,water-added,hold);
    }
    let melted=thermal_min(ice,dose);
    return thermal_state(ice-melted,water+melted-(dose-melted)/2,0);
}
fn thermal_vapor(before,after) {
    return thermal_max(0,thermal_cold(before)+thermal_water(before)-thermal_cold(after)-thermal_water(after));
}
// Feed ambient loss once per fixed update. External heat bypasses the
// short delay after a cold impact. Liquid slowly drains even at rest.
fn thermal_relax(q,loss,external,drain) {
    if !q {return 0;}
    let ice=thermal_cold(q);let water=thermal_max(0,thermal_water(q)-drain);
    let hold=thermal_max(0,thermal_hold(q)-1);
    if !ice {hold=0;}
    if hold && external<=0 {return thermal_state(ice,water,hold);}
    let melt=thermal_min(ice,thermal_max(0,loss));
    if hold {melt=0;}
    let ambient=thermal_state(ice-melt,water+melt,0);
    if external<=0 {return ambient;}
    return thermal_exchange(ambient,external,1000,0);
}
// Smooth acceleration towards a commanded speed. Previous velocity
// survives a lost input, but goes to zero on dry ground immediately.
fn thermal_glide(previous,command,ice) {
    let drag=thermal_min(960,thermal_unit(ice)*11/10);
    return (command*(1000-drag)+previous*drag)/1000;
}
fn thermal_brittle(amount,ice,sensitivity) {
    return amount+amount*thermal_max(0,thermal_unit(ice)-300)*sensitivity/700000;
}

// Sparse iteration over a fixed set of thermal sites. Each site stores
// its state and a caller-defined tag (e.g. the impact point and material).
// List order is deterministic for the same sequence of edits. Read the
// swapped-in key after erasing an entry while stepping the list.
fn thermal_layer(capacity) {
    if capacity<1 || capacity>4194304 {return 0;}
    let t=alloc(16+capacity*32);if t<=0 {return 0;}
    store64(t,capacity);store64(t+8,0);
    let i=0;
    while i<capacity {store64(t+16+i*24,0);i=i+1;}
    return t;
}
fn thermal_count(t) {if !t {return 0;}return load64(t+8);}
fn thermal_entries(t) {return t+16+load64(t)*24;}
fn thermal_key(t,i) {return load64(thermal_entries(t)+8*i);}
fn thermal_site(t,key) {
    if !t || key<0 || key>=load64(t) {return 0;}
    return t+16+key*24;
}
fn thermal_read(t,key) {
    let p=thermal_site(t,key);if !p {return 0;}
    return load64(p);
}
fn thermal_tag(t,key) {
    let p=thermal_site(t,key);if !p || !load64(p) {return 0;}
    return load64(p+8);
}
fn thermal_write(t,key,q,tag) {
    let p=thermal_site(t,key);if !p {return 0;}
    let a=thermal_entries(t);let n=thermal_count(t);
    if !load64(p) && q {
        store64(a+n*8,key);store64(p+16,n);store64(t+8,n+1);
    }else if load64(p) && !q {
        let other=load64(a+(n-1)*8);let i=load64(p+16);
        store64(a+i*8,other);store64(thermal_site(t,other)+16,i);store64(t+8,n-1);
    }
    store64(p,q);store64(p+8,tag);return 1;
}
fn thermal_clear(t) {
    let n=thermal_count(t);
    while n {n=n-1;store64(thermal_site(t,thermal_key(t,n)),0);}
    if t {store64(t+8,0);}
}
