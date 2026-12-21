// Explicit, equal-mass 3D lattice. Integer positions, velocities per fixed
// tick. Nodes: xyz, velocity, contact radius, failed links, grid next,
// spin (microradians/tick), integrated rotation (microradians), link count.
// Links: endpoints, rest length, yield, failure strain (per mille), damage,
// stiffness and axial damping (per mille, including timestep and mass).
fn st_length(x,y,z) {
    let n=x*x+y*y+z*z;if !n {return 0;}
    let a=1;while a<=2147483648 && a*a<n {a=a*2;}
    let b=(a+n/a)/2;
    while b<a {a=b;b=(a+n/a)/2;}
    if n-a*a>a {a=a+1;}
    return a;
}
fn st_abs(x) {if x<0 {return -x;}return x;}
fn st_world(n,capacity) {
    if n<=0 || capacity<0 {return 0;}
    let w=alloc(64);
    store64(w,alloc(n*128));store64(w+8,n);
    store64(w+16,alloc(capacity*64));store64(w+24,0);store64(w+32,capacity);
    store64(w+40,alloc(8192*8));store64(w+48,0);store64(w+56,0);
    return w;
}
fn st_node(w,i) {return load64(w)+i*128;}
fn st_init(w,i,x,y,z,r) {
    if i<0 || i>=load64(w+8) || r<=0 {return 0;}
    let p=st_node(w,i);let j=0;
    while j<128 {store64(p+j,0);j=j+8;}
    store64(p,x);store64(p+8,y);store64(p+16,z);store64(p+48,r);
    if 2*r>load64(w+48) {store64(w+48,2*r);}
    return p;
}
fn st_link(w,i,j,yieldStrain,threshold,k,damping) {
    let n=load64(w+24);
    if n>=load64(w+32) || i==j || i<0 || j<0 || i>=load64(w+8) || j>=load64(w+8) {return 0;}
    let p=st_node(w,i);let q=st_node(w,j);
    let len=st_length(load64(q)-load64(p),load64(q+8)-load64(p+8),load64(q+16)-load64(p+16));
    if len==0 || yieldStrain<=0 || threshold<=yieldStrain || threshold>1000 || k<=0 || damping<0 {return 0;}
    let b=load64(w+16)+n*64;
    store64(b,p);store64(b+8,q);store64(b+16,len);
    store64(b+24,yieldStrain);store64(b+32,threshold);store64(b+40,0);
    store64(b+48,k);store64(b+56,damping);
    store64(p+120,load64(p+120)+1);store64(q+120,load64(q+120)+1);
    store64(w+24,n+1);return b;
}
fn st_pair(p,q,j) {
    store64(p,load64(p)+j);store64(q,load64(q)-j);return 0;
}
fn st_speed(p,q,x,y,z,d) {
    return ((load64(q+24)-load64(p+24))*x+(load64(q+32)-load64(p+32))*y+(load64(q+40)-load64(p+40))*z)/d;
}
fn st_spring(b) {
    let damage=load64(b+40);if damage>=1000 {return 0;}
    let p=load64(b);let q=load64(b+8);
    let x=load64(q)-load64(p);let y=load64(q+8)-load64(p+8);let z=load64(q+16)-load64(p+16);
    let d=st_length(x,y,z);let rest=load64(b+16);
    let stretch=d-rest;let strain=st_abs(stretch)*1000/rest;
    if strain>load64(b+24) {
        damage=damage+(strain-load64(b+24))*80/(load64(b+32)-load64(b+24));
        if strain>=load64(b+32) || damage>=1000 || !d {
            store64(b+40,1000);
            store64(p+56,load64(p+56)+1);store64(q+56,load64(q+56)+1);
            return 1;
        }
        // Permanent set beyond the elastic range.
        store64(b+16,rest+stretch*(strain-load64(b+24))/(8*strain));
        store64(b+40,damage);
    }
    let speed=st_speed(p,q,x,y,z,d);
    let impulse=(stretch*load64(b+48)*(1000-damage)/1000+speed*load64(b+56))/1000;
    st_pair(p+24,q+24,x*impulse/d);st_pair(p+32,q+32,y*impulse/d);st_pair(p+40,q+40,z*impulse/d);
    return 0;
}
// Equal-mass sphere contact. Normal restitution 0.3. Tangential impulse
// includes surface spin, solid-sphere inertia, and a Coulomb limit of 0.4.
fn st_contact(p,q) {
    let x=load64(q)-load64(p);let y=load64(q+8)-load64(p+8);let z=load64(q+16)-load64(p+16);
    let r=load64(p+48);let s=load64(q+48);let size=r+s;
    if x*x+y*y+z*z>=size*size {return 0;}
    let d=st_length(x,y,z);
    if !d {x=1;d=1;}
    let speed=st_speed(p,q,x,y,z,d);
    let j=0;if speed<0 {j= -speed*65/100;}
    let wx=(load64(p+72)*r+load64(q+72)*s)/1000000;
    let wy=(load64(p+80)*r+load64(q+80)*s)/1000000;
    let wz=(load64(p+88)*r+load64(q+88)*s)/1000000;
    let tx=(load64(q+24)-load64(p+24)-(x*speed+wy*z-wz*y)/d)/7;
    let ty=(load64(q+32)-load64(p+32)-(y*speed+wz*x-wx*z)/d)/7;
    let tz=(load64(q+40)-load64(p+40)-(z*speed+wx*y-wy*x)/d)/7;
    let mag=st_length(tx,ty,tz);let cap=j*4/10;
    if mag>cap {tx=tx*cap/mag;ty=ty*cap/mag;tz=tz*cap/mag;}
    st_pair(p+24,q+24,tx-x*j/d);st_pair(p+32,q+32,ty-y*j/d);st_pair(p+40,q+40,tz-z*j/d);
    st_spin(p,q,0,(y*tz-z*ty)/d);st_spin(p,q,8,(z*tx-x*tz)/d);st_spin(p,q,16,(x*ty-y*tx)/d);
    let push=(size-d)/2;
    st_pair(p,q,-x*push/d);st_pair(p+8,q+8,-y*push/d);st_pair(p+16,q+16,-z*push/d);
    return 1;
}
fn st_spin(p,q,a,torque) {
    store64(p+72+a,load64(p+72+a)+torque*2500000/load64(p+48));
    store64(q+72+a,load64(q+72+a)+torque*2500000/load64(q+48));return 0;
}
fn st_cell(x,size) {if x<0 {return (x+1)/size-1;}return x/size;}
fn st_step(w) {
    let i=0;let broken=0;
    while i<load64(w+24) {broken=broken+st_spring(load64(w+16)+i*64);i=i+1;}
    let grid=load64(w+40);let size=load64(w+48);
    i=0;while i<8192 {store64(grid+i*8,0);i=i+1;}
    i=0;
    while i<load64(w+8) {
        let p=st_node(w,i);let a=0;
        while a<24 {
            store64(p+a,load64(p+a)+load64(p+24+a));
            store64(p+96+a,load64(p+96+a)+load64(p+72+a));a=a+8;
        }
        let key=st_cell(load64(p),size)+st_cell(load64(p+8),size)*97+st_cell(load64(p+16),size)*1597;
        let k=0;
        while k<27 {
            let hash=key+k%3-1+(k/3%3-1)*97+(k/9-1)*1597;
            let q=load64(grid+(hash&8191)*8);
            while q {
                if st_contact(p,q) {store64(w+56,load64(w+56)+1);}
                q=load64(q+64);
            }
            k=k+1;
        }
        let slot=grid+(key&8191)*8;
        store64(p+64,load64(slot));store64(slot,p);i=i+1;
    }
    return broken;
}
