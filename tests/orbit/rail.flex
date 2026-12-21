import "../../scripts/lib/host.flex";
import "../../examples/tide/motion.flex";

// Distance from a sphere to the most strongly separating side plane.
// Half-height in film coordinates is 1/2, half-width is 8/9 for 16:9.
fn rail_clearance(cam,x,y,z,radius) {
    x=tide_q(x)-load64(cam);y=tide_q(y)-load64(cam+8);z=tide_q(z)-load64(cam+16);
    let depth=cine__dot(cam+72,x,y,z);let focal=load64(cam+96);
    let dx=sc_abs(cine__dot(cam+24,x,y,z));let dy=sc_abs(cine__dot(cam+48,x,y,z));
    let px=(dx*focal-depth*58254)/sc_length(focal,58254,0);
    let py=(dy*focal-depth*32768)/sc_length(focal,32768,0);
    return ax_max(px,py)-tide_q(radius);
}
fn main() {
    let q=tide_rail();let cam=cine_camera();let i=0;
    let minimum=1000000;let closest=0;
    while i<=500 {
        h_assert(cine_rig_us(cam,q,0,1000*i),"glide camera");
        let a=rail_clearance(cam,-1370,1040,1550,325);
        let b=rail_clearance(cam,980,1630,-540,195);let margin=ax_min(a,b);
        if margin<minimum {minimum=margin;closest=i;}
        i=i+1;
    }
    h_print(1,h_cat3("Minimum lamp clearance ",h_int(minimum*1000/65536),
        h_cat3(" mm at ",h_int(closest)," ms\n")));
    h_assert(minimum>tide_q(30),"Tidekeeper lamp intersects the 16:9 gate");
    cine_camera_free(cam);cine_sequence_free(q);return 0;
}
