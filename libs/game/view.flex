// Uses render/matrix.flex on both devices. Fixed scratch for repeated
// orthographic updates, with the same basis for drawing and picking.
fn game_view() {return alloc(208);}
fn game_vector(p,x,y,z) {store64(p,x);store64(p+8,y);store64(p+16,z);return p;}
fn game_ortho(view,x,y,z,dx,dy,dz,w,h,depth) {
    let center=game_vector(view+64,x,y,z);
    let basis=view+88;let forward=game_vector(basis+48,dx,dy,dz);
    let up=game_vector(view+160,0,1000000,0);
    if !render_normalize(forward) {return 0;}
    render_cross(basis,forward,up);
    if !render_normalize(basis) {return 0;}
    render_cross(basis+24,basis,forward);
    return render_orthographic_view(view,center,basis,w,h,depth);
}
