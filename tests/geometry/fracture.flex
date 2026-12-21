import "metrics.flex";
import "../../libs/geometry/geometry.flex";

fn two_pieces() {
    let g=geo_graph_new(4);let f=geo_box(g,0,0,0,65536,65536,65536,3);
    let p=h_take(48);let q=h_take(32);vertex(p,-32768,0,0);vertex(p+24,32768,0,0);
    let left=geo_voronoi(g,f,p,2,0,0,12);let right=geo_voronoi(g,f,p,2,1,1024,12);
    check(geo_sample(left,0,0,0,q) && !load64(q) && load64(q+8)==12,"bisector material");
    check(geo_sample(left,-65536,0,0,q) && !load64(q) && load64(q+8)==3,"hull material");
    check(geo_distance(left,200,0,0)==200 && geo_distance(right,1024,0,0)==0,"site side and inset");
    let pieces=geo_shatter(f,p,2,0,12,0,0,0,4096,6);
    check(geo_fragment_count(pieces)==2 && geo_graph_count(g)==3,"separate shatter storage");
    let a=geo_fragment(pieces,0);let b=geo_fragment_take(pieces,1);
    check(closed(a) && closed(b) && !geo_fragment(pieces,1),"closed pieces and ownership transfer");
    check(near(volume(a)+volume(b),524288,3500),"two-cell volume");
    check(geo_mass(a,q) && load64(q)==volume(a) && near(load64(q+8),-32768,200) &&
        near(load64(q+16),0,200) && near(load64(q+24),0,200),"left mass and centroid");
    check(material_faces(a,12)>0 && material_faces(a,3)>0,"both materials");
    vertex(p+24,-32768,0,0);
    check(load64(geo_fragment_site(pieces,1))==32768 && geo_distance(left,0,0,0)==0,"copied sites");
    check(!geo_voronoi(g,f,p,2,0,0,1) && !geo_shatter(f,p,2,0,1,0,0,0,4096,6),"duplicate site rejection");
    geo_fragments_free(pieces);geo_graph_free(g);
    check(geo_mass(b,q) && near(load64(q+8),32768,200),"independent shard lifetime");
    geo_mesh_free(b);return 0;
}
fn scattered() {
    let g=geo_graph_new(1);let f=geo_sphere(g,0,0,0,65536,1);
    let p=h_take(8*24);let q=h_take(8*24);let n=8;
    check(geo_scatter(f,p,n,42,20000,8000,-65536,-65536,-65536,65536,65536,65536)==n,"scatter inside sphere");
    check(geo_scatter(f,q,n,42,20000,8000,-65536,-65536,-65536,65536,65536,65536)==n,"repeat scatter");
    let i=0;while i<n {
        let a=p+i*24;
        check(key_equal(a,q+i*24) && geo_distance(f,load64(a),load64(a+8),load64(a+16))< -8000,"site replay/clearance");
        let j=0;while j<i {
            check(gx_edge2(a,p+j*24)>=20000*20000,"site spacing");j=j+1;
        }
        i=i+1;
    }
    let parts=geo_shatter(f,p,n,0,2,0,0,0,4096,6);
    check(parts && !geo_fragment(parts,n) && !geo_fragment_site(parts,-1),"bounded access");
    i=0;let sum=0;
    while i<n {
        let piece=geo_fragment(parts,i);
        check(closed(piece) && volume(piece)>0 && material_faces(piece,2)>0,"closed positive oblique fragment");
        sum=sum+volume(piece);i=i+1;
    }
    check(near(sum,274517,6000),"multi-site volume within sampling error");
    geo_fragments_free(parts);
    check(geo_scatter(f,p,8,42,1,0,0,0,0,0,0,0)==1,"infeasible spacing returns partial count");
    check(geo_scatter(0,p,8,42,0,0,0,0,0,0,0,0)==-1,"invalid scatter input");
    geo_graph_free(g);return 0;
}
fn hollow() {
    let g=geo_graph_new(3);let f=geo_shell(g,geo_sphere(g,0,0,0,50000,1),12000);
    let p=h_take(48);vertex(p,-50000,0,0);vertex(p+24,50000,0,0);
    let parts=geo_shatter(f,p,2,0,2,0,0,0,4096,6);let m=geo_fragment(parts,0);
    check(closed(m) && material_faces(m,2)>0,"hollow cut remains closed");
    let i=0;while i<geo_count(m) {
        let t=geo_triangle(m,i);
        let x=load64(t)+load64(t+24)+load64(t+48);let y=load64(t+8)+load64(t+32)+load64(t+56);
        let z=load64(t+16)+load64(t+40)+load64(t+64);
        h_assert(x*x+y*y+z*z>110000*110000,"no triangles filling the cavity");i=i+1;
    }
    geo_fragments_free(parts);geo_graph_free(g);return 0;
}
fn main() {
    two_pieces();scattered();hollow();return checked("Voronoi fracture");
}
