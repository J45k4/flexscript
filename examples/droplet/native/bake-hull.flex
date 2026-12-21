import "../../../scripts/lib/build.flex";
import "hull.flex";
fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(argc==3,"expected hull and edge cache paths");
    let w=hull_build();let edges=hull_edges(w);
    let cache=hull_bake(w,3400,66000,edges);
    h_save_bytes(load64(argv+16),edges,load64(w+24)*24,420);
    h_save_bytes(load64(argv+8),cache,1728*8+391*1728*40,420);
    return 0;
}
