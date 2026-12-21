// Generate an editable, relocatable project from the same clock, materials
// and film rig as the shot. This command runs on the CPU without opening HSA.
import "observatory.flex";
import "../../libs/studio/files.flex";
import "../../libs/studio/rig.flex";

fn tide_studio_name(s,id,label) {
    h_assert(id,"add track");
    bytes_fill(stu_name(s,id),0,32);label_copy_text(stu_name(s,id),label,32);return id;
}
fn tide_studio_light(s,name,x,y,z,r,g,b,power,type,radius) {
    let id=tide_studio_name(s,stu_add(s,3),name);let p=stu_pose(s,id);
    sc_v(p+8,x,y,z);sc_v(p+80,r,g,b);store64(p+120,power);
    h_assert(stu_apply(s,id) && studio_light(s,id,type,radius),"light");return id;
}
fn tide_studio_hall(path) {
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
fn tide_studio_rail(s,rail,table) {
    let cam=cine_camera();h_assert(cam,"camera");
    let data=h_take(65536);let out=data;
    out=out+label_copy_text(out,"frame\tms\tex\tey\tez\trx\try\trz\tux\tuy\tuz\tfx\tfy\tfz\tlens_um\tfocus\tfstop\n",128);
    let frame=0;
    while frame<125 {
        let ms=2+frame*4;studio_seek(s,stu_frame_time(frame));
        h_assert(studio_rig_pose(s,rail,0,ms*1000,270000) && stu_key_put(s,0),"film key");
        h_assert(cine_rig_us(cam,rail,0,ms*1000),"camera sample");
        out=out+label_dec(out,frame,1);out=tide_column(out,ms);
        let k=0;while k<96 {out=tide_column(out,load64(cam+k));k=k+8;}
        out=tide_column(out,cine__read(rail,CINE_FOCAL,ms*1000,50000));
        out=tide_column(out,load64(cam+104));
        out=tide_column(out,cine__read(rail,CINE_FSTOP,ms*1000,0));
        store8(out,10);out=out+1;frame=frame+1;
    }
    if table {h_assert(file_atomic_save(table,data,out-data),"save camera sample table");}
    cine_camera_free(cam);return 1;
}
fn tide_document(s,rail,table,photons) {
    store64(stu_doc(s)+16,0);store64(stu_doc(s)+24,stu_frame_time(125));
    h_assert(studio_environment(s,1,116,167,245,260),"environment");
    tide_studio_name(s,studio_attach(s,"Case.glb",-1),"Clock case");
    let globe=tide_studio_name(s,studio_attach(s,"Meridian.glb",-1),"Meridian");
    let p=stu_pose(s,globe);store64(p+16,tide_q(349));store64(p+40,337000+2*120);store64(p+48,-230000);
    h_assert(stu_key_put(s,globe),"globe rotation");studio_seek(s,stu_frame_time(124));
    store64(p+40,337000+498*120);h_assert(stu_key_put(s,globe),"globe rotation");
    let water=tide_studio_name(s,studio_attach(s,"water.abc",0),"Water");
    h_assert(studio_link_material(s,water,1,2940,3960,4096,0,165,0,4020,5460),"glass");
    let brass=tide_studio_name(s,studio_attach(s,"grains.abc",0),"Grains");
    h_assert(studio_link_material(s,brass,1,3250,1695,636,4070,710,0,0,6144) &&
        studio_link_material(s,brass,2,530,250,109,3800,1720,0,0,6144),"brass");
    let silk=tide_studio_name(s,studio_attach(s,"silk.abc",0),"Silk");
    h_assert(studio_link_material(s,silk,1,30,148,368,210,2950,0,0,6144) &&
        studio_link_material(s,silk,2,670,351,142,2300,2190,0,0,6144),"silk");
    tide_studio_name(s,studio_attach(s,"Observatory.glb",-1),"Observatory");
    let sun=tide_studio_light(s,"Key light",tide_q(-690),tide_q(760),tide_q(-400),4096,3000,1640,12300,2,1740);
    h_assert(studio_photons(s,sun,0,tide_q(349),0,tide_q(830),tide_q(31),photons,6),"caustics");
    tide_studio_light(s,"Blue rim",tide_q(980),tide_q(1630),tide_q(-540),1130,2690,4096,15950,1,tide_q(195));
    tide_studio_light(s,"Warm fill",tide_q(-1370),tide_q(1040),tide_q(1550),4096,3260,2180,11400,1,tide_q(325));
    tide_studio_rail(s,rail,table);
    studio_seek(s,stu_frame_time(65));store64(s+8,water);stu_reset_history(s);return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    STU_LINK_ENABLED=1;STU_MESH_ENABLED=1;STU_OPTICS_ENABLED=1;
    let path=b_option(argc,argv,"--output",0);h_assert(path,"specify --output FILE.studio");
    let hall=b_option(argc,argv,"--hall-glb",0);
    if hall {tide_studio_hall(hall);}
    let q=0;let edit=b_option(argc,argv,"--edit",0);
    if edit {q=cine_load(edit);}else {q=tide_rail();}
    let s=studio_new();h_assert(q && s,"sequence or studio");
    let photons=h_number(b_option(argc,argv,"--photons","32768"));
    h_assert(tide_document(s,q,b_option(argc,argv,"--camera",0),photons) && studio_save(s,path),"save studio scene");
    studio_free(s);cine_sequence_free(q);return 0;
}
