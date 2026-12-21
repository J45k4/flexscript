// Export the observatory geometry and film camera on the CPU.
import "observatory.flex";
import "../../libs/gui/labels.flex";
import "../../libs/io/atomic.flex";

fn tide_export_hall(path) {
    let w=scene_new(2048,32,1);h_assert(w,"room");
    let mat=tide_palette(w);tide_hall(w,mat);tide_disk(w,mat+3,-145,3550,40);
    let room=path_snapshot(w,0,load64(w+512));
    h_assert(room && asset_write_glb(room,path),"observatory GLB");
    h_print(2,h_cat3("Observatory triangles ",h_int(asset_count(room)),"\n"));
    asset_free(room);scene_drop(w);return 1;
}
fn tide_column(out,value) {
    store8(out,9);return out+1+label_dec(out+1,value,1);
}
fn tide_export_rail(rail,table) {
    let cam=cine_camera();h_assert(cam,"camera");
    let data=h_take(65536);let out=data;
    out=out+label_copy_text(out,"frame\tms\tex\tey\tez\trx\try\trz\tux\tuy\tuz\tfx\tfy\tfz\tlens_um\tfocus\tfstop\n",128);
    let frame=0;
    while frame<125 {
        let ms=2+frame*4;
        h_assert(cine_rig_us(cam,rail,0,ms*1000),"camera sample");
        out=out+label_dec(out,frame,1);out=tide_column(out,ms);
        let k=0;while k<96 {out=tide_column(out,load64(cam+k));k=k+8;}
        out=tide_column(out,cine__read(rail,CINE_FOCAL,ms*1000,50000));
        out=tide_column(out,load64(cam+104));
        out=tide_column(out,cine__read(rail,CINE_FSTOP,ms*1000,0));
        store8(out,10);out=out+1;frame=frame+1;
    }
    h_assert(file_atomic_save(table,data,out-data),"save camera sample table");
    cine_camera_free(cam);return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let hall=b_option(argc,argv,"--hall-glb",0);
    let table=b_option(argc,argv,"--camera",0);
    let edit=b_option(argc,argv,"--edit",0);
    h_assert(hall || table,"specify --hall-glb FILE.glb or --camera FILE.tsv");
    h_assert(!edit || table,"--edit requires --camera");
    h_assert(!hall || !table || !h_equal(hall,table),"choose distinct output paths");
    h_assert(!edit || (!h_equal(edit,table) && (!hall || !h_equal(edit,hall))),"cannot overwrite the camera rail");
    if table {
        let q=0;if edit {q=cine_load(edit);}else {q=tide_rail();}
        h_assert(q && load64(q+8)>=CINE_RIG_CHANNELS,"invalid camera rail");
        tide_export_rail(q,table);cine_sequence_free(q);
    }
    if hall {tide_export_hall(hall);}
    return 0;
}
