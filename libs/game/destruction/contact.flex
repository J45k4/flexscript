import "world.flex";

// Convex contact generation. Positions and projections stay in mm, face
// normals in millionths. Only the contact points are converted to binary32
// metres for the sequential impulse solver.
fn destruction_cache(arena,i,p){
    if !ds_valid(arena,i) || !p || !destruction_volume6(p) {return 0;}
    if ds_shape(arena,i) && ds_shape(arena,i)!=p {
        // A separating plane cached for the old hull is no longer valid.
        let slots=load64(arena+56);let n=load64(arena);let k=0;
        while k<n {store64(slots+8*(n*game_min(k,i)+game_max(k,i)),0);k=k+1;}
    }
    store64(load64(arena+24)+8*i,p);
    let s=ds_state(arena,i);let o=p+72;let j=0;
    while j<load64(p) {
        let v=destruction_point(p,j);let out=ds_point(arena,i,j);
        destruction_rotate(out,s+24,game_x(v)-game_x(o),game_y(v)-game_y(o),game_z(v)-game_z(o),1);
        let k=0;
        while k<24 {
            let x=load64(out+k)+load64(s+k);store64(out+k,x);
            if !j || x<load64(s+80+k) {store64(s+80+k,x);}
            if !j || x>load64(s+104+k) {store64(s+104+k,x);}
            k=k+8;
        }
        j=j+1;
    }
    j=0;
    while j<load64(p+8) {
        let f=destruction_face(p,j);let plane=ds_plane(arena,i,j);
        destruction_rotate(plane,s+24,game_x(f),game_y(f),game_z(f),1);
        let v=ds_point(arena,i,load64(destruction_index(p,load64(f+24))));
        store64(plane+24,ds_dot(v,game_x(plane),game_y(plane),game_z(plane)));
        j=j+1;
    }
    return 1;
}
fn ds_plane_distance(f,v){
    return ds_dot(v,game_x(f),game_y(f),game_z(f))-load64(f+24);
}
// Reject a pair as soon as one face plane separates it. Otherwise retain
// the support face with the least penetration across both sets of planes.
fn ds_face_axes(arena,a,b,best){
    let f=ds_plane(arena,a,0);let stop=f+load64(ds_shape(arena,a)+8)*32;
    let end=ds_point(arena,b,load64(ds_shape(arena,b)));
    while f<stop {
        let v=ds_point(arena,b,0);let low=999999999999;
        let x=game_x(f);let y=game_y(f);let z=game_z(f);let plane=load64(f+24);
        let limit=load64(best)+plane;
        while v<end && low>limit {
            low=game_min(low,ds_dot(v,x,y,z));v=v+24;
        }
        let sep=low-plane;
        if sep>1000000 {store64(best+24,f);return 0;}
        if sep>load64(best) {
            store64(best,sep);store64(best+8,a);store64(best+16,b);store64(best+24,f);
        }
        f=f+32;
    }
    return 1;
}
fn ds_inside(arena,i,v){
    let f=ds_plane(arena,i,0);let end=f+load64(ds_shape(arena,i)+8)*32;
    while f<end {
        if ds_plane_distance(f,v)>1000000 {return 0;}
        f=f+32;
    }
    return 1;
}
fn ds_contact(arena,best,v,depth){
    let a=load64(best+8);let b=load64(best+16);let f=load64(best+24);
    let point=best+96;let normal=point+24;
    ds_metres(point,game_x(v),game_y(v),game_z(v));
    ph_vset(normal,ds_fraction(game_x(f)),ds_fraction(game_y(f)),ds_fraction(game_z(f)));
    return ph_emit(destruction_physics(arena),a+1,b+1,point,normal,game_ph_metres(game_max(0,depth)));
}
fn ds_vertex_contacts(arena,best,i,other,reverse){
    let f=load64(best+24);let sep=load64(best);let n=0;
    let v=ds_point(arena,i,0);let end=ds_point(arena,i,load64(ds_shape(arena,i)));
    while v<end && n<5 {
        let depth= -ds_plane_distance(f,v);
        if reverse {depth= -depth-sep;}
        if depth>= -1000000 && ds_inside(arena,other,v) {
            ds_contact(arena,best,v,depth/1000000);n=n+1;
        }
        v=v+24;
    }
    return n;
}
// For an edge striking an edge, neither face normal necessarily points
// along the shortest separation. The two clipping planes define the
// supporting ridge. Project both solids on the cross axis before using it.
fn ds_ridge(arena,best,a,b,enter,leave){
    if !enter || !leave {return 0;}
    let ref=load64(best+8);let inc=load64(best+16);
    let edge=best+144;let ridge=edge+24;let axis=ridge+24;
    game_vector(edge,game_x(b)-game_x(a),game_y(b)-game_y(a),game_z(b)-game_z(a));
    fixed3_cross(ridge,enter,leave);
    if !fixed3_normalize(edge) || !fixed3_normalize(ridge) {return 0;}
    fixed3_cross(axis,ridge,edge);
    if !fixed3_normalize(axis) {return 0;}
    let x=game_x(axis);let y=game_y(axis);let z=game_z(axis);
    if ds_dot(ds_state(arena,ref),x,y,z)>ds_dot(ds_state(arena,inc),x,y,z) {
        x= -x;y= -y;z= -z;game_vector(axis,x,y,z);
    }
    let hi= -999999999999;let lo=999999999999;
    let v=ds_point(arena,ref,0);let end=ds_point(arena,ref,load64(ds_shape(arena,ref)));
    while v<end {hi=game_max(hi,ds_dot(v,x,y,z));v=v+24;}
    v=ds_point(arena,inc,0);end=ds_point(arena,inc,load64(ds_shape(arena,inc)));
    while v<end {lo=game_min(lo,ds_dot(v,x,y,z));v=v+24;}
    if lo-hi>load64(best) {store64(best,lo-hi);store64(best+24,axis);}
}
// Two edges may cross without either polyhedron containing a vertex.
// Clip the edge against every half space. Disjoint convex pieces never
// receive impulses merely because their axis-aligned bounds overlap.
fn ds_clip_edge(arena,other,a,b,best){
    let lo=0;let hi=1000000;let enter=0;let leave=0;
    let f=ds_plane(arena,other,0);let end=f+load64(ds_shape(arena,other)+8)*32;
    while f<end {
        let d=ds_plane_distance(f,a);let e=ds_plane_distance(f,b);
        if d>0 && e>0 {return 0;}
        if d>0 {
            let t=d*1000000/(d-e);if t>lo {lo=t;enter=f;}
        }
        if e>0 {
            let t=d*1000000/(d-e);if t<hi {hi=t;leave=f;}
        }
        if lo>hi {return 0;}
        f=f+32;
    }
    ds_ridge(arena,best,a,b,enter,leave);
    let v=best+48;let k=0;let mid=(lo+hi)/2;
    while k<24 {
        let start=load64(a+k);
        store64(v+k,start+(load64(b+k)-start)*mid/1000000);k=k+8;
    }
    return ds_contact(arena,best,v,-load64(best)/1000000);
}
fn ds_edge_contacts(arena,best,i,other){
    let p=ds_shape(arena,i);let plane=load64(best+24);let j=0;
    while j<load64(p+8) {
        let face=destruction_face(p,j);let count=load64(face+32);
        let list=destruction_index(p,load64(face+24));
        let prev=load64(list+(count-1)*8);let k=0;
        while k<count {
            let id=load64(list+k*8);
            let a=ds_point(arena,i,prev);let b=ds_point(arena,i,id);
            if (ds_plane_distance(plane,a)<=0 || ds_plane_distance(plane,b)<=0) && ds_clip_edge(arena,other,a,b,best) {return 1;}
            prev=id;k=k+1;
        }
        j=j+1;
    }
    return 0;
}
// Consecutive substeps tend to separate a pair on the same face.
// Retest its current plane against the other body's current vertices.
// For an overlap keep a *strict* lower bound, so the full pass can
// choose the original first face even when several projections tie.
fn ds_previous_axis(arena,f,a,b){
    let other=a;
    if f>=ds_plane(arena,a,0) && f<ds_plane(arena,a,DS_LIMIT) {other=b;}
    let v=ds_point(arena,other,0);let end=ds_point(arena,other,load64(ds_shape(arena,other)));
    let low=999999999999;
    let x=game_x(f);let y=game_y(f);let z=game_z(f);
    while v<end {
        low=game_min(low,ds_dot(v,x,y,z));v=v+24;
    }
    return low-load64(f+24);
}
fn destruction_touch(arena,a,b){
    if a==b || !destruction_shape(arena,a) || !destruction_shape(arena,b) {return 0;}
    let best=ph_scratch(destruction_physics(arena));
    let slot=load64(arena+56)+8*(load64(arena)*game_min(a,b)+game_max(a,b));
    let axis=load64(slot);
    let bound= -999999999999;
    if axis {
        let sep=ds_previous_axis(arena,axis,a,b);
        if sep>1000000 {return 0;}
        bound=sep-1;
    }
    store64(best,bound);store64(best+24,0);
    let overlap=ds_face_axes(arena,a,b,best) && ds_face_axes(arena,b,a,best);
    store64(slot,load64(best+24));
    if !overlap {return 0;}
    let ref=load64(best+8);let inc=load64(best+16);
    let n=ds_vertex_contacts(arena,best,inc,ref,0);
    if n<3 {n=n+ds_vertex_contacts(arena,best,ref,inc,1);}
    if !n {return ds_edge_contacts(arena,best,inc,ref);}
    return 1;
}
