// A bound pair of solvers plus the rupture history, remaining chamber
// impulse, and cumulative heat transfer. Hosts can append shot-specific
// state after this fixed schema without serializing native pointers.
import "coupled.flex";
import "continuum/checkpoint.flex";
import "fluids/checkpoint.flex";

fn coupled_checkpoint_bytes(b) {
    if !b {return 0;}
    return 176+40*load64(b+48)+fem_checkpoint_bytes(load64(b))+gas_checkpoint_bytes(load64(b+8));
}
fn coupled_checkpoint(b,dst,bytes) {
    if !b || dst<=0 || bytes!=coupled_checkpoint_bytes(b) {return 0;}
    let f=load64(b);let g=load64(b+8);let n=load64(b+48);
    let size=fem_checkpoint_bytes(f);let grid=gas_checkpoint_bytes(g);
    store64(dst,0x315846434c584c46);store64(dst+8,bytes);
    store64(dst+16,n);store64(dst+24,size);store64(dst+32,grid);
    bytes_copy(dst+40,b+16,32);bytes_copy(dst+72,b+88,104);
    bytes_copy(dst+176,coupled_events(b),n*40);
    let p=dst+176+n*40;
    return fem_checkpoint(f,p,size) && gas_checkpoint(g,p+size,grid);
}
fn coupled_resume(b,src,bytes) {
    if !b || src<=0 || bytes<176 || load64(src)!=0x315846434c584c46 || load64(src+8)!=bytes ||
       load64(src+16)!=load64(b+48) || bytes_common_prefix(b+16,src+40,32)!=32 ||
       bytes_common_prefix(b+136,src+120,48)!=48 {return 0;}
    let n=load64(src+16);let size=load64(src+24);let grid=load64(src+32);
    if size<320 || size>bytes || grid!=gas_checkpoint_bytes(load64(b+8)) ||
       176+n*40+size+grid!=bytes || load64(src+72)<0 || load64(src+80)<0 ||
       load64(src+80)>n || !fem_nonnegative(load64(src+168)) {return 0;}
    let p=src+176;let i=0;let count=0;let first=0;
    while i<n {
        let t=load64(p);
        if t<0 || t>load64(src+72) {return 0;}
        if t {count=count+1;if !first || t<first {first=t;}}
        p=p+40;i=i+1;
    }
    if count!=load64(src+80) || first!=load64(src+88) ||
       !fem_can_resume(load64(b),p,size) || !gas_resume(load64(b+8),p+size,grid) {return 0;}
    fem_restore_validated(load64(b),p);
    bytes_copy(b+88,src+72,104);bytes_copy(coupled_events(b),src+176,n*40);
    return 1;
}
