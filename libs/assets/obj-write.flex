// World-space Wavefront exchange. The MTL is written next to the OBJ as
// <path>.mtl. Generated identifiers prevent name collisions or line injection.
import "output.flex";
fn ae_obj_mtl(a,w) {
    let i=1;while i<=asset_material_count(a) {
        let m=asset_material(a,i);if !ae_material_ok(m) {return 0;}
        ae_text(w,"newmtl material_");ae_int(w,i);
        ae_text(w,"\nKd ");ae_list(w,m,3,4096," ");
        ae_text(w,"\nKe ");ae_rgb(w,m,4096," ");
        ae_text(w,"\nPm ");ae_ratio(w,load64(m+24),4096);
        ae_text(w,"\nPr ");ae_ratio(w,load64(m+32),4096);
        ae_text(w,"\nd ");ae_ratio(w,load64(m+48),4096);ae_text(w,"\n\n");
        i=i+1;
    }
    return !load64(w+40);
}
fn ae_obj(a,w,mtl) {
    ae_text(w,"mtllib ");ae_text(w,mtl);ae_text(w,"\no Flexscript\n");
    let i=0;let previous=-1;
    while i<asset_count(a) {
        let t=asset_triangle(a,i);let id=load64(t+72);if !asset_material(a,id) {return 0;}
        if id!=previous {ae_text(w,"usemtl material_");ae_int(w,id);ae_char(w,10);previous=id;}
        let j=0;
        while j<3 {
            ae_text(w,"v ");ae_list(w,t+j*24,3,65536," ");
            ae_text(w,"\nvt ");ae_list(w,asset_uv(a,i,j),2,65536," ");
            ae_text(w,"\nvn ");ae_list(w,asset_normal(a,i,j),3,65536," ");ae_char(w,10);j=j+1;
        }
        ae_char(w,102);j=0;while j<3 {
            let v=i*3+j+1;ae_char(w,32);ae_int(w,v);ae_char(w,47);
            if asset_attributes(a,i)&1 {ae_int(w,v);}ae_char(w,47);ae_int(w,v);j=j+1;
        }
        if !ae_char(w,10) {return 0;}i=i+1;
    }
    return load64(w+32)<=134217728;
}
fn asset_write_obj(a,path) {
    if !asset_count(a) {return 0;}
    let pool=ax_pool();if !pool {return 0;}
    let lib=ae_suffix(pool,path,".mtl");if !lib {return ax_release(pool);}
    let i=ax_len(lib);while i && load8(lib+i-1)!=47 {i=i-1;}
    let name=lib+i;
    while load8(lib+i) {
        let c=load8(lib+i);if c<=32 || c==35 || c==58 || c==92 || c==127 {return ax_release(pool);}i=i+1;
    }
    let obj=ae_open(pool,path);let mtl=ae_open(pool,lib);
    let ok=obj && mtl && ae_obj_mtl(a,mtl) && ae_obj(a,obj,name);
    ok=ae_close(mtl,ok);ok=ae_close(obj,ok);ax_release(pool);return ok;
}
