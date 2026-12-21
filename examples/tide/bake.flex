// CPU-only slow-motion caches. Each time is independently evaluated from
// the same initial conditions used by the film and can be compared to it.
import "../../scripts/lib/build.flex";
import "../../libs/assets/alembic.flex";
import "solver.flex";

fn bake_arg(argc,argv,key,def) {return h_number(b_option(argc,argv,key,def));}
fn main(argc,argv) {
    h_environment(argc,argv);
    let path=b_option(argc,argv,"--output",0);let clip=b_option(argc,argv,"--layer","water");
    let start=bake_arg(argc,argv,"--start","2");let frames=bake_arg(argc,argv,"--frames","125");
    let step=bake_arg(argc,argv,"--step","4");let fps=bake_arg(argc,argv,"--fps","24");
    let cell=bake_arg(argc,argv,"--cell","12");
    let kind=0;
    if h_equal(clip,"water") {kind=1;}else if h_equal(clip,"grains") {kind=2;}else if h_equal(clip,"silk") {kind=3;}
    h_assert(kind && path && load8(path),"specify --layer water|grains|silk and --output FILE.abc");
    h_assert(start<=500 && frames>=1 && frames<=AB_MAX_SAMPLES && step>=1 && step<=500 &&
        start+(frames-1)*step<=500 && cell>=10 && cell<=32 && fps>=1 && fps<=1000,"cache settings");
    let cache=asset_abc_open(path,fps,1+(kind!=1),0);h_assert(cache,"open archive");
    let i=0;let total=0;
    while i<frames {
        let mark=h_mark();let ms=start+i*step;
        let a=tide_mesh(kind,ms,cell);let n=asset_count(a);
        let ok=asset_abc_frame(cache,a);asset_free(a);
        if !ok {asset_abc_abort(cache);h_die("invalid mesh or archive size limit");}
        total=total+n;
        h_print(1,h_cat3(h_int(i)," ",h_cat3(h_int(ms)," ",h_cat(h_int(n),"\n"))));
        h_reset(mark);i=i+1;
    }
    h_assert(asset_abc_close(cache),"finalize archive");
    h_print(2,h_cat3("Total faces ",h_int(total),"\n"));return 0;
}
