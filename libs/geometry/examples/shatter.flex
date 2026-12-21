// Convert an existing mesh into six independent, hollow-cut debris meshes.
// Centroids are in world Q16, ready to use as rigid-body pivots.
import "../assets.flex";
import "../../assets/geometry.flex";
import "../../assets/glb-write.flex";
import "../../../scripts/lib/host.flex";

fn main() {
    let asset=asset_torus(45000,17500,24,12);
    let g=geo_graph_new(1);let field=geo_asset_field(g,asset,1);asset_free(asset);
    let sites=h_take(6*24);
    let n=geo_scatter(field,sites,6,109,24576,3500,-63000,-17500,-63000,63000,17500,63000);
    h_assert(n==6,"fragment sites");
    let pieces=geo_shatter(field,sites,n,512,2,0,0,0,4096,5);
    geo_graph_free(g);h_assert(pieces,"fracture");
    let mass=h_take(32);let i=0;
    while i<n {
        let mesh=geo_fragment(pieces,i);
        h_assert(geo_mass(mesh,mass) && load64(mass)>0,"shard mass");
        let a=geo_asset_grouped(mesh,2);h_assert(a && asset_is_closed(a),"closed shard");
        ax_xyz(asset_material(a,1),210,950,1560);
        ax_xyz(asset_material(a,2),3820,2150,540);
        h_assert(asset_box_uv(a) && asset_smooth_normals(a,55000),"shard shading");
        let path=h_cat3("build/geometry-test/shard-",h_int(i),".glb");
        h_assert(asset_write_glb(a,path),"shard export");
        h_print(1,h_cat3(path,"  volume Q16 ",h_int(load64(mass))));
        h_print(1,h_cat3("  centre Q16 ",h_int(load64(mass+8))," "));
        h_print(1,h_cat3(h_int(load64(mass+16))," ",h_int(load64(mass+24))));h_print(1,"\n");
        asset_free(a);i=i+1;
    }
    geo_fragments_free(pieces);return 0;
}
