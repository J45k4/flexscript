import "../render.flex";
import "particles.flex";

// Caller-owned batch. Header, reusable corner/vector scratch, then packed vertices.
fn fx_geometry_bytes(quads) {
    if quads<1 || quads>134217728/216 {return 0;}
    return 256+216*quads;
}
fn fx_geometry_init(b,bytes) {
    if !b || bytes<472 || bytes>134217728+256 {return 0;}
    store64(b,0);store64(b+8,(bytes-256)/216);return b;
}
fn fx_geometry_reset(b) {store64(b,0);return b;}
fn fx_geometry_count(b) {return load64(b)*6;}
fn fx_geometry_data(b) {return b+256;}
fn fx_geometry_upload(b,mesh) {
    if !mesh || load64(mesh+24)!=36 {return 0;}
    return render_mesh_upload(mesh,fx_geometry_data(b),fx_geometry_count(b),0x88e0);
}
fn fx__room(b,n) {return b && n>0 && n<=load64(b+8)-load64(b);}
fn fx__vertex(b,i,p,u,v,color) {
    return render_packed_vertex(b+256,i,load64(p),load64(p+8),load64(p+16),
        load64(b+112)/1000,load64(b+120)/1000,load64(b+128)/1000,u,v,color);
}
// Two successive edges, each ordered from V=0 to V=1.
fn fx__quad(b,a,c,u0,u1,color) {
    let i=fx_geometry_count(b);
    i=fx__vertex(b,i,a,u0,0,color);
    i=fx__vertex(b,i,c,u1,0,color);
    i=fx__vertex(b,i,c+24,u1,1000,color);
    i=fx__vertex(b,i,a,u0,0,color);
    i=fx__vertex(b,i,c+24,u1,1000,color);
    fx__vertex(b,i,a+24,u0,1000,color);
    store64(b,load64(b)+1);return 1;
}
fn fx__plane(b,right,up) {
    if !right || !up {return 0;}
    fixed3_cross(b+112,right,up);return fixed3_normalize(b+112);
}
fn fx__rect(b,p,right,up,w,h,lift,color) {
    let k=0;
    while k<24 {
        let center=load64(p+k)+load64(b+112+k)*lift/1000000;
        let x=load64(right+k)*w/2000000;
        let y=load64(up+k)*h/2000000;
        store64(b+16+k,center-x-y);store64(b+40+k,center-x+y);
        store64(b+64+k,center+x-y);store64(b+88+k,center+x+y);
        k=k+8;
    }
    return fx__quad(b,b+16,b+64,0,1000,color);
}
fn fx_decal(b,p,right,up,w,h,lift,color) {
    if !fx__room(b,1) || !p || w<2 || h<2 || !fx__plane(b,right,up) {return 0;}
    return fx__rect(b,p,right,up,w,h,lift,color);
}
// Records: signed 64-bit x,y,z,diameter,packed. Nonpositive sizes are inactive.
fn fx_billboards(b,records,n,stride,right,up) {
    if !b || !records || n<1 || stride<40 || !fx__plane(b,right,up) {return 0;}
    let i=0;let added=0;
    while i<n && fx__room(b,1) {
        let p=records+i*stride;let d=load64(p+24);
        if d>=2 {added=added+fx__rect(b,p,right,up,d,d,0,load64(p+32));}
        i=i+1;
    }
    return added;
}

// Simulation RGB and thousandths opacity become 0xAARRGGBB.
fn fx_sim_billboards(b,sim,right,up) {
    if !b || !sim || !fx__plane(b,right,up) {return 0;}
    let i=0;let added=0;let p=b+136;
    while i<fx_sim_count(sim) && fx__room(b,1) {
        let d=fx_sim_get(sim,i,3);let alpha=fx_sim_get(sim,i,5)*255/1000;
        if d>=2 && alpha>0 {
            store64(p,fx_sim_get(sim,i,0));store64(p+8,fx_sim_get(sim,i,1));
            store64(p+16,fx_sim_get(sim,i,2));
            let color=fx_sim_get(sim,i,4)|(alpha<<24);
            added=added+fx__rect(b,p,right,up,d,d,0,color);
        }
        i=i+1;
    }
    return added;
}

// Project the local tangent onto the view plane and rotate it 90 degrees.
// Reuse each joint's edge on both sides to keep bends connected.
fn fx__edge(b,out,p,prev,next,width) {
    let axis=b+136;let side=b+160;let k=0;
    while k<24 {
        store64(axis+k,(load64(next+k)-load64(prev+k))*1000);k=k+8;
    }
    fixed3_cross(side,b+112,axis);
    if !fixed3_normalize(side) {return 0;}
    k=0;
    while k<24 {
        let offset=load64(side+k)*width/2000000;
        store64(out+k,load64(p+k)-offset);store64(out+24+k,load64(p+k)+offset);
        k=k+8;
    }
    return 1;
}
fn fx_ribbon(b,points,n,stride,facing,start_width,end_width,color) {
    if !points || !facing || n<2 || stride<24 || !fx__room(b,n-1) {return 0;}
    if start_width<0 || end_width<0 || (start_width<2 && end_width<2) {return 0;}
    render__view_copy(b+112,facing,24);
    if !fixed3_normalize(b+112) {return 0;}
    let a=b+16;let c=b+64;let i=0;let u=0;let before=load64(b);
    while i<n {
        let p=points+i*stride;let prev=p;let next=p;
        if i {prev=p-stride;}
        if i<n-1 {next=p+stride;}
        let width=start_width+(end_width-start_width)*i/(n-1);
        if !fx__edge(b,c,p,prev,next,width) {store64(b,before);return 0;}
        let t=i*1000/(n-1);
        if i {fx__quad(b,a,c,u,t,color);}
        let temp=a;a=c;c=temp;u=t;i=i+1;
    }
    return n-1;
}
fn fx_trail(b,points,n,stride,facing,width,color) {
    return fx_ribbon(b,points,n,stride,facing,0,width,color);
}
fn fx_beam(b,start,end,facing,width,color) {
    if !b || !start || !end {return 0;}
    render__view_copy(b+184,start,24);render__view_copy(b+208,end,24);
    return fx_ribbon(b,b+184,2,24,facing,width,width,color);
}

// U wraps around the circumference. V runs from the outer to the inner edge.
fn fx_shockwave(b,p,right,up,radius,thickness,age,lifetime,segments,color) {
    if !p || radius<1 || thickness<1 || lifetime<=0 || age<=0 || age>=lifetime {return 0;}
    if segments<3 || segments>360000 || !fx__room(b,segments) || !fx__plane(b,right,up) {return 0;}
    let outer=radius*age/lifetime;if outer<1 {return 0;}
    let inner=outer-thickness;if inner<0 {inner=0;}
    let a=b+16;let c=b+64;let i=0;let u=0;
    while i<=segments {
        let angle=i*360000/segments;
        let x=fixed3_cos(angle);let y=fixed3_sin(angle);let k=0;
        while k<24 {
            let dir=(load64(right+k)*x+load64(up+k)*y)/1000000;
            store64(c+k,load64(p+k)+dir*outer/1000000);
            store64(c+24+k,load64(p+k)+dir*inner/1000000);
            k=k+8;
        }
        let t=i*1000/segments;
        if i {fx__quad(b,a,c,u,t,color);}
        let temp=a;a=c;c=temp;u=t;i=i+1;
    }
    return segments;
}
