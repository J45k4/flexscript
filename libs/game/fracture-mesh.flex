import "fracture-volume.flex";
import "scene.flex";

// One shared point for each corner of the exposed samples. Pull it towards
// the mean of the local solid/air crossings (surface nets) so slanted cuts
// read as facets. Planar skin and joints at the bounds stay in place.
// Scratch is reusable for the entire scene and independent of simulation.
fn fracture_mesher() {return alloc(729*32+64);}
fn fracture_jitter(x,y,z) {
    let n=(x*73856093)^(y*19349663)^(z*83492791);
    n=((n^(n>>15))*1664525)&4294967295;
    return n^(n>>13);
}
fn fracture_offset(i,span,sum,n,noise) {
    let shift=game_clamp(sum*610/n+(noise&511)-255,-448,448);
    if i==0 {shift=game_max(0,shift);}
    if i==8 {shift=game_min(0,shift);}
    return span*(i*1000+shift)/8000;
}
fn fracture_point(p,m,i,j,k,x,y,z,u,v,w,unit) {
    let bits=0;let a=0;
    while a<8 {
        if fracture_filled(m,i-1+(a&1),j-1+((a>>1)&1),k-1+(a>>2)) {bits=bits|(1<<a);}
        a=a+1;
    }
    let h=fracture_jitter(x+u*i/8,y+v*j/8,z+w*k/8);
    let at=(i==0 || i==8)+(j==0 || j==8)+(k==0 || k==8);
    let px=u*i/8;let py=v*j/8;let pz=w*k/8;
    let flat=bits==85 || bits==170 || bits==51 || bits==204 || bits==15 || bits==240;
    let edge=0;
    if !flat && at<2 && bits && bits!=255 {
        let dx=0;let dy=0;let dz=0;let n=0;
        a=0;
        while a<8 {
            let b=(bits>>a)&1;let sx=(a&1)*2-1;let sy=(a&2)-1;let sz=(a>>2)*2-1;
            if sx<0 && b!=((bits>>(a+1))&1) {dy=dy+sy;dz=dz+sz;n=n+1;}
            if sy<0 && b!=((bits>>(a+2))&1) {dx=dx+sx;dz=dz+sz;n=n+1;}
            if sz<0 && b!=((bits>>(a+4))&1) {dx=dx+sx;dy=dy+sy;n=n+1;}
            a=a+1;
        }
        if n {
            px=fracture_offset(i,u,dx,n,h);
            py=fracture_offset(j,v,dy,n,h>>8);
            pz=fracture_offset(k,w,dz,n,h>>16);
            edge=at;
        }
    }
    game_vector(p,(x+px)/unit,(y+py)/unit,(z+pz)/unit);
    store64(p+24,edge);
}
fn fracture_tint(col,light) {
    let r=game_min(255,((col>>16)&255)*light/100);
    let g=game_min(255,((col>>8)&255)*light/100);
    let b=game_min(255,(col&255)*light/100);
    return (col&4278190080)|(r<<16)|(g<<8)|b;
}
fn fracture_corner(tmp,p) {
    if load64(p+24)!= -1 {return 0;}
    let v=(p-tmp)/32;let b=tmp+729*32;
    fracture_point(p,load64(b+48),v%9,v/81,v/9%9,game_x(b),game_y(b),game_z(b),
        game_x(b+24),game_y(b+24),game_z(b+24),load64(b+56));
}
fn fracture_panel(s,tmp,p,du,dv,skin,cut,lip) {
    let q=p+du;let r=q+dv;let t=p+dv;
    fracture_corner(tmp,p);fracture_corner(tmp,q);fracture_corner(tmp,r);fracture_corner(tmp,t);

    let h=fracture_jitter(game_x(p),game_y(p),game_z(p));
    if h&512 {let first=p;p=q;q=r;r=t;t=first;}
    let a=skin;let b=skin;
    let edge=load64(p+24)+load64(r+24);
    if !skin {
        a=fracture_tint(cut,74+h%48);b=fracture_tint(cut,74+(h>>9)%48);
    }else {
        if edge+load64(q+24)>=2 {a=fracture_tint(lip,92+h%30);}
        if edge+load64(t+24)>=2 {b=fracture_tint(lip,92+(h>>9)%30);}
    }
    game_triangle(s,game_x(p),game_y(p),game_z(p),game_x(q),game_y(q),game_z(q),
        game_x(r),game_y(r),game_z(r),a);
    game_triangle(s,game_x(p),game_y(p),game_z(p),game_x(r),game_y(r),game_z(r),
        game_x(t),game_y(t),game_z(t),b);
}
// Reserve individual facets around a tear. Merge the remaining planar
// skin into rectangles. Adjacent runs share the unchanged corner grid.
fn fracture_skin(s,tmp,bits,side,skin,lip) {
    if !bits {return 0;}
    let p=tmp;let du=32;let dv=2592;let across=288;
    if side<2 {du=288;across=32;}
    else if side<4 {dv=288;across=2592;}
    if side&1 {p=p+across*8;}
    let reverse=side==1 || side==3 || side==4;
    let panels=0;
    let solid=bits;
    if bits!= -1 {
        let open=bits^ -1;
        let near=open|((open<<1)&0xfefefefefefefefe)|((open>>1)&0x7f7f7f7f7f7f7f7f);
        let rim=bits&(near|(near<<8)|((near>>8)&0x00ffffffffffffff));
        solid=bits^rim;
        let i=0;
        while i<64 && rim {
            if rim&(1<<i) {
                if s {
                    let at=p+i%8*du+i/8*dv;
                    if reverse {fracture_panel(s,tmp,at,dv,du,skin,0,lip);}
                    else {fracture_panel(s,tmp,at,du,dv,skin,0,lip);}
                }
                panels=panels+1;rim=rim^(1<<i);
            }
            i=i+1;
        }
    }
    let i=0;
    while solid {
        while !(solid&(1<<i)) {i=i+1;}
        let width=1;
        while i%8+width<8 && (solid&(1<<(i+width))) {width=width+1;}
        let run=((1<<width)-1)<<i;let height=1;
        solid=solid^run;
        while i/8+height<8 && (solid&(run<<8))==(run<<8) {
            run=run<<8;solid=solid^run;height=height+1;
        }
        if s {
            let at=p+i%8*du+i/8*dv;
            if reverse {fracture_panel(s,tmp,at,dv*height,du*width,skin,0,lip);}
            else {fracture_panel(s,tmp,at,du*width,dv*height,skin,0,lip);}
        }
        panels=panels+1;
    }
    return panels;
}
// Visit only solid/air transitions inside the volume. Count and emission
// use the same traversal so a game can reserve a strict geometry budget.
fn fracture_panels(s,tmp,m,skin,cut,lip) {
    let side=0;let count=0;
    while side<6 {
        count=count+fracture_skin(s,tmp,fracture_face(m,side),side,skin,lip);
        side=side+1;
    }
    let row=0;
    while row<64 {
        let j=row/8;let k=row%8;let bits=load8(m+row);
        let a=(bits^(bits>>1))&127;let b=0;let c=0;
        if j<7 {b=bits^load8(m+row+8);}
        if k<7 {c=bits^load8(m+row+1);}
        let edges=a|b|c;let i=0;
        while edges {
            if edges&1 {
                let p=tmp+(j*81+k*9+i)*32;
                let bit=1<<i;
                if a&bit {
                    if s {
                        if bits&bit {fracture_panel(s,tmp,p+32,2592,288,0,cut,lip);}
                        else {fracture_panel(s,tmp,p+32,288,2592,0,cut,lip);}
                    }
                    count=count+1;
                }
                if b&bit {
                    if s {
                        if bits&bit {fracture_panel(s,tmp,p+2592,288,32,0,cut,lip);}
                        else {fracture_panel(s,tmp,p+2592,32,288,0,cut,lip);}
                    }
                    count=count+1;
                }
                if c&bit {
                    if s {
                        if bits&bit {fracture_panel(s,tmp,p+288,32,2592,0,cut,lip);}
                        else {fracture_panel(s,tmp,p+288,2592,32,0,cut,lip);}
                    }
                    count=count+1;
                }
            }
            edges=edges>>1;i=i+1;
        }
        row=row+1;
    }
    return count;
}
fn fracture_triangles(m) {
    if !m {return 12;}
    return 2*fracture_panels(0,0,m,0,0,0);
}
// skin, cut and lip are scene colours. unit converts world positions into
// scene coordinates. The original, unfractured part can use its own model.
fn fracture_mesh(s,tmp,m,x,y,z,u,v,w,unit,skin,cut,lip) {
    if !m || unit<1 || u-x<8 || v-y<8 || w-z<8 {return 0;}
    let b=tmp+729*32;
    game_vector(b,x,y,z);game_vector(b+24,u-x,v-y,w-z);
    store64(b+48,m);store64(b+56,unit);
    let p=tmp;
    while p<b {store64(p+24,-1);p=p+32;}
    fracture_panels(s,tmp,m,skin,cut,lip);
    return game_scene_ok(s);
}

