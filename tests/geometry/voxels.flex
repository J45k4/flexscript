import "check.flex";
import "../../libs/geometry/sculpt.flex";

fn pair(v,i,j,k,d,m,q) {
    return geo_grid_get(v,i,j,k,q) && load64(q)==d && load64(q+8)==m;
}
fn sparse(q) {
    let v=geo_grid_new(1024,4096);check(v && !geo_grid_bricks(v),"empty sparse volume");
    check(pair(v,-1,-1,-1,4096,0,q),"implicit exterior");
    check(geo_grid_set(v,-1,-1,-1,-5000,3) && pair(v,-1,-1,-1,-4096,3,q),"saturation");
    check(geo_grid_set(v,-4,-4,-4,1200,5) && geo_grid_bricks(v)==1,"negative brick indexing");
    check(geo_grid_set(v,0,-1,-1,4096,0) && geo_grid_bricks(v)==1,"background write");
    check(geo_grid_sample(v,-512,-1024,-1024,q) && !load64(q) && load64(q+8)==3,"trilinear at boundary");
    check(geo_grid_sample(v,-512,-512,-512,q) && load64(q)==3072 && load64(q+8)==3,"trilinear over eight corners");
    let i=0;while i<500 {
        check(geo_grid_set(v,i*60,-i*43,i*15,i,200+i),"grow sparse table");i=i+1;
    }
    let copy=geo_grid_clone(v);geo_grid_free(v);
    i=0;while i<500 {
        check(pair(copy,i*60,-i*43,i*15,i,200+i,q),"rehash preserves labels");i=i+1;
    }
    check(geo_grid_bricks(copy)==501 && geo_grid_dense(copy)==501,"far apart sparse storage");
    check(!geo_grid_set(copy,0,0,0,-1,0) && !geo_grid_set(copy,99999999,0,0,1,1),"invalid writes");
    geo_grid_free(copy);return 0;
}
fn bake(q) {
    let g=geo_graph_new(4);let f=geo_sphere(g,0,0,0,65536,8);let stats=h_take(24);
    let v=geo_voxelize_stats(f,4096,12288,-4000000,-4000000,-4000000,4000000,4000000,4000000,stats);
    check(v && load64(stats+8)>0 && load64(stats+16)<200000,"skip exterior in multi-billion sample domain");
    check(geo_grid_dense(v)<geo_grid_bricks(v) && geo_grid_bricks(v)<1000,"constant interior compression");
    check(pair(v,0,0,0,-12288,8,q) && pair(v,16,0,0,0,8,q) && pair(v,19,0,0,12288,0,q),"sphere band");
    let i=0;
    while i<4000 {
        let x=(i*3711)%43-21;let y=(i*651)%41-20;let z=(i*113)%49-24;
        let d=gx_clamp(geo_distance(f,x*4096,y*4096,z*4096),-12288,12288);
        check(pair(v,x,y,z,d,8*(d<12288),q),"sampling against analytic SDF");
        i=i+1;
    }
    let node=geo_grid_field(g,v,19);
    geo_grid_set(v,0,0,0,0,1);geo_grid_free(v);
    check(geo_sample(node,0,0,0,q) && load64(q)==-12288 && load64(q+8)==8,"immutable grid snapshot");
    check(geo_sample(node,500000,0,0,q) && load64(q)==12288 && load64(q+8)==19,"exterior material");
    let clipped=geo_voxelize(f,4096,12288,-8000,-1,-1,8000,1,1);
    check(pair(clipped,-1,0,0,-12288,8,q) && pair(clipped,2,0,0,12288,0,q) &&
        pair(clipped,0,1,0,12288,0,q),"inclusive nonaligned clipping");
    geo_grid_free(clipped);
    let cube=geo_mesh_voxels(box_faces(10000),12,1,1000,4000);
    check(pair(cube,-9,0,0,-1000,1,q) && pair(cube,0,0,12,2000,6,q),"mesh to signed voxels");
    check(geo_grid_sample(cube,0,10712,0,q) && load64(q)==712 && load64(q+8)==4,"interpolated mesh face");
    geo_grid_free(cube);geo_graph_free(g);return 0;
}
fn combinations(q) {
    let g=geo_graph_new(5);let a=geo_sphere(g,-10000,0,0,20000,1);let b=geo_sphere(g,10000,0,0,20000,2);
    let va=geo_voxelize(a,2000,6000,-40000,-40000,-40000,40000,40000,40000);
    let vb=geo_voxelize(b,2000,6000,-40000,-40000,-40000,40000,40000,40000);
    let vu=geo_grid_union(va,vb);let vi=geo_grid_intersection(va,vb);let vd=geo_grid_difference(va,vb,3);
    check(vu && vi && vd,"voxel booleans");
    let u=geo_union(g,a,b);let n=geo_intersection(g,a,b);let d=geo_difference(g,a,b,3);
    let i=0;while i<3000 {
        let x=i*191%37-18;let y=i*63%31-15;let z=i*101%29-14;
        check(geo_grid_get(vu,x,y,z,q) && load64(q)==gx_clamp(geo_distance(u,x*2000,y*2000,z*2000),-6000,6000),"voxel union reference");
        check(geo_grid_get(vi,x,y,z,q) && load64(q)==gx_clamp(geo_distance(n,x*2000,y*2000,z*2000),-6000,6000),"voxel intersection reference");
        check(geo_grid_get(vd,x,y,z,q) && load64(q)==gx_clamp(geo_distance(d,x*2000,y*2000,z*2000),-6000,6000),"voxel difference reference");
        i=i+1;
    }
    check(pair(vd,-5,0,0,0,3,q) && pair(vu,15,0,0,0,2,q),"voxel cut and union materials");
    let different=geo_grid_new(1000,6000);
    check(!geo_grid_union(vu,different) && !geo_grid_difference(vu,0,1),"incompatible volumes");
    geo_grid_free(different);geo_grid_free(va);geo_grid_free(vb);geo_grid_free(vu);geo_grid_free(vi);geo_grid_free(vd);
    geo_graph_free(g);return 0;
}
fn sculpt(q) {
    let blank=geo_grid_new(1000,5000);
    let ball=geo_brush_add(blank,0,0,0,10000,0,1);
    let cut=geo_brush_cut(ball,10000,0,0,4000,0,2);
    let paint=geo_brush_paint(cut,6000,0,0,1500,3);
    let inflate=geo_brush_inflate(paint,6000,0,0,2000,1000);
    check(pair(blank,0,0,0,5000,0,q) && pair(ball,0,0,0,-5000,1,q),"nondestructive add");
    check(pair(ball,10,0,0,0,1,q) && pair(cut,10,0,0,4000,2,q),"carve");
    check(pair(cut,6,0,0,0,2,q) && pair(paint,6,0,0,0,3,q) && pair(paint,-10,0,0,0,1,q),"localized paint");
    check(pair(inflate,6,0,0,-1000,3,q) && pair(inflate,8,0,0,2000,2,q),"inflate with falloff");
    check(geo_grid_set(blank,0,0,0,-1000,7),"smooth seed");
    let smooth=geo_brush_smooth(blank,0,0,0,2000,65536);
    check(pair(smooth,0,0,0,5000,0,q) && pair(smooth,-1,0,0,4500,7,q) &&
        pair(smooth,1,0,0,4500,7,q),"Jacobi neighbours and symmetric weights");
    check(!geo_brush_smooth(ball,0,0,0,1,65537) && !geo_brush_add(ball,0,0,0,10,5001,1),"brush limits");
    geo_grid_free(blank);geo_grid_free(ball);geo_grid_free(cut);geo_grid_free(paint);geo_grid_free(inflate);geo_grid_free(smooth);
    return 0;
}
fn fog() {
    let v=geo_grid_new(4096,8192);let cursor=h_take(16);let q=h_take(40);
    geo_grid_set(v,-10000,0,0,-8192,11);geo_grid_set(v,0,-2000,0,0,12);
    geo_grid_set(v,0,0,20000,2048,13);geo_grid_set(v,0,0,30000,6144,14);
    check(geo_grid_begin(v,cursor),"sparse iteration");
    let n=0;let labels=0;
    while geo_grid_next(cursor,q) {
        labels=labels+load64(q+32);n=n+1;
    }
    check(n==4 && labels==50 && !geo_grid_next(cursor,q),"exactly the active samples");
    let records=h_take(96);
    check(geo_grid_fog(v,0,0,0)==1 && geo_grid_fog(v,4096,0,0)==3,"hard and feathered density counts");
    check(geo_grid_fog(v,4096,records,2)==-1 && geo_grid_fog(v,8193,0,0)==-1,"fog size and band guards");
    check(geo_grid_fog(v,4096,records,3)==3,"fog fill");
    let total=0;let i=0;
    while i<3 {total=total+load64(records+32*i+24);i=i+1;}
    check(total==65536+32768+16384,"full, half and quarter density");
    geo_grid_free(v);return 0;
}
fn main() {
    let q=h_take(16);sparse(q);bake(q);combinations(q);sculpt(q);fog();return checked("sparse voxels");
}
