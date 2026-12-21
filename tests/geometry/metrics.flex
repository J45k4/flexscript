import "check.flex";
// Independent edge-incidence test. Every edge must occur twice and in
// opposite directions, including at a change of material.
fn key_before(a,b) {
    let k=0;
    while k<24 {
        if load64(a+k)!=load64(b+k) {return load64(a+k)<load64(b+k);}
        k=k+8;
    }
    return 0;
}
fn key_equal(a,b) {
    return load64(a)==load64(b) && load64(a+8)==load64(b+8) && load64(a+16)==load64(b+16);
}
fn key_hash(p) {
    let h=load64(p)*1580030173+load64(p+8)*2111383093+load64(p+16)*83291371;
    return h^(h>>23);
}
fn balanced_edges(m) {
    let n=geo_count(m);if !n {return 0;}
    let slots=128;while slots<2*n {slots=slots*2;}
    let table=h_take(slots*8);h_zero(table,8*slots);let open=0;
    let i=0;
    while i<n {
        let t=geo_triangle(m,i);let j=0;
        if load64(t+72)<1 {return 0;}
        while j<3 {
            let a=t+j*24;let b=t+((j+1)%3)*24;
            if key_equal(a,b) {return 0;}
            let orientation=1;
            if key_before(b,a) {let tmp=b;b=a;a=tmp;orientation= -1;}
            let slot=table+8*((key_hash(a)*10009+key_hash(b))&(slots-1));let p=load64(slot);
            while p && (!key_equal(a,load64(p)) || !key_equal(b,load64(p+8))) {p=load64(p+24);}
            if !p {
                p=h_take(32);store64(p,a);store64(p+8,b);store64(p+16,orientation);store64(p+24,load64(slot));
                store64(slot,p);open=open+1;
            }else {
                if load64(p+16)!= -orientation {return 0;}
                store64(p+16,0);open=open-1;
            }
            j=j+1;
        }
        i=i+1;
    }
    return !open;
}
fn closed(m) {
    let mark=h_mark();let result=balanced_edges(m);h_reset(mark);return result;
}
// Small, near-origin test fixtures. Signed Q16 cubic metres.
fn volume(m) {
    let total=0;let i=0;
    while i<geo_count(m) {
        let t=geo_triangle(m,i);
        let x=load64(t+24);let y=load64(t+32);let z=load64(t+40);
        let u=load64(t+48);let v=load64(t+56);let w=load64(t+64);
        total=total+load64(t)*(y*w-z*v)+load64(t+8)*(z*u-x*w)+load64(t+16)*(x*v-y*u);
        i=i+1;
    }
    return (total+12884901888)/25769803776;
}
fn material_faces(m,id) {
    let i=0;let n=0;while i<geo_count(m) {
        if load64(geo_triangle(m,i)+72)==id {n=n+1;}i=i+1;
    }
    return n;
}
