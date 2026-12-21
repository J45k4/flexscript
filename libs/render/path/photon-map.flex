import "host.flex";
// Device photon paths, deterministic host indexing, device density estimate.
// The host only visits compact hit records. The GPU and CPU never update a
// common linked list concurrently, so a frame is reproducible across runs.
fn path_photon_bucket(p,shift,mask) {
    let x=load64(p+16)>>shift;let y=load64(p+24)>>shift;let z=load64(p+32)>>shift;
    return ((x*73856093)^(y*19349663)^(z*83492791)^(load64(p+56)*376783))&mask;
}
fn path_photon_index(table,slots,n,radius,norm) {
    let shift=0;while (1<<shift)<radius*2 {shift=shift+1;}
    sc_v(table,slots-1,shift,radius);store64(table+24,norm);
    let at=40+slots*8;let i=0;let kept=0;
    while i<n {
        let p=table+at+i*64;
        if load64(p+8) {
            let key=path_photon_bucket(p,shift,slots-1);
            let h=table+40+8*key;
            let out=table+at+kept*64;
            if p!=out {sc_words(out+8,p+8,56);}
            store64(out,load64(h));store64(h,out-table);kept=kept+1;
        }
        i=i+1;
    }
    store64(table+32,kept);return at+kept*64;
}
fn path_photons(c,w) {
    store64(c+608,0);store64(c+616,0);
    let n=load64(w+856);if !n {return 1;}
    let slots=2;while slots<n*2 {slots=slots*2;}
    let bytes=40+slots*8+n*64;let host=alloc(bytes);h_assert(host>0,"photon map allocation");
    let l=load64(w+576)+load64(w+872)*80;
    let range=load64(w+840);let radius=load64(w+848);let angle=65536;
    // The projected area or subtended solid angle is measured in units
    // of pi, cancelling the pi in the normalized parabolic footprint.
    let area=range*range;
    if load64(l) {
        let d=sc_length(load64(l+8)-load64(w+816),load64(l+16)-load64(w+824),load64(l+24)-load64(w+832));
        angle= -65536;
        if d>range {
            let k=range*65536/d;
            angle=f64_to_i64_nearest(f64_sqrt(f64_from_i64(4294967296-k*k)));
        }
        area=2*(65536-angle)*65536;
    }
    let power=load64(l+40);
    if load64(w+800) {power=power*16;}
    let norm=f64_mul(f64_div(f64_from_i64(area),f64_from_i64(radius*radius)),f64_from_i64(power));
    norm=f64_mul(norm,f64_div(f64_from_i64(8192),f64_from_i64(n)));
    norm=f64_to_i64_nearest(norm);if norm>67108864 {norm=67108864;}
    let ray=film_memory(n*160);let hits=film_memory(n*64);let scratch=film_memory(n*64);
    let a=c+256;
    store64(a+24,0);store64(a+40,angle);store64(a+56,0);
    path_queue(load64(c+568),n,hits,ray,a,0);
    let i=0;let depth=load64(w+864);
    while i<=depth {
        store64(a+32,i);
        path_queue(load64(c+136),n,ray,0,a,0);
        if i && load64(c+560) {path_queue(load64(c+552),n,ray,0,a,0);}
        path_queue_shade(load64(c+160),n,ray,a);
        if i==depth {film_dispatch(load64(c+576),n,ray,hits,a);}
        else {path_queue(load64(c+576),n,ray,hits,a,0);}
        // A mirror event can write the tangent and then escape. Keep
        // that scratch space independent from the valid-deposit flag.
        if i<depth {path_queue(load64(c+192),n,ray,scratch,a,0);}
        i=i+1;
    }
    film_check(hsa_download(host+40+8*slots,hits,n*64));
    film_check(hsa_free(scratch));film_check(hsa_free(hits));film_check(hsa_free(ray));
    let used=path_photon_index(host,slots,n,radius,norm);
    store64(c+616,load64(host+32));
    if load64(c+616) {
        if used>load64(c+600) {
            if load64(c+592) {film_check(hsa_free(load64(c+592)));}
            store64(c+592,film_memory(used));store64(c+600,used);
        }
        film_check(hsa_upload(load64(c+592),host,used));store64(c+608,load64(c+592));
    }
    syscall(11,host,bytes,0,0,0,0);return 1;
}
fn path_photon_hits(c) {return load64(c+616);}
