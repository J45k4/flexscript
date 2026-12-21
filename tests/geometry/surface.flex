import "metrics.flex";
import "../../libs/geometry/surface.flex";
import "../../libs/geometry/refine.flex";
import "../../libs/geometry/sculpt.flex";

fn extraction(g) {
    let f=geo_sphere(g,0,0,0,65536,3);let stats=h_take(24);let bounds=h_take(48);
    let coarse=geo_tessellate(f,0,0,0,16384,4);
    let m=geo_tessellate_stats(f,0,0,0,8192,7,stats);
    check(closed(coarse) && closed(m),"sphere closed and consistently wound");
    check(geo_count(m)>geo_count(coarse) && material_faces(m,3)==geo_count(m),"tessellation and material");
    check(load64(stats+8)>0 && load64(stats+16)<32768,"octree skips empty and interior cells");
    check(geo_mesh_bounds(m,bounds) && load64(bounds)==-65536 && load64(bounds+40)==65536,"sphere bounds");
    let expected=274517;check(volume(coarse)<volume(m) && near(volume(m),expected,3000),"sphere volume converges");
    let grid=geo_voxelize(f,8192,24576,-100000,-100000,-100000,100000,100000,100000);
    let other=geo_grid_surface(grid);
    check(closed(other) && geo_count(other)==geo_count(m) && volume(other)==volume(m),"grid matches field extraction");
    let snapshot=geo_grid_field(g,grid,3);
    let rebaked=geo_tessellate_stats(snapshot,0,0,0,8192,10,stats);
    check(rebaked && volume(rebaked)==volume(other) && load64(stats+16)<64000,"sparse grid field support");
    geo_mesh_free(rebaked);
    let cut=geo_brush_cut(grid,65536,0,0,32567,0,9);let carved=geo_grid_surface(cut);
    check(closed(carved) && volume(carved)<volume(m) && material_faces(carved,9)>0,"closed sculpt and cut labels");
    let rebuilt=geo_mesh_field(g,geo_triangles(carved),geo_count(carved),1);
    check(geo_distance(rebuilt,50000,0,0)>0 && geo_distance(rebuilt,0,0,0)<0,"sculpt round trip");
    geo_mesh_free(carved);geo_mesh_free(other);geo_grid_free(grid);geo_grid_free(cut);
    geo_mesh_free(m);geo_mesh_free(coarse);
    let far=geo_tessellate(f,500000,0,0,1024,5);
    check(far && !geo_count(far),"empty crop is valid");geo_mesh_free(far);
    check(!geo_tessellate(f,0,0,0,65536,24) && !geo_tessellate(0,0,0,0,1,1),"invalid crops");
    return 0;
}
fn octahedron(r) {
    let v=h_take(144);vertex(v,r,0,0);vertex(v+24,0,r,0);vertex(v+48,-r,0,0);vertex(v+72,0,-r,0);
    vertex(v+96,0,0,r);vertex(v+120,0,0,-r);
    let t=h_take(8*80);let i=0;while i<4 {
        face(t+i*160,v+i*24,v+((i+1)%4)*24,v+96,1);
        face(t+i*160+80,v+((i+1)%4)*24,v+i*24,v+120,2);i=i+1;
    }
    return t;
}
fn refinement(g) {
    let box=box_faces(65536);let r=geo_refine(0,box,12,100000,0,4);
    check(closed(r) && geo_count(r)==48 && volume(r)==524288,"planar adaptive splits preserve volume");
    check(material_faces(r,1)==8 && material_faces(r,6)==8,"refinement preserves material boundaries");
    geo_mesh_free(r);
    // A long thin box creates both one-edge and two-edge splits, including
    // transitions between its cap and side materials.
    let stretched=box_faces(20000);let tIndex=0;
    while tIndex<12 {
        let v=stretched+80*tIndex;let k=0;
        while k<72 {store64(v+k,load64(v+k)*4);k=k+24;}
        tIndex=tIndex+1;
    }
    let split=geo_refine(0,stretched,12,50000,0,1);
    check(closed(split) && geo_count(split)==32,"mixed edge splits close at material seams");
    check(material_faces(split,1)==4 && material_faces(split,5)==6,"coarse caps and finer sides");
    geo_mesh_free(split);
    let p=octahedron(65536);let sphere=geo_sphere(g,0,0,0,65536,1);
    let coarse=geo_refine(sphere,p,8,0,10000,1);let fine=geo_refine(sphere,p,8,0,500,6);
    check(closed(coarse) && closed(fine) && volume(fine)>volume(coarse),"field projected refinement converges");
    check(geo_count(fine)>geo_count(coarse) && geo_count(fine)<8*4096 && near(volume(fine),274517,6000),"adaptive sphere volume and early stop");
    let i=0;while i<geo_count(fine) {
        let a=geo_triangle(fine,i);let j=0;while j<72 {
            check(near(geo_distance(sphere,load64(a+j),load64(a+j+8),load64(a+j+16)),0,2),"projected vertices");
            j=j+24;
        }
        i=i+1;
    }
    geo_mesh_free(coarse);geo_mesh_free(fine);
    let source=geo_mesh_new(1);
    check(geo_mesh_append(source,p,p+24,p+48,5),"append triangle");
    let t=geo_triangle(source,0);
    check(geo_mesh_append(source,t,t+48,t+24,6) && geo_count(source)==2,"append aliases growing buffer");
    check(!geo_mesh_append(source,p,p,p+24,1) && !geo_triangle(source,-1) && !geo_triangle(source,2),"invalid face and index");
    geo_mesh_free(source);return 0;
}
fn redistance() {
    let v=geo_grid_new(1024,8192);let p=h_take(16);let i=0;
    while i<125 {
        geo_grid_set(v,i%5-2,(i/5)%5-2,i/25-2,-8192,7);i=i+1;
    }
    let metric=geo_grid_redistance(v);
    check(geo_grid_get(metric,0,0,0,p) && load64(p)==-2560 && load64(p+8)==7,"metric interior from binary voxels");
    check(geo_grid_get(metric,3,0,0,p) && load64(p)==512 && load64(p+8)==7,"metric exterior and label");
    geo_grid_free(v);geo_grid_free(metric);
    v=geo_grid_new(5,15);metric=geo_grid_redistance(v);
    check(metric && !geo_grid_bricks(metric),"empty volume redistance");
    geo_grid_free(v);geo_grid_free(metric);return 0;
}
fn main() {
    let g=geo_graph_new(24);extraction(g);refinement(g);redistance();
    geo_graph_free(g);return checked("surface extraction and refinement");
}
