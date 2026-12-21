import "export.flex";
// Host-side linear finishing between denoising and the display transform.
// History is stored before grading. A cut token change drops the history.
// The renderer stays entirely on the device unless this bridge is enabled.
fn path_look_create(w,h,history,object,gain,saturation,contrast,cube) {
    if w<1 || h<1 || w>8192 || h>8192 || w*h>16777216 || history<0 || history>4096 ||
       object<0 || object>4294967295 || gain<0 || gain>65535 || saturation<0 || saturation>16384 ||
       contrast<0 || contrast>16384 {return 0;}
    let plane=w*h*8;let size=128+8*plane;
    if object {size=size+5*plane;}
    let p=alloc(size);if p<=0 {return 0;}
    sc_v(p,size,w,h);sc_v(p+24,history,object,gain);
    store64(p+48,saturation);store64(p+56,contrast);
    if cube {
        let lut=comp_lut_load(cube);if !lut {syscall(11,p,size,0,0,0,0);return 0;}
        store64(p+64,lut);
    }
    return p;
}
fn path_look_drop(p) {
    if p {
        if load64(p+64) {comp_lut_free(load64(p+64));}
        syscall(11,p,load64(p),0,0,0,0);
    }
    return 0;
}
fn path_look_reset(p) {if p {store64(p+72,0);}return 1;}
fn path_look_apply(p,c,cut) {
    if !p || !c || !load64(c+520) || load64(p+8)!=load64(c+80) || load64(p+16)!=load64(c+88) {return 0;}
    let w=load64(p+8);let h=load64(p+16);let bytes=w*h*8;
    let previous=p+128;let oldZ=previous+bytes;let oldId=oldZ+bytes;
    let current=oldId+bytes;let depth=current+bytes;let ids=depth+bytes;let motion=ids+bytes;
    let result=motion+bytes;let aov=load64(c+32);
    film_check(hsa_download(current,load64(c+48),bytes));
    if load64(p+24) {
        film_check(hsa_download(depth,aov,bytes));film_check(hsa_download(ids,aov+3*bytes,2*bytes));
        let weight=load64(p+24);if !load64(p+72) || cut!=load64(p+80) {weight=0;}
        if !comp_temporal(w,h,current,previous,motion,depth,oldZ,ids,oldId,result,weight,180) {return 0;}
        bytes_copy(previous,result,bytes);bytes_copy(oldZ,depth,bytes);bytes_copy(oldId,ids,bytes);
        store64(p+72,1);store64(p+80,cut);bytes_copy(current,result,bytes);
    }
    let g=comp_graph_create(w,h,14);if !g {return 0;}
    let base=comp_graph_source(g,COMP_RGB,current);let node=base;
    if load64(p+32) {
        let first=result+bytes;let ranks=first+bytes;
        film_check(hsa_download(ranks,aov+8*bytes,4*bytes));
        path_mattes(first,ranks,bytes,load64(c+520));
        let mask=comp_node_object_mask(g,comp_graph_source(g,COMP_IDS,first),
            comp_graph_source(g,COMP_MASK,ranks),comp_graph_source(g,COMP_IDS,ranks+bytes),
            comp_graph_source(g,COMP_MASK,ranks+2*bytes),load64(p+32));
        let lift=comp_node_exposure(g,base,load64(p+40));
        node=comp_node_mix(g,base,lift,mask,4096,COMP_OVER);
    }
    if load64(p+48)!=4096 || load64(p+56)!=4096 {
        node=comp_node_grade(g,node,0x100010001000,0,load64(p+48),load64(p+56),737);
    }
    if load64(p+64) {node=comp_node_lut(g,node,load64(p+64));}
    let ok=node && comp_graph_run(g,node,result);
    if ok {film_check(hsa_upload(load64(c+48),result,bytes));}
    comp_graph_free(g);return ok;
}
