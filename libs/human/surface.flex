// The same indexed ring grid builds faces, clothing panels and bent limbs.
// Construction uses hundredths of a millimetre. Triangle lists are expanded
// only after calculating seam-free normals, once per grid point.
global hu_grid_limit=8192;
global hu_vertex_limit=49152;
global hu_output=524800; // header + 8192 * (24 position + 32 vertex + 8 UV)
global hu_staging_bytes=2097664; // hu_output + 49152 * 32

// Colour roles map to a small set of immutable PBR finishes. Colours are
// instance tints, so a palette edit never creates a material or mesh.
global hu_skin=1;
global hu_blush=2;
global hu_lips=3;
global hu_ink=4;
global hu_iris=5;
global hu_white=6;
global hu_glint=7;
global hu_hair=8;
global hu_highlight=9;
global hu_frame=10;
global hu_top=11;
global hu_rib=12;
global hu_bottom=13;
global hu_seam=14;
global hu_shoe=15;
global hu_accent=16;
global hu_sole=17;
global hu_metal=18;
global hu_under=19;
global hu_brow=20;
global hu_stitch=21;
global hu_top_edge=22;
global hu_gear=23;
global hu_binding=24;
global hu_webbing=25;
global hu_buckle=26;
global hu_canvas=27;
global hu_capcloth=28;
global hu_orange=29;
global hu_apricot=30;
global hu_red=31;
global hu_scarlet=32;
global hu_foam=33;
global hu_badge=34;
global hu_marker=35;
global hu_leather=36;
global hu_face_skin=37;
global hu_neck_skin=38;
global hu_shadow=39;
global hu_silver=40;
global hu_beard=41;
global hu_zip=42;
global hu_thread=43;
global hu_trouser_top=44;
global hu_laces=46;

