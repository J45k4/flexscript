import "base.flex";

// Exact signed cell keys. Open addressing resolves hash aliases, and a
// generation stamp avoids clearing storage proportional to reserved capacity.
fn part_hash(x,y,z) {
    let v=(x*73856093)^(y*19349663)^(z*83492791);
    return v^(v>>17);
}
fn part_bucket(w,x,y,z,band,create) {
    let mask=load64(w+88); let k=(part_hash(x,y,z)^(band*2654435761))&mask;
    let epoch=load64(w+144); let probes=0;
    while probes<256 {
        let c=load64(w+80)+k*48;
        if load64(c+32)!=epoch {
            if !create { return 0; }
            part_vec(c,x,y,z); store64(c+24,0); store64(c+32,epoch); store64(c+40,band);
            let n=load64(w+104);
            store64(load64(w+96)+n*8,c); store64(w+104,n+1);
            return c;
        }
        if load64(c+40)==band && load64(c)==x && load64(c+8)==y && load64(c+16)==z { return c; }
        k=(k+1)&mask; probes=probes+1;
    }
    // A lookup after 256 non-matches is still an exact miss. Insertion
    // would already have failed if this key needed a longer probe chain.
    if create { return part_fail(w,3); }
    return 0;
}
fn part_pairs(w) { return load64(w+120); }
fn part_pair(w,i) {
    if i<0 || i>=part_pairs(w) { return 0; }
    return load64(w+112)+i*16;
}
fn part_candidates(w) { return load64(w+128); }
fn part_search_budget(w,n) {
    if n<=0 { return 0; }
    store64(w+136,n); return w;
}
// Group radii by powers of two relative to the largest. Subtracting the
// positive, normal binary64 words gives the exponent difference, borrowing
// one when their fractional parts cross a power-of-two boundary. The last
// band also accepts any smaller samples. Cell boundaries remain aligned.
fn part_grid_insert(w,p,inv,maxRadius) {
    let band=(maxRadius-part_radius(p))>>52;
    if band>31 { band=31; }
    inv=inv+(band<<52);
    store64(w+392,load64(w+392)|(1<<band));
    let x=f64_mul(load64(p),inv); let y=f64_mul(load64(p+8),inv); let z=f64_mul(load64(p+16),inv);
    // Keep unit cell displacements representable before integer conversion.
    if f64_magnitude(x)>=0x4310000000000000 || f64_magnitude(y)>=0x4310000000000000 ||
       f64_magnitude(z)>=0x4310000000000000 { return part_fail(w,4); }
    let c=part_bucket(w,part_floor(x),part_floor(y),part_floor(z),band,1);
    if !c { return 0; }
    store64(p+200,load64(c+24)); store64(c+24,p); return 1;
}
fn part_pair_test(w,a,b,liquid) {
    let checks=part_candidates(w);
    if checks>=load64(w+136) { return part_fail(w,2); }
    store64(w+128,checks+1);
    if !liquid && ((part_kind(a)==2 && part_kind(b)==2) || (!load64(a+80) && !load64(b+80))) { return 1; }
    let size=f64_add(part_radius(a),part_radius(b));
    if liquid { size=part_twice(size); }
    if part_dist2(a,b)>part_sq(size) { return 1; }
    let n=part_pairs(w);
    if n>=load64(w+8) { return part_fail(w,1); }
    let p=load64(w+112)+n*16;
    store64(p,a); store64(p+8,b); store64(w+120,n+1);
    if n>=load64(w+384) { store64(w+384,n+1); }
    return 1;
}
fn part_cell_cross(w,c,other,liquid) {
    let a=load64(c+24);
    while a {
        let b=load64(other+24);
        if other==c { b=load64(a+200); }
        while b {
            if !part_pair_test(w,a,b,liquid) { return 0; }
            b=load64(b+200);
        }
        a=load64(a+200);
    }
    return 1;
}
// Each cell visits itself and its 13 forward neighbours at the same
// resolution. A finer cell also queries all 27 neighbours in each occupied
// coarser band. Arithmetic shift floors negative aligned cell coordinates.
fn part_cell_pairs(w,c,liquid) {
    let band=load64(c+40); let level=band;
    while level>=0 {
        if load64(w+392)&(1<<level) {
            let shift=band-level;
            let x=load64(c)>>shift; let y=load64(c+8)>>shift; let z=load64(c+16)>>shift;
            let k=0;
            if !shift { k=13; }
            while k<27 {
                let other=c;
                if shift || k!=13 { other=part_bucket(w,x+k%3-1,y+(k/3)%3-1,z+k/9-1,level,0); }
                if other && !part_cell_cross(w,c,other,liquid) { return 0; }
                k=k+1;
            }
        }
        level=level-1;
    }
    return 1;
}
// Mode 0 gathers sphere contacts. Mode 1 gathers liquid kernel neighbours.
// Both return the pair count, or -1 on a budget or coordinate fault.
fn part_neighbors(w,liquid) {
    if part_fault(w) || (liquid!=0 && liquid!=1) { return -1; }
    store64(w+104,0); store64(w+120,0); store64(w+128,0); store64(w+392,0);
    store64(w+144,load64(w+144)+1);
    let r=0; let i=0;
    while i<part_count(w) {
        let p=part_at(w,i);
        if (!liquid || part_kind(p)==2) && part_radius(p)>r { r=part_radius(p); }
        i=i+1;
    }
    if !r { return 0; }
    // A little slack at cell faces also covers exactly tangent particles.
    let width=f64_mul(part_twice(r),0x3ff0000000000010);
    if liquid { width=part_twice(width); }
    let inv=f64_div(part_one(),width);
    if !part_positive(inv) { part_fail(w,4); return -1; }
    store64(w+152,width);
    i=0;
    while i<part_count(w) {
        let p=part_at(w,i);
        if (!liquid || part_kind(p)==2) && !part_grid_insert(w,p,inv,r) { return -1; }
        i=i+1;
    }
    i=0;
    while i<load64(w+104) {
        if !part_cell_pairs(w,load64(load64(w+96)+i*8),liquid) { return -1; }
        i=i+1;
    }
    return part_pairs(w);
}
