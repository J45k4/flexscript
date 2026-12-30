import "orrery-scene.flex";

fn meridian(w,h) {
    let e=engine_create(w,h,2048,ENGINE_AUTO);
    if !e || !orrery_scene(e) {return engine_close(e);}
    return e;
}
fn main() {return meridian(960,600);}
