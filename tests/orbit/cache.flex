// Recompute the solver output at every stored time. Verify the native reader
// bit for bit and print integer reference data for an independent decoder.
import "../../scripts/lib/build.flex";
import "../../libs/assets/import.flex";
import "../../examples/tide/solver.flex";

fn cache_equal(a,b) {
    let n=asset_count(a);
    return n && b && n==asset_count(b) &&
        h_bytes(asset_triangles(a),asset_triangles(b),80*n) &&
        h_bytes(asset_normals(a),asset_normals(b),72*n);
}
fn cache_totals(a,i,ms) {
    let n=asset_count(a);
    let x=0;let y=0;let z=0;let r=0;let dark=0;let j=0;
    while j<n {
        let t=asset_triangle(a,j);let c=0;
        dark=dark+(load64(t+72)==2);
        while c<72 {
            let px=load64(t+c);let py=load64(t+c+8);let pz=load64(t+c+16);
            x=x+px;y=y+py;z=z+pz;r=r+px*px+py*py+pz*pz;c=c+24;
        }
        j=j+1;
    }
    let ids=h_cat3(h_int(i)," ",h_cat3(h_int(ms)," ",h_int(n)));
    let sums=h_cat3(h_int(x)," ",h_cat3(h_int(y)," ",h_int(z)));
    let tail=h_cat3(h_int(r)," ",h_int(dark));
    h_print(1,h_cat3(ids," ",h_cat3(sums," ",h_cat(tail,"\n"))));return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let path=b_option(argc,argv,"--input",0);let layer=b_option(argc,argv,"--layer","water");
    let start=h_number(b_option(argc,argv,"--start","2"));let step=h_number(b_option(argc,argv,"--step","4"));
    let cell=h_number(b_option(argc,argv,"--cell","10"));let fps=h_number(b_option(argc,argv,"--fps","24"));
    let frames=h_number(b_option(argc,argv,"--frames","125"));
    let kind=0;
    if h_equal(layer,"water") {kind=1;}else if h_equal(layer,"grains") {kind=2;}else if h_equal(layer,"silk") {kind=3;}
    let reader=asset_abc_reader(path);
    h_assert(kind && reader && asset_abc_frames(reader)==frames && asset_abc_fps(reader)==fps,"cache metadata");
    h_assert(start>=0 && start<=500 && step>=1 && step<=500 && start+(frames-1)*step<=500 &&
        cell>=10 && cell<=32,"simulation time range");
    let i=0;
    while i<frames {
        let mark=h_mark();let ms=start+step*i;
        let a=tide_mesh(kind,ms,cell);let b=asset_abc_snapshot(reader,i);
        h_assert(cache_equal(a,b),"Alembic pose, material or normal differs from solver");
        if i==0 || i==frames/2 || i==frames-1 {
            let time=ax_round(65536*i,fps);
            if i==frames-1 {time=time+65536;}
            let sampled=asset_read_pose(path,-1,0,time);
            h_assert(cache_equal(a,sampled),"time-sampled Alembic pose");asset_free(sampled);
        }
        cache_totals(a,i,ms);asset_free(a);asset_free(b);
        h_reset(mark);i=i+1;
    }
    asset_abc_drop(reader);return 0;
}
