import "../../libs/render/raster/raster.flex";
import "../../libs/render/path/host.flex";
import "../../libs/cinema/camera.flex";
import "../../libs/image/codecs.flex";
import "../../examples/orbit/station.flex";

// Reproducible warm-frame latency. Time from entry to raster_render through
// availability of both ordinary host outputs, including all HSA waits.
fn rb_time(p) {
    syscall(228,1,p,0,0,0,0);return load64(p)*1000000000+load64(p+8);
}
fn rb_save(dir,name,rgba,width,height) {
    let ctx=image_context();let im=image_create(ctx,width,height,1);
    h_assert(im,image_error(ctx));bytes_copy(image_pixels(im),rgba,width*height*4);
    let png=image_encode_png(ctx,im);h_assert(png,image_error(ctx));
    h_save_bytes(h_join(dir,h_cat(name,".png")),image_blob_data(png),image_blob_size(png),420);
    image_blob_free(png);image_free(im);image_context_free(ctx);return 0;
}
fn rb_station(w) {
    scene_reset(w);scene_planet(w,54000,-30400,-59400,47200,-43100,8200,-50400);
    scene_sun(w,-43100,8200,-50400,sc_rgb(4096,2990,1870),20800,1024);
    scene_sun(w,33000,29100,44000,sc_rgb(1550,2440,4096),4800,0);
    orb_station(w,-3370,115,-1450,0,1);return 0;
}
// A 128 x 48 torus with interpolated normals, UVs and two materials. The
// three independently rotated instances borrow the same path_mesh handle.
fn rb_point(p,i,j,lut) {
    let h=lut+(i%128)*16;let v=lut+2048+(j%48)*16;
    let a=load64(h);let b=load64(h+8);let c=load64(v);let d=load64(v+8);
    let radius=mm(1670)+(mm(112)*c>>16);
    sc_v(p,radius*a>>16,mm(112)*d>>16,radius*b>>16);
    sc_v(p+24,c*a>>16,d,c*b>>16);
    store64(p+48,i*65536/128);store64(p+56,j*65536/48);return p;
}
fn rb_triangle(tri,attr,a,b,c,id) {
    sc_words(tri,a,24);sc_words(tri+24,b,24);sc_words(tri+48,c,24);store64(tri+72,id);
    sc_words(attr,a+24,24);sc_words(attr+24,b+24,24);sc_words(attr+48,c+24,24);
    sc_words(attr+72,a+48,16);sc_words(attr+88,b+48,16);sc_words(attr+104,c+48,16);
    return 0;
}
fn rb_ring() {
    let mark=h_mark();let lut=h_take(176*16);let i=0;
    while i<176 {
        let angle=i*6283185/128;
        if i>=128 {angle=(i-128)*6283185/48;}
        store64(lut+i*16,sc_cos(angle));store64(lut+i*16+8,sc_sin(angle));i=i+1;
    }
    let p=h_take(256);let pos=h_take(12288*80);let attr=h_take(12288*128);
    i=0;let k=0;
    while i<128 {
        let j=0;
        while j<48 {
            let a=rb_point(p,i,j,lut);let b=rb_point(p+64,i+1,j,lut);
            let d=rb_point(p+128,i,j+1,lut);let e=rb_point(p+192,i+1,j+1,lut);
            let id=1;if (i&15)==0 || j==11 || j==12 {id=2;}
            rb_triangle(pos+k*80,attr+k*128,a,b,e,id);k=k+1;
            rb_triangle(pos+k*80,attr+k*128,a,e,d,id);k=k+1;
            j=j+1;
        }
        i=i+1;
    }
    let m=path_mesh(pos,k,attr);h_reset(mark);h_assert(m,"benchmark torus mesh");return m;
}
fn rb_sculpture(w) {
    scene_reset(w);
    scene_environment(w,1,sc_rgb(1530,2140,2990));
    scene_sun(w,-50000,55000,42000,sc_rgb(4096,3540,3080),6300,0);
    scene_sun(w,0,20000,-65536,sc_rgb(1520,3190,4096),5600,0);
    scene_bulb(w,mm(1350),mm(1400),mm(1200),sc_rgb(4096,1260,340),11700,mm(100));
    scene_material(w,sc_rgb(3850,2600,1060),3350,1320,0);
    scene_material(w,sc_rgb(1050,3520,4096),0,1000,8800);
    let charcoal=scene_material(w,sc_rgb(430,640,810),2900,1450,0);
    let orange=scene_material(w,sc_rgb(3960,520,82),350,1550,0);
    let floor=scene_material(w,sc_rgb(470,615,850),1750,2480,0);
    scene_finish(w,floor,2,78000);
    let mesh=rb_ring();
    scene_rotate(scene_instance(w,mesh,0,0,mm(2100),0,65536),1230000,480000,-170000);
    scene_rotate(scene_instance(w,mesh,0,0,mm(2100),0,50240),-840000,1100000,600000);
    scene_rotate(scene_instance(w,mesh,0,0,mm(2100),0,37888),310000,270000,276000);
    scene_sphere(w,orange,0,mm(2100),0,mm(580));
    scene_cylinder(w,charcoal,0,mm(90),0,mm(1040),mm(90));
    scene_cylinder(w,2,0,mm(185),0,mm(995),mm(9));
    scene_cylinder(w,charcoal,0,mm(230),0,mm(975),mm(34));
    scene_cylinder(w,charcoal,0,mm(410),0,mm(300),mm(147));
    scene_box(w,floor,0,mm(-90),0,mm(42000),mm(90),mm(42000));
    return mesh;
}
fn rb_camera(w,station,i) {
    if station {return cine_look(w,mm(1650+i*10),mm(1020),mm(12400),0,mm(-240),0,83000,25700,0,0);}
    return cine_look(w,mm(2400+i*12),mm(3250),mm(7150),0,mm(1970),0,0,37000,0,0);
}
fn rb_measure(c,w,station,width,height,rgba,ids,dir,save) {
    let times=h_take(21*8);let clock=h_take(16);let iteration= -3;
    while iteration<21 {
        h_assert(rb_camera(w,station,iteration),"benchmark camera");
        let start=rb_time(clock);
        let ok=raster_render(c,w,width,height,rgba,ids);
        let ns=rb_time(clock)-start;
        h_assert(ok,"benchmark render failed");
        if iteration>=0 {
            let k=iteration;
            while k>0 && load64(times+(k-1)*8)>ns {store64(times+k*8,load64(times+(k-1)*8));k=k-1;}
            store64(times+k*8,ns);
        }
        iteration=iteration+1;
    }
    let name="rings";if station {name="station";}
    h_print(1,h_cat(name," "));h_print(1,h_cat3(h_int(width),"x",h_int(height)));
    h_print(1,h_cat3("   objects ",h_int(load64(w+512)),"   triangles "));
    h_print(1,h_int(load64(c+336)));
    h_print(1,h_cat3("   median ",h_int(load64(times+80)/1000)," us"));
    h_print(1,h_cat3("   p95 ",h_int(load64(times+152)/1000)," us\n"));
    if save {rb_save(dir,name,rgba,width,height);}
    return 0;
}
fn main(argc,argv) {
    h_assert(argc==2 || argc==3,"pass the kernel directory and optional --save");
    let dir=load64(argv+8);let save=argc==3 && h_equal(load64(argv+16),"--save");
    h_assert(hsa_open(),"HSA required");let c=raster_create(dir);h_assert(c,"raster context");
    let w=scene_new(16384,128,16);let rgba=alloc(1920*1080*4);let ids=alloc(1920*1080*8);
    h_print(1,h_cat3("GPU ",hsa_device_name(),", 3 warm-ups then 21 changing-camera frames with IDs\n"));
    rb_station(w);
    rb_measure(c,w,1,960,400,rgba,ids,dir,save);
    rb_measure(c,w,1,1920,1080,rgba,ids,dir,0);
    let mesh=rb_sculpture(w);
    rb_measure(c,w,0,960,600,rgba,ids,dir,save);
    rb_measure(c,w,0,1920,1080,rgba,ids,dir,0);
    path_mesh_drop(mesh);scene_drop(w);raster_destroy(c);hsa_close();return 0;
}
