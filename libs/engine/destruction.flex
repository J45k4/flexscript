// Import alongside "engine". The simulation is shared with custom hosts.
// Generate each solid once about its mass centre. Only the small rigid
// pose changes in flight. Terrain tiles use independent dynamic buffers.
import "../game/destruction.flex";
import "storage.flex";

fn en_fragment_vertex(buf,n,centre,v,f){
    return engine_vertex(buf,n,game_x(v)-game_x(centre),game_y(v)-game_y(centre),game_z(v)-game_z(centre),
        game_x(f)/1000,game_y(f)/1000,game_z(f)/1000,0,0);
}
fn en_fragment_reverse(a,b,c,f){
    let x=game_x(b)-game_x(a);let y=game_y(b)-game_y(a);let z=game_z(b)-game_z(a);
    let u=game_x(c)-game_x(a);let v=game_y(c)-game_y(a);let w=game_z(c)-game_z(a);
    return (y*w-z*v)*game_x(f)+(z*u-x*w)*game_y(f)+(x*v-y*u)*game_z(f)<0;
}
fn engine_fragment_mesh(e,p){
    if !e || !p || !destruction_volume6(p) {return 0;}
    let buf=en_mesh_staging(e,destruction_triangles(p)*96);if !buf {return 0;}
    let centre=destruction_center(p);let i=0;let n=0;
    while i<destruction_faces(p) {
        let f=destruction_face(p,i);let a=destruction_face_point(p,f,0);let k=2;
        while k<destruction_corners(f) {
            let b=destruction_face_point(p,f,k-1);let c=destruction_face_point(p,f,k);
            if en_fragment_reverse(a,b,c,f) {let tmp=c;c=b;b=tmp;}
            n=en_fragment_vertex(buf,n,centre,a,f);
            n=en_fragment_vertex(buf,n,centre,b,f);
            n=en_fragment_vertex(buf,n,centre,c,f);
            k=k+1;
        }
        i=i+1;
    }
    return engine_mesh(e,buf,n);
}
// Convert a simulation quaternion (millionths) to the Rz Ry Rx convention
// of the retained scene. At a vertical pole X and Z share one axis.
fn engine_fragment_pose(e,node,pose){
    if !pose || !engine_alive(e,node) {return 0;}
    let x=load64(pose+24);let y=load64(pose+32);let z=load64(pose+40);let w=load64(pose+48);
    if game_abs(x)>1000100 || game_abs(y)>1000100 || game_abs(z)>1000100 || game_abs(w)>1000100 {return 0;}
    let xx=x*x;let yy=y*y;let zz=z*z;let ww=w*w;
    if xx+yy+zz+ww<999000000000 || xx+yy+zz+ww>1001000000000 {return 0;}
    let r00=(ww+xx-yy-zz)/1000;let r10=2*(x*y+w*z)/1000;
    let c=fixed3_root(r00*r00+r10*r10);
    let ry=fixed3_atan2_mdeg(2*(w*y-z*x)/1000,c);let rx=0;let rz=0;
    if c<10000 {rz=fixed3_atan2_mdeg(2*(w*z-x*y),ww-xx+yy-zz);}
    else {
        rx=fixed3_atan2_mdeg(2*(y*z+w*x),ww-xx-yy+zz);
        rz=fixed3_atan2_mdeg(r10,r00);
    }
    return engine_position(e,node,game_x(pose),game_y(pose),game_z(pose)) && engine_rotation(e,node,rx,ry,rz);
}
fn engine_add_fragment(e,arena,i,material){
    let p=destruction_shape(arena,i);
    if !p || !en_mat(e,material) || !load64(e+96) {return 0;}
    let mesh=engine_fragment_mesh(e,p);if !mesh {return 0;}
    let node=engine_add(e,0,mesh,material);if !node {return 0;}
    if !engine_fragment_pose(e,node,destruction_state(arena,i)) {engine_remove(e,node);return 0;}
    return node;
}
fn engine_update_fragment(e,node,arena,i){
    if !destruction_shape(arena,i) {return 0;}
    return engine_fragment_pose(e,node,destruction_state(arena,i));
}

// Sample 33x33 vertices once, including neighbours beyond each tile for
// continuous normals. Triangulate along the collision grid's X+Z diagonal.
fn en_tile_data(g,tx,tz,buf){
    let grid=buf+6144*32;let j=0;
    let x0=destruction_origin_x(g)+tx*6400;
    let z0=destruction_origin_z(g)+tz*6400;
    while j<=32 {
        let i=0;let z=z0+j*200;
        while i<=32 {
            let x=x0+i*200;
            let nx=destruction_height(g,x-200,z)-destruction_height(g,x+200,z);
            let nz=destruction_height(g,x,z-200)-destruction_height(g,x,z+200);
            let len=fixed3_root(nx*nx+nz*nz+160000);
            engine_vertex(grid,j*33+i,i*200-3200,destruction_height(g,x,z),j*200-3200,
                nx*1000/len,400000/len,nz*1000/len,i*1000/32,j*1000/32);
            i=i+1;
        }
        j=j+1;
    }
    j=0;let out=buf;
    while j<32 {
        let i=0;
        while i<32 {
            let v=grid+(j*33+i)*32;
            en_copy(out,v,32);en_copy(out+32,v+1056,32);en_copy(out+64,v+32,32);
            en_copy(out+96,v+32,32);en_copy(out+128,v+1056,32);en_copy(out+160,v+1088,32);
            i=i+1;out=out+192;
        }
        j=j+1;
    }
}
fn en_tile_mesh(e,g,tx,tz,mesh){
    if !e || !g || tx<0 || tz<0 || tx>=destruction_cells(g)/32 || tz>=destruction_cells(g)/32 {return 0;}
    let buf=en_mesh_staging(e,(6144+33*33)*32);if !buf {return 0;}
    en_tile_data(g,tx,tz,buf);
    if mesh {if !engine_update_mesh(e,mesh,buf,6144) {mesh=0;}}
    else {mesh=engine_dynamic_mesh(e,buf,6144);}
    return mesh;
}
fn engine_ground_tile(e,g,tx,tz,material){
    if !en_mat(e,material) || !load64(e+96) {return 0;}
    let mesh=en_tile_mesh(e,g,tx,tz,0);if !mesh {return 0;}
    let node=engine_add(e,0,mesh,material);if !node {return 0;}
    if !engine_position(e,node,destruction_origin_x(g)+tx*6400+3200,0,destruction_origin_z(g)+tz*6400+3200) {
        engine_remove(e,node);return 0;
    }
    return node;
}
fn engine_update_ground_tile(e,node,g,tx,tz){
    let n=en_node(e,node);if !n || !load64(n+40) {return 0;}
    return en_tile_mesh(e,g,tx,tz,load64(n+40))!=0;
}