fn hu_mix(a,b,t) {return a+(b-a)*t/1000;}
fn hu_tone(a,b,t) {
    return (hu_mix(a>>16,b>>16,t)<<16)|(hu_mix((a>>8)&255,(b>>8)&255,t)<<8)|hu_mix(a&255,b&255,t);
}
fn hu_zero(b) {store64(b,0);store64(b+24,0);return b;}
fn hu_stage(p) {
    let b=en_mesh_staging(load64(p),hu_staging_bytes);
    if b {hu_zero(b);store64(p+32,b);}
    return b;
}
fn hu_grid(b,cols) {
    store64(b+8,cols);store64(b+16,0);
    store64(b+32,0);store64(b+40,0);store64(b+120,1);store64(b+128,1000);
    // Closed rows use one position at the seam.
    if cols<3 || cols>128 {store64(b+24,1);}
    return b;
}
// Shared tangents at stitched rings keep lighting continuous across
// independent meshes. Both bases live in the header until hu_finish.
fn hu_repeat(b,across,up) {store64(b+120,across);store64(b+128,up);}
// Explicit UVs for a patch with a curved boundary, e.g. an iris clipped
// by the eyelids. Keep these coordinates independent of tessellation.
fn hu_uv(b,point,u,v) {
    let dest=b+512+hu_grid_limit*56+(point-b-512)/3;
    render_float(dest,u,10000);render_float(dest+4,v,10000);
}
fn hu_join_axes(b,start,end) {
    if start {store64(b+32,start+24);}
    if end {store64(b+40,end+24);}
}
fn hu_row(b) {
    let n=load64(b+8);let j=load64(b+16);
    if (j+1)*n>hu_grid_limit || load64(b+24) {store64(b+24,1);return 0;}
    store64(b+16,j+1);return b+512+n*j*24;
}
fn hu_diff(out,a,b) {
    return en_vec(out,game_x(a)-game_x(b),game_y(a)-game_y(b),game_z(a)-game_z(b));
}
fn hu_cross(out,u,v) {
    return en_vec(out,game_y(u)*game_z(v)-game_z(u)*game_y(v),
        game_z(u)*game_x(v)-game_x(u)*game_z(v),game_x(u)*game_y(v)-game_y(u)*game_x(v));
}
fn hu_grid_vertex(b,grid,i,j,n,rows,point,ring) {
    let du=b+48;let dv=b+72;let normal=b+96;
    let u=(i+1)%n;let l=(i+n-1)%n;
    hu_diff(du,ring+u*24,ring+l*24);
    let above=point+n*24*(j+1<rows);let below=point-n*24*(j>0);
    hu_diff(dv,above,below);
    if j==0 && load64(b+32) {dv=load64(b+32);}
    if j==rows-1 && load64(b+40) {dv=load64(b+40);}
    hu_cross(normal,du,dv);
    if !fixed3_normalize(normal) {
        // At a tip, use the axis of the nearest full ring.
        let other=above;if j {other=below;}
        hu_diff(du,other+(u-i)*24,other+(l-i)*24);
        hu_cross(normal,du,dv);
        if !fixed3_normalize(normal) {en_vec(normal,0,2000000*(j>0)-1000000,0);}
    }
    let v=grid+(j*n+i)*32;
    render_float(v,game_x(point),100000);render_float(v+4,game_y(point),100000);render_float(v+8,game_z(point),100000);
    render_float(v+12,game_x(normal),1000000);render_float(v+16,game_y(normal),1000000);render_float(v+20,game_z(normal),1000000);
    if load64(b+120)== -2 {
        // Keep the side seam and pockets on the same side of each leg.
        let u=i;if load64(b+128)<0 {u=n-i;}
        render_float(v+24,u,n);render_float(v+28,j,rows-1);
    }else if load64(b+120)== -1 || load64(b+120)== -4 {hu_skull_uv(b,v,point,i,n);}
    else if load64(b+120)== -3 {store64(v+24,load64(b+512+hu_grid_limit*56+(j*n+i)*8));}
    else {
        render_float(v+24,i*load64(b+120),n);
        render_float(v+28,j*load64(b+128),(rows-1)*1000);
    }
}
fn hu_finish(b) {
    let n=load64(b+8);let rows=load64(b+16);let count=load64(b);
    if load64(b+24) || rows<2 || count+(rows-1)*n*6>hu_vertex_limit {store64(b+24,1);return 0;}
    let grid=b+512+hu_grid_limit*24;
    let j=0;
    while j<rows {
        let i=0;let ring=b+512+j*n*24;
        while i<n {hu_grid_vertex(b,grid,i,j,n,rows,ring+i*24,ring);i=i+1;}
        j=j+1;
    }
    let out=b+hu_output+count*32;
    let wrap=load64(b+120);let start=0;
    if wrap== -2 {
        wrap=1;
        if load64(b+128)<0 {wrap=0;start=1;}
    }
    j=1;
    while j<rows {
        let i=0;let ring=grid+(j-1)*n*32;
        // A collapsed pole has one triangle per sector, not two.
        let xyz=b+512+(j-1)*n*24;
        let bottom=en_equal(xyz,xyz+24,24);let top=en_equal(xyz+n*24,xyz+(n+1)*24,24);
        while i<n {
            let a=ring+i*32;let c=ring+((i+1)%n)*32;
            // Duplicate the U coordinate, not the position or normal, at
            // the wrap. Without this a whole texture shrinks into one sector.
            if i==n-1 && wrap>=0 {
                render_float(c+24,wrap,1);render_float(c+n*32+24,wrap,1);
            }
            if !bottom {
                en_copy(out,a,32);en_copy(out+32,c,32);en_copy(out+64,c+n*32,32);out=out+96;
            }
            if !top {
                en_copy(out,a,32);en_copy(out+32,c+n*32,32);en_copy(out+64,a+n*32,32);out=out+96;
            }
            if i==n-1 && wrap>=0 {render_float(c+n*32+24,start,1);}
            i=i+1;
        }
        j=j+1;
    }
    store64(b,(out-b-hu_output)/32);return 1;
}

// A rounded rectangle at square=1000, an ellipse at zero.
fn hu_round(q,square) {
    if !square {return q;}
    return q+q*(1000000-q*q/1000000)/1000*square/2250000;
}
fn hu_section(b,x,y,z,rx,rz,square) {
    let row=hu_row(b);if !row {return 0;}
    let n=load64(b+8);let i=0;
    while i<n {
        let a=i*360000/n;
        en_vec(row+i*24,x+rx*hu_round(fixed3_sin(a),square)/1000000,y,z+rz*hu_round(fixed3_cos(a),square)/1000000);
        i=i+1;
    }
    return row;
}
fn hu_ring(b,y,rx,rz,z) {return hu_section(b,0,y*100,z*100,rx*100,rz*100,0);}
fn hu_oval(b,x,y,z,rx,ry,rz,n) {
    hu_grid(b,n);let j=0;
    while j<=n/2 {
        let a=j*180000/(n/2)-90000;let r=fixed3_cos(a);
        hu_section(b,x,y+ry*fixed3_sin(a)/1000000,z,rx*r/1000000,rz*r/1000000,0);
        j=j+1;
    }
    return hu_finish(b);
}
fn hu_ball(b,x,y,z,rx,ry,rz,n) {return hu_oval(b,x*100,y*100,z*100,rx*100,ry*100,rz*100,n);}

