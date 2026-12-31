import "solid.flex";

// One job per breakable object. Reuse it across resets. The random stream
// and scratch space belong to the job, so prepare calls may interleave.
// capacity, count, target, attempts, measured, error, rng, source volume,
// measured volume, spare polygon, scratch, ready, minimum span, polygon table.
fn destruction_create(capacity){
    if capacity<1 || capacity>256 {return 0;}
    let d=alloc(104+capacity*8);if !d {return 0;}
    gr_zero(d,104);store64(d,capacity);
    let stride=destruction_solid_bytes();let cells=alloc((capacity+1)*stride);
    let scratch=alloc(DS_LIMIT*24+128);
    if !cells || !scratch {return 0;}
    let i=0;
    while i<capacity {store64(d+104+i*8,cells+i*stride);i=i+1;}
    store64(d+72,cells+capacity*stride);store64(d+80,scratch);
    return d;
}
fn destruction_count(d){if !d {return 0;}return load64(d+8);}
fn destruction_target(d){return load64(d+16);}
fn destruction_source_volume6(d){return load64(d+56);}
fn destruction_total_volume6(d){return load64(d+64);}
fn destruction_error(d){return load64(d+40);}
fn destruction_ready(d){return d && load64(d+88);}
fn ds_slot(d,i){return load64(d+104+8*i);}
fn destruction_piece(d,i){
    if !d || i<0 || i>=destruction_count(d) {return 0;}
    return ds_slot(d,i);
}
fn destruction_random(d,range){
    if !d || range<=0 {return 0;}
    let x=load64(d+48);
    x=(x^(x<<13))&4294967295;x=x^(x>>17);
    x=(x^(x<<5))&4294967295;store64(d+48,x);return x%range;
}
fn ds_start(d,target,seed){
    if !d || target<1 || target>load64(d) {return 0;}
    gr_zero(d+8,64);store64(d+88,0);
    store64(d+16,target);store64(d+48,game_max(1,seed&4294967295));
    return ds_slot(d,0);
}
fn ds_source(d,p){
    if !p || ds_solid_error(p) || load64(p)<4 || load64(p+8)<4 {return 0;}
    let volume=ds_volume6(p);if !volume {return 0;}
    // Scale the minimum projected cut width for small props. Keep
    // 50 mm of resolution for the inertia tensor, which uses cm.
    let span=game_max(ds_width(p,0),game_max(ds_width(p,8),ds_width(p,16)));
    store64(d+96,game_clamp(span*200,50000,1100000));
    store64(d+56,volume);store64(d+8,1);return 1;
}
// Clone a caller-owned convex shape. The original can immediately be reused.
fn destruction_begin(d,source,target,seed){
    if !source || !destruction_volume6(source) || ds_solid_error(source) {return 0;}
    let p=ds_start(d,target,seed);if !p {return 0;}
    gr_copy(p,source,destruction_solid_bytes());
    return ds_source(d,p);
}
fn destruction_begin_box(d,hx,hy,hz,target,seed){
    let p=ds_start(d,target,seed);
    if !p || !ds_box(p,0,0,0,hx,hy,hz) {return 0;}
    return ds_source(d,p);
}
// Sweep a convex envelope around Y. Radii are signed words sampled at
// equal heights, starting and ending at zero. Skip recessed trim. A
// seeded rotation avoids imposing the same facet alignment on each job.
fn destruction_begin_profile(d,radii,samples,height,facets,least,most,seed){
    if !d || !radii || samples<3 || samples>DS_LIMIT || height<samples-1 || height>200000 ||
       facets<3 || facets>DS_LIMIT || least<1 || most<least || most>load64(d) {return 0;}
    let lastSample=samples-1;
    if load64(radii) || load64(radii+8*lastSample) {return 0;}
    let p=ds_start(d,least,seed);destruction_solid_reset(p);
    let rings=load64(d+80);let count=0;let j=0;
    while j<=lastSample {
        let r=load64(radii+j*8);
        if r<0 || r>200000 || (!r && j>0 && j<lastSample) {return 0;}
        let keep=0;
        while count>1 && !keep {
            let a=load64(rings+(count-2)*8);let b=load64(rings+(count-1)*8);
            let ra=load64(radii+a*8);let rb=load64(radii+b*8);
            if (rb-ra)*(j-b)>(r-rb)*(b-a) {keep=1;}
            else {count=count-1;}
        }
        store64(rings+count*8,j);count=count+1;j=j+1;
    }
    let sides=game_min(facets,(DS_LIMIT-4)/game_max(1,count-1));if sides<3 {return 0;}
    let offset=destruction_random(d,360000);let last=0;
    j=0;
    while j<count {
        let sample=load64(rings+j*8);let r=load64(radii+sample*8);
        let start=load64(p);let a=0;
        while a<sides {
            let angle=offset+a*360000/sides;
            destruction_vertex(p,r*fixed3_cos(angle)/1000000,sample*height/lastSample,r*fixed3_sin(angle)/1000000);
            if !r {a=sides;}
            a=a+1;
        }
        if j {
            a=0;
            while a<sides {
                let b=(a+1)%sides;let f=destruction_begin_face(p,0);
                if j==1 {destruction_corner(p,f,last);}
                else {destruction_corner(p,f,last+a);destruction_corner(p,f,last+b);}
                if j==count-1 {destruction_corner(p,f,start);}
                else {destruction_corner(p,f,start+b);destruction_corner(p,f,start+a);}
                destruction_end_face(p,f);a=a+1;
            }
        }
        last=start;j=j+1;
    }
    ds_bounds(p);
    store64(d+16,least+destruction_random(d,most-least+1));
    return ds_source(d,p);
}
fn ds_cut_coord(a,b,sa,sb){
    // Identical rounding from either direction on the shared edge.
    let value=load64(a)*sb+load64(b)*sa;
    if value<0 {return (value-(sa+sb)/2)/(sa+sb);}
    return (value+(sa+sb)/2)/(sa+sb);
}
// Each crossed polygon contributes one edge. Follow their actual endpoint
// IDs to close the loop, including nearly collinear edges at the tapered tips.
fn ds_cap(p,cap,n,material){
    let f=destruction_begin_face(p,material);let start=load64(cap);let id=start;let i=0;
    while i<n {
        destruction_corner(p,f,id);
        let k=i;
        while k<n && load64(cap+16*k)!=id && load64(cap+16*k+8)!=id {k=k+1;}
        if k==n {return 0;}
        let a=load64(cap+16*k);let b=load64(cap+16*k+8);
        if a==id {id=b;}else {id=a;}
        gr_copy(cap+16*k,cap+16*i,16);i=i+1;
        if id==start && i<n {return 0;}
    }
    return id==start && destruction_end_face(p,f);
}
fn ds_clip(src,dst,signed,side,material){
    destruction_solid_reset(dst);
    let cap=signed+DS_LIMIT*8;let n=0;let i=0;
    while i<load64(src+8) {
        let face=destruction_face(src,i);let f=destruction_begin_face(dst,load64(face+40));
        let m=load64(face+32);let list=destruction_index(src,load64(face+24));
        let previous=load64(list+8*(m-1));let k=0;let edge= -1;
        while k<m {
            let id=load64(list+8*k);
            let d=load64(signed+8*previous)*side;let e=load64(signed+8*id)*side;
            let v=destruction_point(src,id);
            if (d<0)!=(e<0) {
                let u=destruction_point(src,previous);let a=game_abs(d);let b=game_abs(e);
                let j=ds_weld(dst,ds_cut_coord(u,v,a,b),ds_cut_coord(u+8,v+8,a,b),ds_cut_coord(u+16,v+16,a,b));
                if j<0 {return 0;}
                destruction_corner(dst,f,j);
                if edge== -1 {edge=j;}
                else {
                    if edge<0 || edge==j || n>=DS_LIMIT {return 0;}
                    store64(cap+n*16,edge);store64(cap+n*16+8,j);n=n+1;edge= -2;
                }
            }
            if e>=0 {destruction_corner(dst,f,ds_weld(dst,game_x(v),game_y(v),game_z(v)));}
            previous=id;k=k+1;
        }
        destruction_end_face(dst,f);i=i+1;
    }
    if n<3 || !ds_cap(dst,cap,n,material) {return 0;}
    ds_bounds(dst);
    return !ds_solid_error(dst);
}
fn ds_divide(job,index){
    let count=destruction_count(job);let scratch=load64(job+80);let spare=load64(job+72);
    let p=ds_slot(job,index);let axis=0;let k=8;
    while k<24 {
        if ds_width(p,k)>ds_width(p,axis) {axis=k;}
        k=k+8;
    }
    let normal=scratch;let signed=normal+24;
    game_vector(normal,destruction_random(job,1401)-700,destruction_random(job,1401)-700,destruction_random(job,1401)-700);
    store64(normal+axis,1000);
    let lo=1000000000;let hi= -1000000000;
    k=0;
    while k<load64(p) {
        let d=ds_dot(destruction_point(p,k),game_x(normal),game_y(normal),game_z(normal));
        store64(signed+k*8,d);lo=game_min(lo,d);hi=game_max(hi,d);k=k+1;
    }
    let limit=load64(job+96);
    if hi-lo<limit {return 0;}
    let ratio=300+destruction_random(job,401);
    if count>38 {ratio=216+destruction_random(job,569);}
    let plane=lo+(hi-lo)*ratio/1000;
    // Miss the existing vertices by a few millimetres to avoid sliver faces.
    k=0;while k<load64(p) {
        let d=load64(signed+k*8)-plane;
        if game_abs(d)<game_max(1000,limit/220) {return 0;}
        store64(signed+k*8,d);k=k+1;
    }
    if !ds_clip(p,spare,signed,1,count) {return 0;}
    if !ds_clip(p,ds_slot(job,count),signed,-1,count) {return 0;}
    store64(job+104+8*index,spare);store64(job+72,p);
    store64(job+8,count+1);
    return 1;
}