// Clip a convex inlay against the surviving rectangular parts of a face.
// Four clipping planes can turn one quad into at most eight vertices.
// Coordinates and bounds are in scene units. axis is X=0, Y=8 or Z=16.
fn fracture_clipper() {return alloc(2*8*24);}
fn fracture_clip_side(src,n,dst,axis,bound,sign) {
    if !n {return 0;}
    let a=src+(n-1)*24;let i=0;let count=0;
    while i<n {
        let b=src+i*24;
        let da=(load64(a+axis)-bound)*sign;let db=(load64(b+axis)-bound)*sign;
        if (da<0 && db>0) || (da>0 && db<0) {
            let at=dst+count*24;
            let j=0;
            while j<24 {
                store64(at+j,(load64(b+j)*da-load64(a+j)*db)/(da-db));
                j=j+8;
            }
            count=count+1;
        }
        if db>=0 {game_vector(dst+count*24,game_x(b),game_y(b),game_z(b));count=count+1;}
        a=b;i=i+1;
    }
    return count;
}
fn fracture_patch(s,tmp,a,b,c,d,axis,x,y,u,v,col) {
    if x>=u || y>=v || (axis!=0 && axis!=8 && axis!=16) {return 0;}
    let i=0;let j=16;
    if axis==0 {i=8;}
    if axis==16 {j=8;}
    game_vector(tmp,game_x(a),game_y(a),game_z(a));
    game_vector(tmp+24,game_x(b),game_y(b),game_z(b));
    game_vector(tmp+48,game_x(c),game_y(c),game_z(c));
    game_vector(tmp+72,game_x(d),game_y(d),game_z(d));
    let n=fracture_clip_side(tmp,4,tmp+192,i,x,1);
    n=fracture_clip_side(tmp+192,n,tmp,i,u,-1);
    n=fracture_clip_side(tmp,n,tmp+192,j,y,1);
    n=fracture_clip_side(tmp+192,n,tmp,j,v,-1);
    let pos=2;
    while pos<n {
        let p=tmp+(pos-1)*24;
        game_triangle(s,game_x(tmp),game_y(tmp),game_z(tmp),game_x(p),game_y(p),game_z(p),
            game_x(p+24),game_y(p+24),game_z(p+24),col);
        pos=pos+1;
    }
    return game_scene_ok(s);
}
