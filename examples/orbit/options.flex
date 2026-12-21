import "../../scripts/lib/build.flex";

fn orb_arg(argc,argv,name,value) {return h_number(b_option(argc,argv,name,value));}
fn orb_flag(argc,argv,name) {
    let i=1;while i<argc {if h_equal(load64(argv+i*8),name) {return 1;}i=i+1;}return 0;
}
// Unrecognized options are normally ignored. Never silently substitute the
// default world when an old command specifies a different scene.
fn orb_check_source(argc,argv) {
    h_assert(!orb_flag(argc,argv,"--scene"),"--scene is no longer supported. Use --edit for a .cine timeline.");
    return 1;
}
