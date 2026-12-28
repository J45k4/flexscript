// A shaded project preview. Importing the CAD engine alone does not pull
// in a display backend. Open once, reuse the uploaded mesh and orbit for
// multiple frames, then close before releasing the caller's arena.
import "preview-mesh.flex";

// Context: device, material, shaded mesh, orbit, camera, corners, windowed.
fn cad_preview_close(ctx) {
    if !ctx {return 0;}
    let device=load64(ctx);
    if device {
        render_mesh_close(load64(ctx+16));
        render_material_close(load64(ctx+8));
        render_close(device);store64(ctx,0);
    }
    return 0;
}
// Create once, outside the per-project arena mark. The material and device
// stay alive even when the caller releases a catalogue entry between frames.
fn cad_preview_create(width,height,title) {
    cg_begin();
    if width<64 || height<64 || width>4096 || height>4096 {
        return cg_fail("Preview dimensions must be in the range 64 to 4096");
    }
    let ctx=cg_zero_words(7);let device=0;
    if title {
        device=render_open(title,width,height,GUI_RESIZABLE|GUI_HIGH_DPI);
        store64(ctx+48,1);
    }else {device=render_open_headless(width,height,4);}
    if !device {
        if gui_error {return cg_fail(gui_error);}
        return cg_fail("Cannot open a CAD rendering context");
    }
    store64(ctx,device);
    let material=render_studio_material(device);store64(ctx+8,material);
    let surface=render_shaded_mesh(device);store64(ctx+16,surface);
    if !material || !surface {
        cad_preview_close(ctx);return cg_fail("Cannot prepare the studio shader and mesh");
    }
    store64(ctx+24,m_take(render_orbit_bytes()));
    store64(ctx+32,m_take(render_view_bytes()));
    return ctx;
}
fn cad_preview_load(ctx,project) {
    cg_begin();
    if !ctx || !load64(ctx) {return cg_fail("Expected an open CAD preview");}
    store64(ctx+40,0);
    if !project {return cg_fail("Expected a project to display");}
    let mark=m_mark();
    let mesh=cad_preview_mesh(project);
    if cg_error || !mesh || j_get(mesh,"error") {
        return cg_fail("Cannot evaluate the project for display");
    }
    let orbit=render_orbit_init(load64(ctx+24),RENDER_UP_Z);
    render_view_init(load64(ctx+32));
    let corners=cad_view_upload(project,mesh,load64(ctx+16),orbit);
    if !corners {return 0;}
    store64(ctx+40,corners);m_reset(mark);
    return 1;
}
fn cad_preview_open(project,width,height,title) {
    let ctx=cad_preview_create(width,height,title);if !ctx {return 0;}
    if !cad_preview_load(ctx,project) {return cad_preview_close(ctx);}
    return ctx;
}
fn cad_preview_orbit(ctx) {return load64(ctx+24);}
fn cad_preview_view(ctx) {return load64(ctx+32);}
fn cad_preview_window(ctx) {return load64(load64(ctx));}
fn cad_preview_camera(ctx,yaw_mdeg,pitch_mdeg,zoom,ortho) {
    if !ctx || !load64(ctx) || !load64(ctx+40) {return cg_fail("Load a project before setting the camera");}
    let o=cad_preview_orbit(ctx);
    render_orbit_set_angles(o,yaw_mdeg,pitch_mdeg,0);
    render_orbit_set_ortho(o,ortho);
    render_orbit_set_zoom(o,cad_clamp_int(zoom,12,2000));
    return 1;
}
fn cad_preview_draw(ctx) {
    if !ctx || !load64(ctx) {return cg_fail("Expected an open CAD preview");}
    if !load64(ctx+40) {return cg_fail("Load a project before drawing");}
    let device=load64(ctx);let material=load64(ctx+8);
    let window=load64(device);let w=gui_pixel_width(window);let h=gui_pixel_height(window);
    if !w || !h {return 0;}
    let orbit=cad_preview_orbit(ctx);let view=cad_preview_view(ctx);
    if !render_orbit_sync_view(orbit,view,w,h) || !render_begin(device,0,w,h) {return 0;}
    render_clear_color(device,238,241,245,255);
    if !render_studio_bind_view(material,view,render_orbit_radius(orbit),0,0) {return 0;}
    if !render_studio_draw(device,material,load64(ctx+16),4,0,load64(ctx+40)) {return 0;}
    return render_finish(device,load64(ctx+48));
}
fn cad_preview_png(ctx,path) {
    if !ctx || !load64(ctx) || load64(ctx+48) {return cg_fail("Expected a headless preview");}
    let mark=m_mark();
    let ok=cad_preview_draw(ctx) && render_capture_png(load64(ctx),path,4096,4096,m_take(16));
    m_reset(mark);
    if !ok {return cg_fail("Cannot render the CAD preview");}
    return 1;
}
