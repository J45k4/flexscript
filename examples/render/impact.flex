// Native off-screen capture of the same simulation used in the web example.
import "engine";
import "impact-scene.flex";
import "../../scripts/lib/build.flex";

fn main(argc,argv){
    h_environment(argc,argv);
    let frame=h_number(b_option(argc,argv,"--tick","54"));
    h_assert(frame>=0 && frame<=1800,"--tick must be between 0 and 1800");
    let path=b_option(argc,argv,"--capture","impact.png");
    let scene=impact_create(1152,720);h_assert(scene,"Unable to create the destruction scene");
    let e=impact_engine(scene);let i=0;
    while i<frame {h_assert(impact_step(scene),"Debris step failed");i=i+1;}
    h_assert(impact_sync(scene) && engine_render(e) && engine_capture(e,path),"Capture failed");
    h_print(1,h_cat3("Fragments ",h_int(impact_count(scene)),"  "));
    h_print(1,h_cat3("Ground impacts ",h_int(impact_hits(scene)),"  "));
    h_print(1,h_cat3("Resting ",h_int(impact_rest(scene)),"\n"));
    engine_close(e);return 0;
}
