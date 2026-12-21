import "check.flex";
import "../../libs/geometry/graph.flex";

fn primitives(g,q) {
    let a=geo_sphere(g,0,0,0,65536,1);
    check(geo_distance(a,0,0,0)==-65536,"sphere inside");
    check(geo_distance(a,30000,40000,0)==50000-65536,"sphere oblique");
    check(geo_normal(a,65536,0,0,128,q) && load64(q)==65536 && !load64(q+8) && !load64(q+16),"sphere normal");
    check(!geo_normal(a,0,0,0,256,q),"symmetric singularity");
    let b=geo_box(g,10,20,30,200,300,400,2);
    check(geo_distance(b,10,20,30)==-200 && geo_distance(b,-193,324,30)==5,"box edge");
    let cap=geo_capsule(g,0,0,0,2000,2000,0,500,3);
    check(geo_distance(cap,1000,1000,500)==0 && geo_distance(cap,-300,-400,0)==0,"capsule side and cap");
    check(geo_distance(geo_capsule(g,1,2,3,1,2,3,10,1),1,2,3)==-10,"collapsed capsule");
    let ring=geo_torus(g,0,0,0,10000,500,4);
    check(geo_distance(ring,0,0,0)==9500 && geo_distance(ring,0,500,-10000)==0,"torus hole");
    let cyl=geo_cylinder(g,0,0,0,500,400,5);
    check(geo_distance(cyl,0,0,0)==-400 && geo_distance(cyl,503,404,0)==5,"cylinder rim");
    let plane=geo_plane(g,100,200,300,0,3,4,6);
    check(geo_distance(plane,100,230,340)==50 && geo_distance(plane,0,170,260)==-50,"normalized plane");
    let t=geo_translate(g,geo_scale(g,geo_rotate(g,b,0,0,90000),131072),100,200,300);
    check(geo_distance(t,60,220,360)==-400 && geo_distance(t,660,220,360)==0,"composed transforms");
    let mirrored=geo_mirror(g,geo_sphere(g,200,300,400,100,1),5);
    check(geo_distance(mirrored,-200,300,-400)==-100 && geo_distance(mirrored,-200,-300,400)==500,"mirror axes");
    let shell=geo_shell(g,geo_offset(g,a,4096),2048);
    check(geo_distance(shell,69632,0,0)==-2048 && geo_distance(shell,0,0,0)==67584,"offset shell");
    let noise=geo_noise(g,a,4096,250,27);let noise2=geo_noise(g,a,4096,250,27);
    let x= -12000;let changed=0;
    while x<12000 {
        let v=geo_distance(noise,x,100,200);let d=geo_distance(a,x,100,200);
        if v!=d {changed=changed+1;}
        check(v==geo_distance(noise2,x,100,200) && near(v,d,250),"bounded repeatable noise");
        x=x+397;
    }
    check(changed>50,"noise varies the field");return 0;
}
fn combinations(g,q) {
    let a=geo_sphere(g,-100,0,0,200,3);let b=geo_sphere(g,100,0,0,200,5);
    let u=geo_union(g,a,b);let i=geo_intersection(g,a,b);let d=geo_difference(g,a,b,7);
    check(geo_sample(u,180,0,0,q) && load64(q)==-120 && load64(q+8)==5,"union right ID");
    check(geo_sample(u,0,0,0,q) && load64(q)==-100 && load64(q+8)==3,"left ID on tie");
    check(geo_sample(i,180,0,0,q) && load64(q)==80 && load64(q+8)==3,"intersection");
    check(geo_sample(d,-100,0,0,q) && load64(q)==0 && load64(q+8)==7,"subtraction cut");
    check(geo_sample(geo_difference(g,a,b,0),0,0,0,q) && load64(q)==100 && load64(q+8)==5,"inherited cut ID");
    check(geo_distance(geo_smooth_union(g,a,b,80),0,0,0)==-120,"smooth min");
    check(geo_distance(geo_smooth_intersection(g,a,b,80),0,0,0)==-80,"smooth max");
    check(geo_distance(geo_smooth_difference(g,a,b,80,2),-200,0,0)==-80,"smooth cut");
    check(geo_sample(geo_material(g,u,17),-100,0,0,q) && load64(q+8)==17,"material override");return 0;
}
fn mesh_queries(g,q) {
    let t=box_faces(65536);let solid=geo_mesh_field(g,t,12,1);let sheet=geo_mesh_field(g,t,12,0);
    check(solid && sheet,"box indices");
    let i=0;while i<12 {
        let p=t+i*80;let save=h_take(24);h_copy(save,p,24);h_copy(p,p+24,24);h_copy(p+24,save,24);i=i+1;
    }
    let flipped=geo_mesh_field(g,t,12,1);h_zero(t,12*80);
    check(geo_distance(solid,0,0,0)==-65536 && geo_distance(sheet,0,0,0)==65536,"copied input and unsigned mode");
    check(geo_sample(solid,65536,0,0,q) && !load64(q) && load64(q+8)==2,"nearest material");
    check(geo_sample(solid,0,0,0,q) && load64(q+8)==1,"nearest first triangle on tie");
    let box=geo_box(g,0,0,0,65536,65536,65536,1);
    i=0;while i<4096 {
        let x=((i*28967)%260003)-130001;let y=((i*49213)%263011)-131505;let z=((i*98909)%270013)-135006;
        if i%7==0 {z=y;}if i%17==0 {y=65536;}if i%19==0 {z= -65536;}
        let expected=geo_distance(box,x,y,z);
        check(near(geo_distance(solid,x,y,z),expected,1) && near(geo_distance(flipped,x,y,z),expected,1),"analytic box parity, winding and distances");
        i=i+1;
    }
    let tri=h_take(160);vertex(tri,0,0,0);vertex(tri+24,65536,0,0);vertex(tri+48,0,65536,65536);store64(tri+72,9);
    store64(tri+152,2);
    let plane=geo_mesh_field(g,tri,2,0);
    check(geo_distance(plane,1024,5000,3000)==1414,"oblique face");
    check(geo_distance(plane,-300,400,400)==300 && geo_distance(plane,-300,-400,0)==500,"edge and vertex");
    check(!geo_mesh_field(g,tri+80,1,0),"all degenerate");
    store64(tri+72,0);check(!geo_mesh_field(g,tri,1,0),"zero material");
    let shells=h_take(24*80);
    h_copy(shells,box_faces(64000),12*80);h_copy(shells+12*80,box_faces(24000),12*80);
    let nested=geo_mesh_field(g,shells,24,1);
    check(geo_distance(nested,0,0,0)==24000 && geo_distance(nested,40000,0,0)==-16000 &&
        geo_distance(nested,-75000,0,0)==11000,"nested shells alternate parity");
    let broad=h_take(80);
    vertex(broad,212932136,218696869,234513943);
    vertex(broad+24,-247586131,38396135,-91714471);
    vertex(broad+48,69064223,138460995,-198892422);store64(broad+72,1);
    let oblique=geo_mesh_field(g,broad,1,0);
    check(near(geo_distance(oblique,41598077,-188808309,-135541126),304574751,2),"wide oblique nearest point");
    let huge=geo_mesh_field(g,box_faces(230000000),12,1);
    check(near(geo_distance(huge,0,130000000,129999999),-100000000,1),"wide determinant");
    check(near(geo_distance(huge,-260000000,-175000000,-175000000),30000000,1),"wide external parity");
    return 0;
}
fn failures(g) {
    let other=geo_graph_new(1);let a=geo_sphere(other,0,0,0,2,1);
    check(!geo_offset(g,a,1) && !geo_sphere(other,0,0,0,2,1),"ownership and capacity");
    check(!geo_sphere(g,0,0,0,0,1) && !geo_box(g,0,0,0,1,1,1,0) && !geo_plane(g,0,0,0,0,0,0,1),"invalid leaves");
    check(!geo_union(g,0,0) && !geo_translate(g,0,0,0,0) && !geo_graph_new(0),"null operands");
    check(geo_distance(a,0x8000000000000000,0,0)==geo_invalid(),"invalid query");
    let tiny=geo_scale(g,geo_sphere(g,0,0,0,1,1),1);
    check(geo_distance(tiny,9000,0,0)==geo_invalid(),"inverse transform domain");
    let before=geo_graph_count(g);
    check(!geo_plane(g,0,0,0,0,0,0,1) && geo_graph_count(g)==before,"failed node does not consume capacity");
    let b=geo_sphere(g,0,0,0,2,1);let i=0;
    while i<11 {b=geo_union(g,b,b);i=i+1;}
    check(b && !geo_union(g,b,b),"bounded expanded DAG");
    geo_graph_free(other);return 0;
}
fn main() {
    let g=geo_graph_new(256);let q=h_take(24);
    primitives(g,q);combinations(g,q);mesh_queries(g,q);failures(g);
    geo_graph_free(g);return checked("procedural fields");
}
