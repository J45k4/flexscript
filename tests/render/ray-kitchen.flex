// A reproducible moving camera, a stationary accumulation and a three-node
// edit in the actual Sunroom example. No alternate geometry or shaders.
import "engine";
import "../../examples/render/kitchen/scene.flex";
import "../../scripts/lib/build.flex";

fn rk_number(name,n) {h_print(1,h_cat(name,h_int(n)));return 1;}
fn rk_report(e,name) {
    h_print(1,name);
    rk_number(" frame_us=",engine_stat(e,ENGINE_FRAME_US));
    rk_number(" plan_us=",engine_stat(e,ENGINE_PLAN_US));
    rk_number(" samples=",engine_preview_samples(e));
    rk_number(" lighting=",engine_stat(e,ENGINE_RAY_WIDTH));
    rk_number("x",engine_stat(e,ENGINE_RAY_HEIGHT));
    rk_number(" transforms=",engine_stat(e,ENGINE_TRANSFORMS));
    rk_number(" visible=",engine_stat(e,ENGINE_VISIBLE));
    rk_number(" instances=",engine_stat(e,ENGINE_INSTANCES));
    rk_number(" triangles=",engine_stat(e,ENGINE_TRIANGLES));
    rk_number(" draws=",engine_stat(e,ENGINE_DRAW_CALLS));
    rk_number(" dispatches=",engine_stat(e,ENGINE_DISPATCHES));
    rk_number(" as_builds=",engine_stat(e,ENGINE_AS_BUILDS));
    rk_number(" geometry=",engine_stat(e,ENGINE_GEOMETRY_BYTES));
    rk_number(" uploaded=",engine_stat(e,ENGINE_UPLOAD_BYTES));
    rk_number(" presented=",engine_stat(e,ENGINE_PRESENT_BYTES));
    rk_number(" resident=",engine_stat(e,ENGINE_RESIDENT_BYTES));
    h_print(1,"\n");return 1;
}
fn rk_frame(e) {
    h_assert(engine_render(e),"render Sunroom");
    h_assert(engine_preview_method(e)==ENGINE_RAY_TRACED,engine_preview_reason_name(e));
    h_assert(!engine_stat(e,ENGINE_FALLBACKS),"unexpected presentation fallback");return 1;
}
fn rk_capture(e,save,path) {
    return h_assert(!save || engine_capture(e,path),"write preview");
}
fn main(argc,argv) {
    h_environment(argc,argv);let title=0;let save=0;let adaptive=0;let i=1;
    let width=h_number(b_option(argc,argv,"--width","1920"));let height=width*9/16;
    while i<argc {
        let arg=load64(argv+i*8);
        if h_equal(arg,"--window") {title="Sunroom ray queries";}
        if h_equal(arg,"--save") {save=1;}
        if h_equal(arg,"--adaptive") {adaptive=1;}
        i=i+1;
    }
    if save {h_mkdir("build/render");}
    let e=engine_open(title,width,height,4096,ENGINE_AUTO);h_assert(e,"open benchmark scene");
    let k=kitchen_build(e);h_assert(k,"build Sunroom");
    h_assert(engine_profile(e,ENGINE_FULL,16667) && kitchen_window(k,2,0) && kitchen_camera(e,0,900) &&
             engine_haze(e,34,575) && engine_sun_radius(e,7),"configure Sunroom");
    rk_frame(e);
    h_print(1,h_cat3("Sunroom ",engine_preview_method_name(e)," / "));
    h_print(1,engine_backend_name(e));rk_number(" ",width);rk_number("x",height);rk_number(" nodes=",engine_count(e));h_print(1,"\n");
    rk_report(e,"cold");
    rk_capture(e,save,"build/render/sunroom-first.png");
    if adaptive {
        let target=h_number(b_option(argc,argv,"--target-us","16667"));
        h_assert(engine_profile(e,ENGINE_ADAPTIVE,target) && engine_fit(e,width,height),"enable adaptive sampling");
    }
    let resident=engine_stat(e,ENGINE_RESIDENT_BYTES);
    let times=engine_buffer(61*8);h_assert(times,"allocate frame times");
    // Discard eight warm-up frames. Time includes upload, GPU completion
    // and window presentation (if requested). No capture runs inside it.
    engine_interacting(e,1);i=0;
    while i<69 {
        h_assert(kitchen_slide(e,0,900,(i-68)*7,0),"move camera");rk_frame(e);
        h_assert(engine_width(e)==width && engine_height(e)==height &&
                 !engine_stat(e,ENGINE_GEOMETRY_BYTES) && !engine_stat(e,ENGINE_TRANSFORMS) &&
                 engine_preview_samples(e)==1 && engine_stat(e,ENGINE_DISPATCHES)==en_ray_passes &&
                 !engine_refining(e) && engine_stat(e,ENGINE_RESIDENT_BYTES)==resident,
                 "camera motion must reuse the retained geometry and working set");
        if i>=8 {
            let time=engine_stat(e,ENGINE_FRAME_US);let j=i-8;
            while j && load64(times+(j-1)*8)>time {
                store64(times+j*8,load64(times+(j-1)*8));j=j-1;
            }
            store64(times+j*8,time);
        }
        i=i+1;
    }
    rk_report(e,"moving");rk_number("61 camera moves median_us=",load64(times+30*8));
    rk_number(" p95_us=",load64(times+57*8));rk_number(" max_us=",load64(times+60*8));h_print(1,"\n");
    engine_buffer_free(times,61*8);rk_capture(e,save,"build/render/sunroom-motion.png");
    let reduced=engine_stat(e,ENGINE_RAY_WIDTH)!=width || engine_stat(e,ENGINE_RAY_HEIGHT)!=height;
    h_assert(reduced==(adaptive && width*height>230400 && engine_quality(e)<ENGINE_FULL),"expected moving lighting grid");
    engine_interacting(e,0);i=1-reduced;
    while engine_refining(e) {
        rk_frame(e);i=i+1;
        if i==2-reduced {rk_capture(e,save,"build/render/sunroom-release.png");}
        h_assert(i<=64 && engine_preview_samples(e)==i && engine_stat(e,ENGINE_RAY_WIDTH)==width &&
                 engine_stat(e,ENGINE_RAY_HEIGHT)==height && !engine_stat(e,ENGINE_AS_BUILDS) &&
                 !engine_stat(e,ENGINE_GEOMETRY_BYTES) && !engine_stat(e,ENGINE_INSTANCE_BYTES) &&
                 !engine_stat(e,ENGINE_TRANSFORMS),"progress without scene work");
    }
    h_assert(i==64,"stationary convergence");rk_report(e,"refined");
    rk_capture(e,save,"build/render/sunroom-refined.png");
    rk_frame(e);rk_report(e,"idle");
    h_assert(!engine_stat(e,ENGINE_TRANSFORMS) && !engine_stat(e,ENGINE_UPLOAD_BYTES) &&
             !engine_stat(e,ENGINE_DISPATCHES) && !engine_stat(e,ENGINE_AS_BUILDS),"no work on an idle frame");
    h_assert(kitchen_roll(k,8300),"roll lemon");rk_frame(e);rk_report(e,"lemon");
    h_assert(engine_stat(e,ENGINE_TRANSFORMS)==3 && !engine_stat(e,ENGINE_GEOMETRY_BYTES) &&
             !engine_stat(e,ENGINE_TEXTURE_BYTES) && engine_stat(e,ENGINE_INSTANCE_BYTES)==192 &&
             engine_stat(e,ENGINE_AS_BUILDS)==1 && engine_preview_samples(e)==1 &&
             engine_stat(e,ENGINE_RESIDENT_BYTES)==resident,"refit only the lemon, stem and leaf");
    kitchen_dispose(k);engine_close(e);return 0;
}