// A quadratic sweep. The projected reference axis keeps the cross section
// oriented even for nearly straight segments. All dimensions below are mm.
fn hu_quad(a,b,c,t) {return hu_mix(hu_mix(a,b,t),hu_mix(b,c,t),t);}
fn hu_sweep_row(b,axis,x,y,z,dx,dy,dz,w,h) {
    let tangent=en_vec(b+144,dx,dy,dz);let u=b+168;let v=b+192;
    if !fixed3_normalize(tangent) {en_vec(tangent,0,1000000,0);}
    en_vec(u,axis==0,axis==1,axis==2);
    hu_cross(v,u,tangent);
    if !fixed3_normalize(v) {
        en_vec(u,axis==2,axis==0,axis==1);hu_cross(v,u,tangent);fixed3_normalize(v);
    }
    fixed3_cross(u,tangent,v);
    let row=hu_row(b);if !row {return 0;}
    let i=0;let n=load64(b+8);
    while i<n {
        let a=i*360000/n;let c=h*fixed3_cos(a)/1000000;let s=w*fixed3_sin(a)/1000000;
        en_vec(row+i*24,x+(game_x(u)*s+game_x(v)*c)/1000000,
            y+(game_y(u)*s+game_y(v)*c)/1000000,z+(game_z(u)*s+game_z(v)*c)/1000000);
        i=i+1;
    }
    return row;
}
fn hu_curve(b,axis,n,steps,w,h,taper,x0,y0,z0,x1,y1,z1,x2,y2,z2) {
    hu_grid(b,n);let i=0;
    while i<=steps {
        let t=i*1000/steps;let r=1000;
        if taper {r=1000-taper+taper*fixed3_sin(t*180)/1000000;}
        hu_sweep_row(b,axis,hu_quad(x0*100,x1*100,x2*100,t),hu_quad(y0*100,y1*100,y2*100,t),
            hu_quad(z0*100,z1*100,z2*100,t),hu_mix((x1-x0)*100,(x2-x1)*100,t),
            hu_mix((y1-y0)*100,(y2-y1)*100,t),hu_mix((z1-z0)*100,(z2-z1)*100,t),w*r/10,h*r/10);
        i=i+1;
    }
    return hu_finish(b);
}
fn hu_cord(b,r,x0,y0,z0,x1,y1,z1,x2,y2,z2) {
    return hu_curve(b,2,6,6,r,r,0,x0,y0,z0,x1,y1,z1,x2,y2,z2);
}

