// Loop stencils on integral positions. Independent of coordinate units and
// topology storage. Both CAD and the game asset pipeline use the same rounding.
import "fixed3.flex";

fn loop_round(x,d) {
    if x<0 {return (x-d/2)/d;}
    return (x+d/2)/d;
}
// Return beta*n in millionths. The two boundary neighbours have weight 1/8.
fn loop_weight(n) {
    let c=375000+fixed3_cos(loop_round(360000,n))/4;
    return 625000-loop_round(c*c,1000000);
}
fn loop_vertex(x,n,sum,weight) {
    return loop_round(x*(1000000-weight)+loop_round(sum,n)*weight,1000000);
}
fn loop_edge(sum,opposites) {
    return loop_round(3*sum+opposites,8);
}
