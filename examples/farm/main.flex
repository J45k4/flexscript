import "../../libs/farm/worker.flex";

fn farm_usage() {
    h_print(2,"Usage: farm plan NEW_DIR [--frames N --width W --height H --samples N --fps N --start-ms N]\n");
    h_print(2,"                         [--runs N --shards N --steps N --seed N] [--attempts N --timeout-ms N]\n");
    h_print(2,"                         [--bakes N --grid N --quality N --shutter N --depth N --denoise N --passes N]\n");
    h_print(2,"       --passes 0 PNG, 1 linear Rec.709 EXR, 2 ACEScg EXR\n");
    h_print(2,"       farm worker DIR [--renderer LOCAL_EXECUTABLE [--bake-only] | --simulation-only] [--limit N]\n");
    h_print(2,"       farm status DIR [--verbose] | farm verify DIR | farm retry DIR\n");
    return 1;
}
fn farm_plan_args(j,argc,argv) {
    let fields=farm_fields();let seen=0;let i=3;
    while i<argc {
        let key=load64(argv+i*8);let n=0;
        while n<h_count(fields) && !h_equal(key,h_cat("--",h_at(fields,n))) {n=n+1;}
        h_assert(n<h_count(fields) && i+1<argc,h_cat("unknown or incomplete plan option ",key));
        h_assert(!(seen&(1<<n)),h_cat("duplicate plan option ",key));seen=seen|(1<<n);
        if n>=12 {store64(j+192,3);}
        store64(farm_field(j,n),h_number(load64(argv+(i+1)*8)));i=i+2;
    }
    if load64(j+56) && !(seen&(1<<7)) {
        let shards=load64(j+56);if shards>16 {shards=16;}
        store64(j+64,shards);
    }
    return farm_create(j);
}
fn main(argc,argv) {
    h_environment(argc,argv);
    if argc<3 {return farm_usage();}
    let cmd=load64(argv+8);let root=load64(argv+16);
    if h_equal(cmd,"plan") {return farm_plan_args(farm_defaults(root),argc,argv);}
    if h_equal(cmd,"worker") {
        let renderer=0;let limit=-1;let sim=0;let i=3;
        while i<argc {
            let key=load64(argv+i*8);i=i+1;
            if h_equal(key,"--simulation-only") && !sim {sim=1;}
            else if h_equal(key,"--bake-only") && !sim {sim=2;}
            else {
                if i>=argc {return farm_usage();}
                let value=load64(argv+i*8);i=i+1;
                if h_equal(key,"--renderer") && !renderer {renderer=value;}
                else if h_equal(key,"--limit") && limit==-1 {limit=h_number(value);}
                else {return farm_usage();}
            }
        }
        return farm_worker(farm_open(root),renderer,limit,sim);
    }
    if h_equal(cmd,"status") && (argc==3 || (argc==4 && h_equal(load64(argv+24),"--verbose"))) {
        return farm_status(farm_open(root),0,argc==4);
    }
    if h_equal(cmd,"verify") && argc==3 {return farm_status(farm_open(root),1,0);}
    if h_equal(cmd,"retry") && argc==3 {return farm_extend(farm_open(root));}
    return farm_usage();
}
