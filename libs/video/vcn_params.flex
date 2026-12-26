import "vcn_surface.flex";

// VA buffer objects are context-owned. Keep a list of the objects we
// created so an error in the middle of a batch cannot leak any of them.
fn vcn_param_array(e,kind,data,size,count) {
    let i=load64(e+152);
    if i>=16 || vcn_wide(e,"vaCreateBuffer",7,bytes_load32(e+20),kind,size,count,data,e+160+i*4,0,0,0,0) {return 0;}
    store64(e+152,i+1);return 1;
}
fn vcn_param(e,kind,data,size) {return vcn_param_array(e,kind,data,size,1);}
fn vcn_packed(e,kind,p,n) {
    let param=e+6512;let data=e+6544;
    bytes_store32(param,kind);bytes_store32(param+4,(n+4)*8);store8(param+8,1);
    vid_put32(data,1);bytes_copy(data+4,p,n);
    return vcn_param(e,25,param,28) && vcn_param(e,26,data,n+4);
}
fn vcn_release_params(e) {
    let n=load64(e+152);
    while n {
        n=n-1;vcn_va(load64(e),"vaDestroyBuffer",bytes_load32(e+160+n*4),0,0,0,0);
    }
    store64(e+152,0);return 0;
}
