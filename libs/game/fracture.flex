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
fn fracture_join(p,neighbor) {
    if load8(neighbor+2)==255 {return 0;}
    let reach=load8(neighbor+3)-load8(p+2);
    if load8(p+2)==255 {reach=load8(neighbor+3)-1;}
    let cap=load8(p+1);
    if reach>cap {reach=cap;}
    if reach>load8(p+3) {store8(p+3,reach);return 1;}
    return 0;
}
// Monotone relaxation per storey. Intact vertical links transmit support,
// lateral spans consume it. Window panes never carry their neighbours.
fn fracture_solve(g) {
    let w=load64(g);let h=load64(g+8);let d=load64(g+16);let stride=w*d*8;
    let y=0;let detached=0;
    while y<h {
        let row=g+32+y*stride;let i=0;
        while i<w*d {
            let p=row+i*8;let strength=load8(p+1);
            if y && strength {
                let below=p-stride;
                if load8(below+2)==255 {strength=0;}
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
                    if i%w {changed=changed+fracture_join(p,p-8);}
                    if i%w<w-1 {changed=changed+fracture_join(p,p+8);}
                    if i>=w {changed=changed+fracture_join(p,p-w*8);}
                    if i<w*(d-1) {changed=changed+fracture_join(p,p+w*8);}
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
