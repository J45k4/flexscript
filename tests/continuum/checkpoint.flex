import "support.flex";
import "../../libs/physics/continuum/demo.flex";
import "../../libs/physics/continuum/checkpoint.flex";

fn ct_restart() {
    let source=fem_demo_new();let target=fem_demo_new();
    ft_require(source && target,"two separate arenas");
    let a=fem_demo_world(source);let b=fem_demo_world(target);
    let initial=fem_checkpoint_bytes(a);let initialData=alloc(initial);
    ft_require(fem_checkpoint(a,initialData,initial),"write intact world");
    ft_require(fem_demo_step(source,1117) && fem_breaks(a)>0,"step through rupture");
    let bytes=fem_checkpoint_bytes(a);let first=alloc(bytes);let copy=alloc(bytes);
    ft_ok(bytes>initial,"detached bodies serialized");
    ft_require(fem_checkpoint(a,first,bytes),"write checkpoint");
    ft_ok(!fem_checkpoint(a,first,bytes-1),"small destination refused");
    ft_ok(!fem_resume(b,first,bytes-1),"truncated snapshot refused");
    let order=load64(first+bytes-8);store64(first+bytes-8,fem_body_count(a));
    ft_ok(!fem_resume(b,first,bytes),"bad permutation index refused");
    store64(first+bytes-8,load64(first+bytes-288));
    ft_ok(!fem_resume(b,first,bytes),"duplicate permutation index refused");
    store64(first+bytes-8,order);
    let pos=first+320+load64(a+328)*184+fem_node_count(a)*160;
    let id=load64(pos);store64(pos,id+1);
    ft_ok(!fem_resume(b,first,bytes),"different connectivity refused");store64(pos,id);
    let ref=fem_node(b,0)+72;let saved=load64(ref);store64(ref,0);
    ft_ok(!fem_resume(b,first,bytes),"different rest geometry refused");store64(ref,saved);
    ft_require(fem_checkpoint(b,copy,initial),"invalid source leaves destination writable");
    ft_bytes_eq(initialData,copy,initial,"destination unchanged on failure");
    ft_require(fem_resume(b,first,bytes),"restore into matching topology");
    ft_ok(fem_check(b) && fem_body_count(b)==fem_body_count(a),"rigid fragment state");
    ft_require(fem_checkpoint(b,copy,bytes),"repack restored state");
    ft_bytes_eq(first,copy,bytes,"snapshot is address independent");
    ft_require(fem_demo_step(source,483) && fem_demo_step(target,483),"continue both worlds");
    bytes=fem_checkpoint_bytes(a);first=alloc(bytes);copy=alloc(bytes);
    ft_require(fem_checkpoint(a,first,bytes) && fem_checkpoint(b,copy,bytes),"repack both worlds");
    ft_bytes_eq(first,copy,bytes,"bit-identical contact order, fracture, heat and motion after restart");
    ft_require(fem_resume(b,initialData,initial),"rewind fractured world to intact state");
    ft_ok(fem_body_count(b)==1 && !fem_breaks(b) && !fem_time(b),"discard future fragments");
    ft_require(fem_checkpoint(b,copy,initial),"repack rewind");
    ft_bytes_eq(initialData,copy,initial,"rewind is exact");
    fem_demo_close(source);fem_demo_close(target);return 0;
}
fn main(argc,argv) {
    ft_init(argc,argv);
    if ft_case("FEM restart during shell rupture") {ct_restart();ft_end();}
    return ft_summary();
}
