import "../../libs/render/raster/raster.flex";
import "../../libs/render/path/renderer.flex";
import "../../libs/cinema/camera.flex";

// Interleave the two renderers on a single world, using the same HSA queue.
// A path sample at the pixel centre is an independent visibility reference.
fn shared_world(w) {
    let a=scene_material(w,sc_rgb(4096,240,100),0,1000,0);
    let b=scene_material(w,sc_rgb(270,3410,670),0,1000,0);
    let d=scene_material(w,sc_rgb(285,610,3890),0,1000,0);
    scene_sun(w,42000,63000,25000,sc_rgb(4096,4096,4096),5100,0);
    scene_sphere(w,a,-2*65536,0,0,49000);
    scene_rotate(scene_box(w,b,0,0,0,49000,57000,49000),230000,540000,186000);
    scene_rotate(scene_cylinder(w,d,2*65536,0,0,40000,67000),530000,0,350000);
    let tri=h_take(80);sc_v(tri,-65536,-65536,0);sc_v(tri+24,0,65536,0);
    sc_v(tri+48,65536,-65536,0);store64(tri+72,b);
    let mesh=path_mesh(tri,1,0);h_assert(mesh,"shared mesh");
    let o=scene_instance(w,mesh,0,0,90000,0,36000);store64(o+16,9834109);
    return mesh;
}
fn shared_neighbor(data,width,i,id) {
    let j= -1;
    while j<=1 {
        let k= -1;
        while k<=1 {
            if load64(data+(i+j*width+k)*8)==id {return 1;}k=k+1;
        }
        j=j+1;
    }
    return 0;
}
fn main(argc,argv) {
    h_assert(argc==2 && hsa_open(),"HSA and kernel directory required");
    let dir=h_cat(load64(argv+8),"/");
    let c=raster_create(dir);let path=path_create(dir);
    h_assert(c && path,"renderer contexts");
    let w=scene_new(8,8,2);let mesh=shared_world(w);
    let width=384;let height=216;let n=width*height;
    let a=alloc(n*8);let b=alloc(n*8);let rgba=alloc(n*4);let copy=alloc(load64(w+552));
    let frame=0;let differences=0;
    while frame<3 {
        cine_look(w,frame*41360,10000+frame*5000,5*65536,0,12000,0,frame*47000,23500,0,0);
        if frame==1 {scene_lens(w,13000,2100);}
        if frame==2 {scene_lens(w,-11000,2650);}
        path_begin(path,w,width,height);
        let bytes=load64(w+552);bytes_copy(copy,w,bytes);
        h_assert(raster_render(c,w,width,height,rgba,a),"interleaved raster");
        h_assert(bytes_common_prefix(copy,w,bytes)==bytes,"raster altered shared world");
        path_sample(path,0,0,1);
        film_check(hsa_download(b,load64(path+32)+3*n*8,n*8));
        let i=0;let mask=0;
        while i<n {
            let from=load64(a+i*8);let ref=load64(b+i*8);
            if from==9834109 {mask=mask|16;}else if from>=0 && from<=3 {mask=mask|(1<<from);}
            if ref!=from {
                h_assert(i>=width && i<n-width && i%width>0 && i%width<width-1,"unexpected edge hit");
                h_assert(shared_neighbor(a,width,i,ref) && shared_neighbor(b,width,i,from),"interior picking mismatch");
                differences=differences+1;
            }
            i=i+1;
        }
        h_assert(mask==31,"all four IDs and sky visible");
        frame=frame+1;
    }
    h_assert(differences<3*n/500,"excessive silhouette disagreement");
    h_print(1,h_cat3("Shared world passed across 248832 pixels, ",h_int(differences)," silhouette differences.\n"));
    path_mesh_drop(mesh);scene_drop(w);raster_destroy(c);path_destroy(path);hsa_close();return 0;
}
