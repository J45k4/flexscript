import "../../scene.flex";

// Canonical Q16 geometry. Boxes use a face pair for each axis. A cylinder
// sector consists of two side triangles and a triangle on each cap. Sphere
// poles have a single triangle per sector. Vertices on seams are identical.
fn raster_triangle(dst,a,b,c) {
    sc_words(dst,a,24);sc_words(dst+24,b,24);sc_words(dst+48,c,24);
    return dst+80;
}
fn raster_box_template(dst,p) {
    let i=0;
    while i<6 {
        let j=0;
        while j<4 {
            let v=p+j*24;let axis=i>>1;
            store64(v+8*axis,((i&1)*2-1)*65536);
            store64(v+8*((axis+1)%3),((j&1)*2-1)*65536);
            store64(v+8*((axis+2)%3),((j>>1)*2-1)*65536);
            j=j+1;
        }
        dst=raster_triangle(dst,p,p+24,p+72);
        dst=raster_triangle(dst,p,p+72,p+48);
        i=i+1;
    }
    return dst;
}
fn raster_ring(v,lut,i,y,r) {
    let t=lut+16*(i&127);
    return sc_v(v,(r*load64(t))>>16,y,(r*load64(t+8))>>16);
}
fn raster_cylinder_template(dst,p,lut,n) {
    let step=128/n;let x=0;
    while x<128 {
        raster_ring(p,lut,x,-65536,65536);
        raster_ring(p+24,lut,x+step,-65536,65536);
        raster_ring(p+48,lut,x,65536,65536);
        raster_ring(p+72,lut,x+step,65536,65536);
        dst=raster_triangle(dst,p,p+24,p+72);
        dst=raster_triangle(dst,p,p+72,p+48);
        dst=raster_triangle(dst,p,p+24,sc_v(p+96,0,-65536,0));
        dst=raster_triangle(dst,p+48,p+72,sc_v(p+96,0,65536,0));
        x=x+step;
    }
    return dst;
}
fn raster_sphere_template(dst,p,lut,n) {
    let step=128/n;let j=0;
    while j<64 {
        let a=lut+j*16;let b=a+step*16;
        let x=0;
        while x<128 {
            raster_ring(p,lut,x,load64(a),load64(a+8));
            raster_ring(p+24,lut,x+step,load64(a),load64(a+8));
            raster_ring(p+48,lut,x,load64(b),load64(b+8));
            raster_ring(p+72,lut,x+step,load64(b),load64(b+8));
            if j {dst=raster_triangle(dst,p,p+24,p+72);}
            if j+step<64 {dst=raster_triangle(dst,p,p+72,p+48);}
            x=x+step;
        }
        j=j+step;
    }
    return dst;
}
fn raster_templates(dst) {
    let lut=h_take(128*16);let i=0;
    while i<128 {
        let t=i*6283185/128;
        store64(lut+i*16,sc_cos(t));store64(lut+i*16+8,sc_sin(t));
        i=i+1;
    }
    let p=h_take(120);
    dst=raster_box_template(dst,p);
    let n=8;
    while n<=128 {
        dst=raster_cylinder_template(dst,p,lut,n);
        dst=raster_sphere_template(dst,p,lut,n);
        n=n*2;
    }
    return dst;
}
fn raster_template_bytes() {
    let n=8;let count=12;
    while n<=128 {count=count+4*n+n*(n-2);n=n*2;}
    return count*80;
}
// Choose tessellation in projected pixels. The quadratic thresholds keep
// silhouette error near half a pixel before the 128-segment ceiling.
fn raster_segments(o,w,h) {
    let x=load64(o+40)-load64(w);let y=load64(o+48)-load64(w+8);let z=load64(o+56)-load64(w+16);
    let d=(x*load64(w+72)+y*load64(w+80)+z*load64(w+88))>>16;
    let r=load64(o+136);
    let offset=0;
    if load64(o)==4 {
        let axis=(load64(w+72)*load64(o+88)+load64(w+80)*load64(o+96)+load64(w+88)*load64(o+104))>>16;
        offset=sc_abs(axis)*load64(o+144)>>16;
    }
    if d+offset<= -r {return 8;}
    d=d-offset;
    if d<=r {return 128;}
    let extent=(h*load64(w+96)*(r*65536/d))>>16;
    let n=8;
    while n<128 && extent*10>n*n*65536 {n=n*2;}
    return n;
}
// Outside an oriented box only the faces towards the eye can contribute.
// Keep both sides when the near plane can touch the box around the eye.
fn raster_box_faces(o,w,guard) {
    let x=load64(w)-load64(o+40);let y=load64(w+8)-load64(o+48);let z=load64(w+16)-load64(o+56);
    let faces=0;let outside=0;let axis=0;
    while axis<3 {
        let p=o+64+axis*24;
        let v=(x*load64(p)+y*load64(p+8)+z*load64(p+16))>>16;
        let r=load64(o+136+axis*8);
        let tolerance=8+(r>>13);
        if sc_abs(v)>r+guard+tolerance {outside=1;}
        if v<= -r+tolerance {faces=faces|(1<<(axis*2));}
        if v>=r-tolerance {faces=faces|(2<<(axis*2));}
        axis=axis+1;
    }
    if !outside {return 63;}return faces;
}
fn raster_solid(o,w,h,templates,guard) {
    let kind=load64(o);
    if kind==2 {
        let faces=raster_box_faces(o,w,guard);
        // A transparent box needs the far faces for the measured exit.
        if load64(load64(w+568)+load64(o+8)*96+32) {faces=63;}
        store64(o+192,faces);store64(o+176,templates);return 12;
    }
    let n=raster_segments(o,w,h);
    let offset=12;let i=8;
    while i<n {offset=offset+4*i+i*(i-2);i=i*2;}
    if kind==4 {store64(o+176,templates+offset*80);return 4*n;}
    store64(o+176,templates+(offset+4*n)*80);return n*(n-2);
}
