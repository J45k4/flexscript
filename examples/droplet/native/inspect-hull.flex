// Export the lattice edges and the first tick each edge fails for inspection.
// Indices refer to the same nodes as hull.bin. A negative time means intact.
fn hull_edges(w) {
    let n=load64(w+24);let edges=alloc(n*24);
    let i=0;
    while i<n {
        let b=load64(w+16)+i*64;let e=edges+i*24;
        store64(e,(load64(b)-load64(w))/128);
        store64(e+8,(load64(b+8)-load64(w))/128);
        store64(e+16,-1);i=i+1;
    }
    return edges;
}
fn hull_failures(w,edges,tick) {
    let i=0;
    while i<load64(w+24) {
        let e=edges+i*24;
        if load64(e+16)<0 && load64(load64(w+16)+i*64+40)>=1000 {store64(e+16,tick*5);}
        i=i+1;
    }
    return 0;
}
