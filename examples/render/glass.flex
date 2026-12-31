import "engine";

// The same background ribs are visible directly and through two lenses.
// All dimensions are millimetres. Let the engine choose the renderer.
fn glass_place(e,mesh,material,x,y,z) {
    let node=engine_add(e,0,mesh,material);
    if !node || !engine_position(e,node,x,y,z) {return 0;}
    return node;
}
fn glass_study(e) {
    if !engine_camera(e,350,2290,6650,0,770,0,4490000,25,40000) ||
       !engine_studio(e) || !engine_sky(e,18000,0,0) ||
       !engine_sun(e,-800,950,-680,260,1160) || !engine_sun_radius(e,26) {return 0;}
    let paper=engine_pbr(e,0xd1c7bb,0,760,0,0,0);
    let blue=engine_pbr(e,0x132d3d,0,430,200,0,0);
    let brass=engine_pbr(e,0xffbb60,960,205,80,0,0);
    let sweep=glass_place(e,engine_backdrop(e,3700,1020),paper,0,0,0);
    if !sweep || !engine_flags(e,sweep,ENGINE_NO_SHADOW) {return 0;}
    let rib=engine_rounded_box(e,104,5500,100,22,3);
    let i=0;
    while i<13 {
        let paint=blue;if i==3 || i==10 {paint=brass;}
        if !glass_place(e,rib,paint,i*223-1430,2750,-2040) {return 0;}
        i=i+1;
    }
    let ring=engine_drum(e,390,314,102,12,128);
    if !glass_place(e,ring,brass,-690,51,60) {return 0;}
    let aqua=engine_glass(e,0x55dbfc,1520,12,105);
    let ball=engine_sphere(e,805,128);
    if !glass_place(e,ball,aqua,-690,839,60) {return 0;}
    let honey=engine_glass(e,0xffab39,1460,42,82);
    let block=glass_place(e,engine_rounded_box(e,1050,1820,530,94,12),honey,904,910,-320);
    if !block || !engine_rotation(e,block,0,26000,0) {return 0;}
    let bead=glass_place(e,ball,engine_glass(e,0xff4376,1600,18,64),377,322,821);
    if !bead || !engine_scale(e,bead,400) {return 0;}
    return bead;
}
fn main(argc,argv) {
    let output="glass.png";if argc>1 {output=load64(argv+8);}
    let e=engine_create(1440,900,48,ENGINE_AUTO);
    h_assert(e && glass_study(e),"build glass study");
    if argc>2 {
        h_assert(engine_render(e),"render glass preview");
        while engine_refining(e) {h_assert(engine_render(e),"refine preview");}
        h_assert(engine_capture(e,load64(argv+16)),"save glass preview");
        h_print(1,h_cat3("Preview  ",engine_preview_method_name(e),"\n"));
    }
    h_assert(engine_photo(e,output,ENGINE_AUTO,0,0,26),"save glass photo");
    h_print(1,h_cat3("Photo    ",engine_photo_method_name(e),"\n"));
    engine_close(e);return 0;
}
