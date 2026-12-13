// Small dynamic triangle batches. Vertex layout (16 bytes) is identical
// for OpenGL and WebGL2: i16 xyz mm, snorm16 xyz normal, unorm8 RGBA.
// Colour arguments are 0xAARRGGBB. The material owns the alpha channel.
fn game_scene(triangles) {
    if triangles<1 || triangles>1048576 {return 0;}
    let s=alloc(32+triangles*48);store64(s,0);store64(s+8,triangles*3);
    store64(s+16,0);store64(s+24,0);return s;
}
fn game_vertices(s) {return s+32;}
fn game_count(s) {return load64(s);}
fn game_scene_ok(s) {return !load64(s+16);}
fn game_scene_mark(s) {store64(s+24,game_count(s));return game_count(s);}
fn game_scene_reset(s) {store64(s,load64(s+24));store64(s+16,0);return 0;}
fn game_short(p,x) {store8(p,x);store8(p+1,x>>8);return 0;}
fn game_coord(x) {return x>= -32768 && x<=32767;}
fn game_vertex(p,x,y,z,nx,ny,nz,col) {
    game_short(p,x);game_short(p+2,y);game_short(p+4,z);
    game_short(p+6,nx);game_short(p+8,ny);game_short(p+10,nz);
    store8(p+12,col>>16);store8(p+13,col>>8);store8(p+14,col);store8(p+15,col>>24);
    return 0;
}
fn game_abs(n) {if n<0 {return -n;}return n;}
fn game_max(a,b) {if a>b {return a;}return b;}
fn game_triangle(s,ax,ay,az,bx,by,bz,cx,cy,cz,col) {
    let n=game_count(s);
    if n+3>load64(s+8) || !game_coord(ax) || !game_coord(ay) || !game_coord(az) ||
       !game_coord(bx) || !game_coord(by) || !game_coord(bz) ||
       !game_coord(cx) || !game_coord(cy) || !game_coord(cz) {
        store64(s+16,1);return 0;
    }
    let nx=(by-ay)*(cz-az)-(bz-az)*(cy-ay);
    let ny=(bz-az)*(cx-ax)-(bx-ax)*(cz-az);
    let nz=(bx-ax)*(cy-ay)-(by-ay)*(cx-ax);
    // Preserve direction. Shaders normalize after interpolation.
    let scale=game_max(game_abs(nx),game_max(game_abs(ny),game_abs(nz)));
    if !scale {return 0;}
    nx=nx*32767/scale;ny=ny*32767/scale;nz=nz*32767/scale;
    let p=game_vertices(s)+n*16;
    game_vertex(p,ax,ay,az,nx,ny,nz,col);
    game_vertex(p+16,bx,by,bz,nx,ny,nz,col);
    game_vertex(p+32,cx,cy,cz,nx,ny,nz,col);
    store64(s,n+3);return 1;
}
fn game_quad(s,ax,ay,az,bx,by,bz,cx,cy,cz,dx,dy,dz,col) {
    game_triangle(s,ax,ay,az,bx,by,bz,cx,cy,cz,col);
    game_triangle(s,ax,ay,az,cx,cy,cz,dx,dy,dz,col);
    return game_scene_ok(s);
}
// Boxes use minimum and maximum corners, just like game_solid.
fn game_box(s,x,y,z,u,v,w,c) {
    if x>=u || y>=v || z>=w {return 0;}
    game_quad(s,x,y,w,u,y,w,u,v,w,x,v,w,c);
    game_quad(s,u,y,z,x,y,z,x,v,z,u,v,z,c);
    game_quad(s,u,y,w,u,y,z,u,v,z,u,v,w,c);
    game_quad(s,x,y,z,x,y,w,x,v,w,x,v,z,c);
    game_quad(s,x,v,w,u,v,w,u,v,z,x,v,z,c);
    game_quad(s,x,y,z,u,y,z,u,y,w,x,y,w,c);
    return game_scene_ok(s);
}
