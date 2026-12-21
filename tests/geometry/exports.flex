import "check.flex";
import "../../libs/assets/import.flex";
import "../../libs/assets/topology.flex";

fn check_glb(path,materials) {
    let a=asset_read(path);
    check(a && asset_count(a)>0 && asset_is_closed(a),"round-trip closed GLB");
    check(asset_volume_q16(a)>0 && asset_material_count(a)>=materials,"positive volume and material table");
    let mask=0;let i=0;let previous=0;let runs=0;
    while i<asset_count(a) {
        let id=load64(asset_triangle(a,i)+72);
        h_assert(id>0 && id<=asset_material_count(a),"valid GLB face material");
        mask=mask|(1<<(id-1));if id!=previous {runs=runs+1;}previous=id;i=i+1;
    }
    check((mask&(mask-1))!=0 && runs==materials,"one run per visible material survives");
    asset_free(a);return 0;
}
fn main() {
    check_glb("build/geometry-test/stone.glb",3);
    let i=0;while i<6 {
        check_glb(h_cat3("build/geometry-test/shard-",h_int(i),".glb"),2);
        i=i+1;
    }
    let file=h_read("build/geometry-test/stone.vdb");
    check(h_file_size>4096 && load64(file)==0x56444220,"nonempty fog file with OpenVDB magic");
    return checked("example exports");
}
