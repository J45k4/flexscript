// Verify the actual raster and path shaders, including UV direction,
// repeated texture updates, and separation of the alpha and blue lanes.
import "../../examples/video/screen.flex";
import "../../libs/video/mov.flex";
import "../../libs/video/avc_input.flex";
import "../../libs/video/rdna_capture.flex";

fn screen_pattern(frame,quadrant) {
    return (quadrant+frame)%3;
}
fn screen_movie(path) {
    // At 120 ticks per second a game tick spans 2 and a movie frame 5.
    let v=video_mov_open(path,VIDEO_QTRLE,64,40,120,5,3,3);
    h_assert(v,"screen movie");let rgba=h_take(64*40*4);
    let frame=0;
    while frame<3 {
        let i=0;
        while i<64*40 {
            let quadrant=(i%64>=32)+2*(i>=64*20);
            let ch=screen_pattern(frame,quadrant);
            bytes_store32(rgba+4*i,0xff000000|(255<<(8*ch)));
            i=i+1;
        }
        h_assert(video_mov_frame(v,rgba),"screen packet");frame=frame+1;
    }
    return video_mov_close(v);
}
fn screen_verify(d,w,rgba,ids,frame,capture) {
    h_assert(rdna_draw(d,w,160,90,rgba,ids),"screen render");
    let q=0;
    while q<4 {
        let i=160*(30+30*(q>>1))+50+60*(q&1);
        h_assert(load64(ids+8*i)==37,"video mesh visible");
        let c=screen_pattern(frame,q);let p=rgba+4*i;
        let dominant=load8(p+c);
        if dominant<100 || dominant<load8(p+(c+1)%3)+80 || dominant<load8(p+(c+2)%3)+80 {
            h_print(2,h_cat3("RGB ",h_hex(p,3),h_cat(" channel ",h_int(c))));
            h_die("wrong frame, UV or colour");
        }
        q=q+1;
    }
    // Both renderers must expose the same display image to the MP4
    // encoder as a normal readback. Repeat the deterministic exposure.
    let mark=h_mark();let n=160*90;let expected=h_take(n*3/2);
    avce_rgba(rgba,160,90,expected,160,n);
    let surface=rdna_draw_surface(d,w,160,90);
    let yuv=video_rdna_capture_yuv(capture,surface,n*4);
    h_assert(yuv && bytes_common_prefix(yuv,expected,n*3/2)==n*3/2,"display surface vs readback");
    let target=hsa_alloc_gpu(n*4);let pixels=h_take(n*4);
    h_assert(target && !rdna_draw_into(d,w,160,90,target,n*4-1) &&
             !rdna_draw_into(d,w,160,90,target+1,n*4) &&
             !rdna_draw_into(d,w,160,90,0,n*4),"invalid external target");
    h_assert(rdna_draw_into(d,w,160,90,target,n*4)==target && !hsa_download(pixels,target,n*4) &&
             h_bytes(pixels,rgba,n*4),"device destination vs RGBA readback");
    yuv=video_rdna_capture_yuv(capture,target,n*4);
    h_assert(yuv && h_bytes(yuv,expected,n*3/2),"device destination vs encoder input");
    if rdna_mode(d)==RDNA_FILM {
        h_assert(!hsa_upload(target,h_zero(pixels,n*4),n*4) && rdna_begin(d,160,90,0) && rdna_sample(d,w) &&
                 !rdna_resolve_into(d,0,0,4096,target,n*4-1) &&
                 rdna_resolve_into(d,0,0,4096,target,n*4)==target &&
                 !hsa_download(pixels,target,n*4) && h_bytes(pixels,rgba,n*4),"retry manual film resolve");
    }
    hsa_free(target);
    h_assert(rdna_draw_surface(d,w,160,90)==surface,"renderer retains its own allocation");
    h_reset(mark);return 1;
}
fn main(argc,argv) {
    h_assert(argc==4,"rdna_scene VIDEO_KERNELS RENDER_KERNELS TEMP_MOV");
    let path=load64(argv+24);h_assert(screen_movie(path),"close screen movie");
    if !hsa_open() {h_die(hsa_error());}
    let r=video_open(path);let g=video_rdna_open(r,load64(argv+8),VIDEO_RDNA_LINEAR);
    h_assert(g,"video device");
    let d=rdna_create(load64(argv+16),RDNA_PREVIEW);h_assert(d,"renderer");
    let capture=video_rdna_capture_open(load64(argv+8),160,90);h_assert(capture,"capture");
    h_assert(!rdna_draw_surface(d,0,160,90) && !rdna_resolve_surface(d,0,0,4096),"invalid draw");
    let mesh=screen_mesh(r);let w=scene_new(1,1,1);
    let mat=scene_material(w,sc_rgb(4096,4096,4096),0,4096,4096);
    scene_environment(w,0,0);
    h_assert(scene_id(scene_instance(w,mesh,mat,0,0,0,65536),37),"screen instance");
    h_assert(cine_look(w,0,0,262144,0,0,0,0,40000,0,0),"camera");
    let rgba=h_take(160*90*4);let ids=h_take(160*90*8);
    h_assert(!screen_tick(r,g,-1) && video_rdna_index(g)== -1,"before movie start");
    let tex=screen_tick(r,g,0);h_assert(tex && video_rdna_bind(g,w,mat),"bind video");
    let tick=0;
    while tick<=16 {
        let frame=vid_min(tick/5,2);
        h_assert(screen_tick(r,g,tick)==tex && video_rdna_index(g)==frame,"60 Hz playback");
        h_assert(rdna_select(d,RDNA_PREVIEW),"raster");screen_verify(d,w,rgba,ids,frame,capture);
        h_assert(rdna_select(d,RDNA_FILM) && rdna_quality(d,1,0,0,4096),"film");
        screen_verify(d,w,rgba,ids,frame,capture);tick=tick+2;
    }
    h_assert(video_rdna_eof(g) && video_rdna_seek(g,0) && video_rdna_next(g)==tex,"rewind");
    h_assert(screen_tick(r,g,11)==tex && video_rdna_index(g)==2,"catch up on a late tick");
    screen_verify(d,w,rgba,ids,2,capture);
    h_assert(rdna_select(d,RDNA_PREVIEW),"preview after rewind");screen_verify(d,w,rgba,ids,2,capture);
    h_assert(video_rdna_unbind(g,w,mat),"remove binding");
    video_rdna_capture_close(capture);
    rdna_destroy(d);scene_drop(w);path_mesh_drop(mesh);
    video_rdna_close(g);video_close(r);hsa_close();
    h_print(1,"24 fps at 60 Hz, rewind, catch-up and GPU capture passed in raster and path tracing\n");return 0;
}
