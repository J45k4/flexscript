import "../../libs/test.flex";
import "../../libs/physics/particles/grid.flex";

fn pc_near(actual,want,tol,msg) {
    if !f64_is_finite(actual) || f64_gt(f64_magnitude(f64_sub(actual,want)),tol) {
        return ft_eq(actual,want,msg);
    }
    return ft_ok(1,msg);
}
fn pc_eq(actual,want,msg) { return pc_near(actual,want,part_ratio(1,1000000000),msg); }
fn pc_vec(p,x,y,z,msg) {
    pc_eq(load64(p),x,msg); pc_eq(load64(p+8),y,msg); pc_eq(load64(p+16),z,msg);
    return 0;
}