fn hu_colour(p,role) {
    let skin=human_get(p,HUMAN_SKIN);let hair=human_get(p,HUMAN_HAIR_COLOUR);
    if role==hu_skin || role==hu_face_skin || role==hu_neck_skin {return skin;}
    if role==hu_shadow {return skin;}
    if role==hu_blush {return hu_tone(skin,0x9d3023,230);}
    if role==hu_lips {return hu_tone(skin,0xa7646b,143);}
    if role==hu_ink {return 0x281816;}
    if role==hu_iris {return hu_tone(human_get(p,HUMAN_IRIS),0xffe6bb,156);}
    if role==hu_white {return 0xcac0b4;}
    if role==hu_glint {return 0xffffff;}
    if role==hu_brow {return hu_tone(hu_tone(hair,0x21100f,245),skin,165);}
    if role==hu_hair {return hu_tone(hair,0x99918a,game_max(0,human_get(p,HUMAN_AGE)-430)*45/100);}
    if role==hu_beard {return hu_tone(hair,0xb7afa4,game_max(0,human_get(p,HUMAN_AGE)-340)*62/100);}
    if role==hu_highlight {
        return hu_tone(hu_tone(hair,0xe29a68,69),0xd6cfc2,game_max(0,human_get(p,HUMAN_AGE)-495)*83/100);
    }
    if role==hu_frame {return 0x302a31;}
    if role==hu_under {return human_get(p,HUMAN_BASE_COLOUR);}
    if role==hu_top {return human_get(p,HUMAN_TOP_COLOUR);}
    if role==hu_rib {return hu_tone(human_get(p,HUMAN_TOP_COLOUR),0x111222,260);}
    if role==hu_bottom || role==hu_trouser_top {return human_get(p,HUMAN_BOTTOM_COLOUR);}
    if role==hu_seam {return hu_tone(human_get(p,HUMAN_BOTTOM_COLOUR),0x101324,325);}
    if role==hu_stitch {return hu_tone(human_get(p,HUMAN_BOTTOM_COLOUR),0xb9a894,320);}
    if role==hu_shoe {return human_get(p,HUMAN_SHOE_COLOUR);}
    if role==hu_laces {
        if human_get(p,HUMAN_SHOES)==HUMAN_BOOTS {return hu_tone(human_get(p,HUMAN_SHOE_COLOUR),0x897260,199);}
        return 0xede2c9;
    }
    if role==hu_accent {return human_get(p,HUMAN_ACCENT);}
    if role==hu_sole {
        if human_get(p,HUMAN_SHOES)==HUMAN_BOOTS {return 0x241e1b;}
        return 0xe9deca;
    }
    if role==hu_top_edge {return hu_tone(human_get(p,HUMAN_TOP_COLOUR),0xddbf99,245);}
    if role==hu_gear {return human_get(p,HUMAN_GEAR_COLOUR);}
    if role==hu_binding {return hu_tone(human_get(p,HUMAN_GEAR_COLOUR),0x0d0e16,455);}
    if role==hu_webbing {return hu_tone(human_get(p,HUMAN_GEAR_COLOUR),0xb5a798,198);}
    if role==hu_buckle {return 0x62584d;}
    if role==hu_zip {return 0xb5a48c;}
    if role==hu_canvas {return human_get(p,HUMAN_BASE_COLOUR);}
    if role==hu_capcloth {return human_get(p,HUMAN_HAT_COLOUR);}
    if role==hu_orange {return 0xff8d16;}
    if role==hu_apricot {return 0xfdb333;}
    if role==hu_red {return 0xe55022;}
    if role==hu_scarlet {return 0xa92b24;}
    if role==hu_foam {return 0xf7deaf;}
    if role==hu_badge {return 0xe69420;}
    if role==hu_marker {return 0xbeb9a6;}
    if role==hu_leather {return 0x4d3021;}
    if role==hu_silver {return 0x959085;}
    if role==hu_thread {return 0xa9987e;}
    if role==hu_metal {return 0xd4ac76;}
    return 0xf8f2de;
}
fn hu_slot(p,slot) {return p+768+slot*32;}
fn hu_hide(p,slot) {
    let node=load64(hu_slot(p,slot));
    return !node || engine_flags(load64(p),node,ENGINE_HIDDEN|ENGINE_NO_COLLISION);
}
fn hu_clear(p,lo,hi) {
    while lo<=hi {if !hu_hide(p,lo) {return 0;}lo=lo+1;}
    return 1;
}
fn hu_paint(p) {
    let i=0;let e=load64(p);
    while i<hu_slots {
        let entry=hu_slot(p,i);
        if load64(entry) && !engine_tint(e,load64(entry),hu_colour(p,load64(entry+24))) {return 0;}
        i=i+1;
    }
    return 1;
}
// Immutable rest shapes deduplicate across a crowd. The first independent
// edit of a fitted piece gives it a private, reusable fixed-topology buffer.
// Style-only accessories have a finite set of immutable silhouettes.
fn hu_put(p,slot,joint,role,fitted) {
    let e=load64(p);let b=load64(p+32);let count=load64(b);let data=b+hu_output;
    if slot<0 || slot>=hu_slots || !count || load64(b+24) {return 0;}
    let entry=hu_slot(p,slot);let node=load64(entry);let mesh=load64(entry+8);
    if !mesh || !fitted {
        mesh=engine_mesh(e,data,count);
    }else if load64(entry+16) {
        if !engine_update_mesh(e,mesh,data,count) {return 0;}
    }else {
        let m=en_mesh(e,mesh);
        if !m || load64(m+16)!=count {return 0;}
        if !en_equal(load64(m),data,count*32) {
            mesh=engine_dynamic_mesh(e,data,count);
            if mesh {store64(entry+16,1);}
        }
    }
    if !mesh {return 0;}
    let mat=hu_finish_id(p,role);if !mat {return 0;}
    if !node {
        node=engine_add(e,human_bone(p,joint),mesh,mat);
        if !node {return 0;}
        store64(entry,node);
    }else if !engine_set_mesh(e,node,mesh) || !engine_set_material(e,node,mat) {return 0;}
    store64(entry+8,mesh);store64(entry+24,role);
    hu_zero(b);
    return engine_flags(e,node,ENGINE_NO_COLLISION) && engine_tint(e,node,hu_colour(p,role));
}
