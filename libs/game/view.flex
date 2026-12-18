import "vector.flex";
import "../render/view.flex";
// Shared 3D view & orbit wrappers for games (Y-up, millimetres) on native and Wasm.
fn game_view() {return render_view();}
fn game_ortho(view,x,y,z,dx,dy,dz,w,h,depth) {
    if !render_view_ortho(view,x,y,z,dx,dy,dz,w,h,depth,w*2,h*2,RENDER_UP_Y) {return 0;}
    return view;
}
fn game_perspective(view,x,y,z,tx,ty,tz,width,height,focal,near,far) {
    return render_view_look_at_xyz(view,x,y,z,tx,ty,tz,0,1000000,0,width,height,focal,near,far);
}
fn game_project(view,x,y,z,out_xyd) {
    return render_view_project_mm(view,x,y,z,out_xyd);
}
fn game_unproject_ray(view,x,y,out_orig_nm,out_dir) {
    return render_view_unproject_ray(view,x,y,out_orig_nm,out_dir);
}
fn game_orbit() {return render_orbit(RENDER_UP_Y);}
