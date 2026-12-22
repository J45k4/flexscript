// Fixed-capacity breakable lattice. Each site stores kind, condition (0..100),
// lateral loss (255 for non-supporting fill), support, three application bytes and vertical loss.
// +Y is up. X varies fastest, then Z. The bottom layer is anchored.
// The model is a gameplay approximation, not an engineering calculation.
fn fracture_grid(w,h,d) {
    if w<1 || d<1 || h<1 || w>256 || d>256 || h>256 || w*d*h>1048576 {return 0;}
    let g=alloc(32+w*d*h*8);
    store64(g,w);store64(g+8,h);store64(g+16,d);store64(g+24,w*d*h);return g;
}
fn fracture_at(g,x,y,z) {
    if x<0 || y<0 || z<0 || x>=load64(g) || y>=load64(g+8) || z>=load64(g+16) {return 0;}
    return g+32+((y*load64(g+16)+z)*load64(g)+x)*8;
}
fn fracture_set(p,kind,loss) {
    if !p || kind<0 || kind>255 || loss<1 || loss>255 {return 0;}
    store64(p,0);
    if kind {store8(p,kind);store8(p+1,100);store8(p+2,loss);}
    return 1;
}
fn fracture_damage(p,amount) {
    if !p || amount<1 || !load8(p+1) {return 0;}
    if amount>=load8(p+1) {store8(p+1,0);store8(p+3,0);return 1;}
    store8(p+1,load8(p+1)-amount);return 0;
}

// A built-up beam or column can span several sites but receive one
// blow. Its reserve is independent of the load distributed by the
// lattice. Keep carrying that load during the warning, release it once.
fn fracture_member(capacity,strength,warning_ticks) {
    if capacity<1 || capacity>1048576 || strength<1 || warning_ticks<0 {return 0;}
    let m=alloc(48+capacity*8);
    store64(m,capacity);store64(m+8,strength);store64(m+16,warning_ticks);
    fracture_rearm(m);return m;
}
fn fracture_rearm(m) {
    store64(m+24,load64(m+8));store64(m+32,-1);store64(m+40,0);
}
fn fracture_reserve_left(m) {return load64(m+24);}
fn fracture_deadline(m) {return load64(m+32);}
fn fracture_member_site(m,i) {
    if i<0 || i>=load64(m+40) {return 0;}
    return load64(m+48+i*8);
}
fn fracture_attach(m,c) {
    if !m || !c || !load8(c+1) || fracture_deadline(m)!= -1 {return 0;}
    let n=load64(m+40);let i=0;
    if n>=load64(m) {return 0;}
    while i<n {
        if fracture_member_site(m,i)==c {return 0;}
        i=i+1;
    }
    store64(m+48+n*8,c);store64(m+40,n+1);
    return 1;
}
fn fracture_weaken(m,amount,now) {
    if !m || amount<1 || now<0 || !load64(m+40) || !fracture_reserve_left(m) {return 0;}
    let strength=fracture_reserve_left(m);
    if amount>=strength {amount=strength;store64(m+32,now+load64(m+16));}
    store64(m+24,strength-amount);return amount;
}
// Returns the number of sites that broke. Run the normal support solve
// after releasing all members due on this simulation tick.
fn fracture_release(m,now) {
    if !m || fracture_deadline(m)<0 || now<fracture_deadline(m) {return 0;}
    store64(m+32,-2);
    let i=0;let lost=0;
    while i<load64(m+40) {
        lost=lost+fracture_damage(fracture_member_site(m,i),100);i=i+1;
    }
    return lost;
}
fn fracture_join(p,neighbor) {
    if load8(neighbor+2)==255 {return 0;}
    let reach=load8(neighbor+3)-load8(p+2);
    if load8(p+2)==255 {reach=load8(neighbor+3)-1;}
    let cap=load8(p+1);
    if reach>cap {reach=cap;}
    if reach>load8(p+3) {store8(p+3,reach);return 1;}
    return 0;
}
// The optional table parallels the lattice. Each non-null entry points
// to six 64-bit contact masks in -X,+X,-Y,+Y,-Z,+Z order. An omitted
// entry has full faces. Opposite faces use the same world orientation.
fn fracture_contact(g,links,p,q,side) {
    if !links {return 1;}
    let a=load64(links+(p-g-32));let b=load64(links+(q-g-32));
    let bits= -1;
    if a {bits=load64(a+side*8);}
    if b {bits=bits&load64(b+(side^1)*8);}
    return bits!=0;
}
fn fracture_solve(g) {return fracture_solve_links(g,0);}
// Monotone relaxation per storey. Intact vertical links transmit support,
// lateral spans consume it. Window panes never carry their neighbours.
fn fracture_solve_links(g,links) {
    let w=load64(g);let h=load64(g+8);let d=load64(g+16);let stride=w*d*8;
    let y=0;let detached=0;
    while y<h {
        let row=g+32+y*stride;let i=0;
        while i<w*d {
            let p=row+i*8;let strength=load8(p+1);
            if !y && strength && links {
                let faces=load64(links+(p-g-32));
                if faces && !load64(faces+16) {strength=0;}
            }
            if y && strength {
                let below=p-stride;
                if load8(below+2)==255 || !fracture_contact(g,links,p,below,2) {strength=0;}
                else if load8(below+3)<strength {strength=load8(below+3);}
                strength=strength-load8(p+7);
                if strength<0 {strength=0;}
            }
            store8(p+3,strength);i=i+1;
        }
        let changed=1;
        while changed {
            changed=0;i=0;
            while i<w*d {
                let p=row+i*8;
                if load8(p+3)<load8(p+1) {
                    if i%w && fracture_contact(g,links,p,p-8,0) {changed=changed+fracture_join(p,p-8);}
                    if i%w<w-1 && fracture_contact(g,links,p,p+8,1) {changed=changed+fracture_join(p,p+8);}
                    if i>=w && fracture_contact(g,links,p,p-w*8,4) {changed=changed+fracture_join(p,p-w*8);}
                    if i<w*(d-1) && fracture_contact(g,links,p,p+w*8,5) {changed=changed+fracture_join(p,p+w*8);}
                }
                i=i+1;
            }
        }
        i=0;while i<w*d {
            let p=row+i*8;
            if load8(p+1) && !load8(p+3) {detached=detached+1;}
            i=i+1;
        }
        y=y+1;
    }
    return detached;
}
