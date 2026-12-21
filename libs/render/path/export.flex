import "renderer.flex";
import "../../compositor/compositor.flex";
import "../../compositor/png.flex";
fn path_png(path,p,w,h) {return comp_png(path,p,w,h);}
fn path_mattes(ids,ranks,bytes,samples) {
    let i=0;
    while i<bytes {
        let a=0;let b=0;let j=0;
        while j<4 {
            let v=load64(ranks+i+j*bytes);
            if v>a {b=a;a=v;}else if v>b {b=v;}j=j+1;
        }
        store64(ids+i,a&4294967295);store64(ranks+i,(a>>32)*4096/samples);
        store64(ranks+i+bytes,b&4294967295);store64(ranks+i+2*bytes,(b>>32)*4096/samples);
        i=i+8;
    }
    return 1;
}
fn path_exr(c,path) {return path_exr_write(c,path,COMP_REC709,COMP_EXR_NONE);}
fn path_exr_write(c,path,space,compression) {
    if !c || !path || !load64(c+520) || !load64(c+80) || !load64(c+88) {return 0;}
    let w=load64(c+80);let h=load64(c+88);let bytes=w*h*8;
    let tmp=alloc(bytes*13);if tmp<=0 {return 0;}
    film_check(hsa_download(tmp,load64(c+48),bytes));film_check(hsa_download(tmp+bytes,load64(c+32),bytes*12));
    let file=comp_exr_create(w,h,space);
    let rank=tmp+9*bytes;let ids=tmp+4*bytes;
    let direct=tmp+7*bytes;let indirect=tmp+8*bytes;
    path_mattes(ids,rank,bytes,load64(c+520));
    if space==COMP_ACESCG {
        h_assert(comp_colorspace(w,h,tmp,tmp,COMP_REC709,space) && comp_colorspace(w,h,tmp+bytes*3,tmp+bytes*3,COMP_REC709,space)
            && comp_colorspace(w,h,direct,direct,COMP_REC709,space) && comp_colorspace(w,h,indirect,indirect,COMP_REC709,space),"ACEScg planes");
    }
    let ok=file && comp_exr_compression(file,compression) && comp_exr_passes(file,tmp,tmp+bytes,tmp+2*bytes,tmp+3*bytes,0,tmp+5*bytes)
        && comp_exr_names(file,load64(c+640),load64(c+648))
        && comp_exr_objects(file,ids,rank,rank+bytes,rank+2*bytes)
        && comp_exr_add(file,"Material.ID",tmp+6*bytes,COMP_EXR_UINT)
        && comp_exr_add(file,"Direct.R",direct,COMP_EXR_R)
        && comp_exr_add(file,"Direct.G",direct,COMP_EXR_G)
        && comp_exr_add(file,"Direct.B",direct,COMP_EXR_B)
        && comp_exr_add(file,"Indirect.R",indirect,COMP_EXR_R)
        && comp_exr_add(file,"Indirect.G",indirect,COMP_EXR_G)
        && comp_exr_add(file,"Indirect.B",indirect,COMP_EXR_B)
        && comp_exr_write(file,path);
    if file {comp_exr_free(file);}
    syscall(11,tmp,bytes*13,0,0,0,0);return ok;
}