// Spend at most budget attempts or mass integrations. Small pieces may
// stop splitting before the requested target. Inspect the final count.
// 0 means more work, 1 means complete, and -1 reports a rejected job.
fn destruction_prepare(d,budget){
    if !d || !destruction_count(d) || destruction_error(d) || budget<1 {return -1;}
    if destruction_ready(d) {return 1;}
    let target=destruction_target(d);let attempts=load64(d+24);
    let count=destruction_count(d);
    while count<target && attempts<target*8 {
        if !budget {return 0;}
        // Split the largest volumes first. The last cuts scatter smaller
        // shards among broad plates instead of reducing every piece equally.
        let chosen=destruction_random(d,count);
        if count<38 || destruction_random(d,3)==0 {
            let i=0;let best=0;
            while i<count {
                let p=ds_slot(d,i);
                let score=ds_width(p,0)*ds_width(p,8)*ds_width(p,16)*(65+destruction_random(d,70));
                if score>best {best=score;chosen=i;}
                i=i+1;
            }
        }
        ds_divide(d,chosen);count=destruction_count(d);
        attempts=attempts+1;store64(d+24,attempts);budget=budget-1;
    }
    let measured=load64(d+32);
    while budget && measured<count {
        let p=ds_slot(d,measured);let volume=ds_measure(p);
        if !volume {store64(d+40,ds_solid_error(p));return -1;}
        store64(d+64,load64(d+64)+volume);
        measured=measured+1;budget=budget-1;
    }
    store64(d+32,measured);
    if measured<count {return 0;}
    store64(d+88,1);return 1;
}
