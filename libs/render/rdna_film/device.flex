import "../../../lib/hsa.flex";
import "../../../scripts/lib/host.flex";
fn film_check(status) {if status {h_die(hsa_error());}return 0;}
fn film_memory(size) {
    let p=hsa_alloc_gpu(size);if !p {h_die(hsa_error());}return p;
}
fn film_upload(src,n) {
    let p=film_memory(n);film_check(hsa_upload(p,src,n));return p;
}
fn film_program(dir,name) {
    let p=hsa_load_hsaco_file(h_join(dir,h_cat(name,".hsaco")));
    if !p {h_die(h_cat3(name,": ",hsa_error()));}return p;
}
fn film_dispatch(mod,n,src,dst,args) {
    film_check(hsa_dispatch_3d(mod,(n+63)/64,1,1,64,1,1,0,src,dst,n,args,1));return 0;
}
