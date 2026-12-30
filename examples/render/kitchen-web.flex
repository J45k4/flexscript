import "engine";
import "kitchen/scene.flex";

fn sunroom(w,h) {
    let e=engine_create(w,h,4096,ENGINE_AUTO);if !e {return 0;}
    let k=kitchen_build(e);if !k {engine_close(e);return 0;}
    // A small screen needs fewer light-map texels to resolve the panes.
    if w<768 {engine_effects(e,ENGINE_OCCLUSION|ENGINE_POST|ENGINE_SHADOW,1024,KITCHEN_EXPOSURE);}
    engine_profile(e,ENGINE_FULL,16667);
    return k;
}
fn sunroom_close(k) {
    if k {engine_close(kitchen_engine(k));kitchen_dispose(k);}
    return 0;
}
fn main() {return sunroom(960,600);}
