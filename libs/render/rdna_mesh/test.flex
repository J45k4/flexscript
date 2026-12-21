import "../../../lib/hsa.flex";
import "../../../scripts/lib/host.flex";
import "builder.flex";
import "leaves.flex";
import "../path/bounds.flex";

fn check_mesh(status) {
    if status {h_die(hsa_error());}
    return 0;
}
fn mesh_upload(src,n) {
    let dst=hsa_alloc_gpu(n);
    if !dst {h_die(hsa_error());}
    check_mesh(hsa_upload(dst,src,n));
    return dst;
}
fn main(argc,argv) {
    let p=h_read(load64(argv+8));let end=p+h_file_size;
    h_assert(!mesh_build(0,65536),"count limit");
    let bad=alloc(80);
    h_assert(!mesh_build(bad,1),"invalid material");
    store64(bad+72,1);store64(bad,268435456);
    h_assert(!mesh_build(bad,1),"invalid coordinate");
    if !hsa_open() {h_die(hsa_error());}
    h_print(1,h_cat3("HSA ",hsa_device_name(),"\n"));
    h_assert(h_equal(hsa_device_name(),"gfx1201"),"requires gfx1201");
    let mod=hsa_load_hsaco_file(load64(argv+16));
    if !mod {h_die(hsa_error());}
    let args=alloc(64);let hardware=argc>3;
    while p<end {
        let n=load64(p);let rays=load64(p+8);p=p+16;
        let tree=mesh_build(p,n);
        let extent=0;let k=0;
        while k<n*80 {
            let v=load64(p+k);if k%80==72 {v=0;}if v<0 {v= -v;}
            if v>extent {extent=v;}
            k=k+8;
        }
        let leaves=0;
        if hardware && n {
            leaves=mesh_upload(mesh_leaves(p,n),n*64);
            h_assert((leaves&63)==0,"alignment");
        }
        store64(args+8,leaves);p=p+n*80;
        h_assert(tree>0,"build failed");
        let packed=0;let nodes=tree;
        if argc>4 && h_equal(load64(argv+32),"--packed") {
            packed=path_pack_mesh(tree);h_assert(packed,"packed mesh");nodes=packed;
        }
        let gpu=mesh_upload(nodes,mesh_bytes(nodes));store64(args,gpu);
        if packed {syscall(11,packed,mesh_bytes(packed),0,0,0,0);}
        let src=mesh_upload(p,rays*48);p=p+rays*48;
        let out=alloc(rays*8);let dst=mesh_upload(out,rays*8);
        check_mesh(hsa_dispatch_3d(mod,rays/64,1,1,64,1,1,0,src,dst,rays,args,1));
        check_mesh(hsa_download(out,dst,rays*8));
        let i=0;
        while i<rays {
            let got=load64(out+i*8);let ref=load64(p+i*8);
            let delta=(got&4294967295)-(ref&4294967295);
            let tolerance=0;
            // Cancellation in O - vertex scales with scene magnitude.
            if hardware {tolerance=4+(extent>>20)+((ref&4294967295)>>17);}
            if (got>>32)!=(ref>>32) || delta>tolerance || delta< -tolerance {
                h_print(2,h_cat3("Mismatch ray ",h_int(i),"\n"));
                h_die(h_cat3(h_int(load64(out+i*8))," expected ",h_int(load64(p+i*8))));
            }
            i=i+1;
        }
        p=p+rays*8;
        h_print(1,h_cat3(h_int(n)," triangles passed, ",h_cat(h_int(rays)," rays\n")));
        check_mesh(hsa_free(leaves));check_mesh(hsa_free(src));check_mesh(hsa_free(dst));check_mesh(hsa_free(gpu));
        syscall(11,tree,mesh_bytes(tree)+16*n,0,0,0,0);syscall(11,out,rays*8,0,0,0,0);
    }
    check_mesh(hsa_unload_module(mod));hsa_close();return 0;
}
