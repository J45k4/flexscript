// Put a movie on a mesh in a moving shot. Input and output acceleration
// are independent. A surface encoder receives the finished viewport in VRAM.
import "screen.flex";
import "../../libs/video/mp4_encode.flex";
import "../../libs/video/rdna_capture.flex";
import "../../libs/video/rdna_export.flex";
import "../../libs/video/vcn.flex";

fn screen_stage(world,movie,mesh) {
    let screen=scene_material(world,sc_rgb(4096,4096,4096),0,4096,3800);
    let rim=scene_material(world,sc_rgb(450,530,650),3290,1330,0);
    let base=scene_material(world,sc_rgb(690,810,1000),2470,1600,0);
    let floor=scene_material(world,sc_rgb(230,275,350),1970,980,0);
    let wall=scene_material(world,sc_rgb(140,173,211),420,2760,0);
    let line=scene_material(world,sc_rgb(120,1800,3900),0,1000,5400);
    let x=screen_half_width(movie);let y=screen_half_height(movie);
    scene_environment(world,0,sc_rgb(114,143,183));
    scene_sun(world,-50000,47000,12000,sc_rgb(3400,3720,4096),2400,0);
    // Two soft pools of light behind the display. The screen itself
    // contributes to reflections in the path-traced version.
    scene_bulb(world,-x,52000,-44000,sc_rgb(500,1790,4096),4000,0);
    scene_bulb(world,x,36000,-44000,sc_rgb(4096,1730,630),2770,0);
    scene_box(world,wall,0,0,-103000,700000,350000,1000);
    scene_box(world,floor,0,-y-17800,0,700000,1000,700000);
    scene_box(world,base,0,-y-15300,-2000,41200,1500,14600);
    scene_box(world,base,0,-y-5900,-7500,11500,8000,2700);
    scene_box(world,rim,0,0,-2600,x+2000,y+2000,2400);
    scene_box(world,line,0,-y-1240,-100,vid_min(x,8100),170,100);
    h_assert(scene_instance(world,mesh,screen,0,0,0,65536),"video screen");
    return screen;
}

// Check device and inode so a relative path alias cannot replace the input.
fn screen_distinct(input,output) {
    let a=h_take(144);let b=h_take(144);
    if h_equal(input,"-") {
        if syscall(5,0,a,0,0,0,0) {return 0;}
    }else if syscall(4,input,a,0,0,0,0) {return 0;}
    let rc=syscall(4,output,b,0,0,0,0);
    return rc== -2 || (!rc && (load64(a)!=load64(b) || load64(a+8)!=load64(b+8)));
}
// The display demo is silent. Applications with a mixer can consume
// the PCM events here while the last texture stays bound to the mesh.
fn screen_picture(g,stream) {
    if !stream {return video_rdna_next(g);}
    let event=video_rdna_live_next(g);
    while event==VIDEO_LIVE_SOUND {event=video_rdna_live_next(g);}
    if event!=VIDEO_LIVE_PICTURE {return 0;}
    return video_rdna_texture(g);
}

fn main(argc,argv) {
    let usage="screen KERNEL_DIR INPUT|- OUTPUT.mp4|OUTPUT.mov [FIRST [COUNT [film]]] [--decoder auto|cpu|rdna|vcn] [--encoder cpu|rdna|vcn]";
    h_assert(argc>=4,usage);
    let dir=load64(argv+8);let input=load64(argv+16);let output=load64(argv+24);
    h_assert(screen_distinct(input,output),"use a separate recording path");
    let mp4=vid_mp4_suffix(output);let decoder=VIDEO_DECODE_AUTO;let encoder="cpu";
    let pos=4;
    while pos<argc && load8(load64(argv+8*pos))!=45 {pos=pos+1;}
    h_assert(pos<=7,usage);
    let opt=pos;
    while opt<argc {
        h_assert(opt+1<argc,usage);
        let name=load64(argv+8*opt);let value=load64(argv+8*opt+8);
        if h_equal(name,"--decoder") {
            if h_equal(value,"auto") {decoder=VIDEO_DECODE_AUTO;}
            else if h_equal(value,"cpu") {decoder=VIDEO_DECODE_CPU;}
            else if h_equal(value,"rdna") {decoder=VIDEO_DECODE_RDNA;}
            else if h_equal(value,"vcn") {decoder=VIDEO_DECODE_VCN;}
            else {h_die(usage);}
        }else if h_equal(name,"--encoder") {
            h_assert(mp4 && (h_equal(value,"cpu") || h_equal(value,"rdna") || h_equal(value,"vcn")),usage);
            encoder=value;
        }else {h_die(usage);}
        opt=opt+2;
    }
    let r=0;let stream=0;
    if h_equal(input,"-") {
        stream=video_live_open(0,0);h_assert(stream,"fragmented MP4 input");
        r=vl_video(stream);
    }else {r=video_open(input);}
    h_assert(r && video_decoder_ready(r),"video input");
    let first=0;if pos>=5 {first=h_number(load64(argv+32));}
    let total=video_frames(r);if stream {total=video_live_frames(stream);}
    let count=48;if total {count=vid_min(count,total-first);}
    if pos>=6 {count=h_number(load64(argv+40));}
    h_assert(count>0 && (!stream || !first) && (!total || count<=total-first),"frame range");
    let mode=RDNA_PREVIEW;
    if pos==7 {h_assert(h_equal(load64(argv+48),"film"),"expected film");mode=RDNA_FILM;}
    if !hsa_open() {h_die(hsa_error());}
    let g=0;
    if stream {g=video_rdna_live_create(stream,dir,VIDEO_RDNA_LINEAR,decoder,0,0);}
    else {g=video_rdna_create(r,dir,VIDEO_RDNA_LINEAR,decoder,0,0);}
    h_assert(g,"video kernels");
    let renderer=rdna_create(dir,mode);h_assert(renderer,"renderer kernels");
    if mode==RDNA_FILM {rdna_quality(renderer,4,1,1,4096);}
    let mesh=screen_mesh(r);let world=scene_new(7,6,3);
    h_assert(mesh && world,"screen scene");let mat=screen_stage(world,r,mesh);
    if first {h_assert(video_rdna_seek(g,first),"video seek");}
    let tex=screen_picture(g,stream);
    h_assert(tex && video_rdna_bind(g,world,mat),"first texture");
    let width=960;let height=540;
    // Record a constant-rate excerpt using the first sample's duration.
    let scale=0;
    if stream {scale=video_live_scale(stream);}
    else {scale=video_sample_duration(r,video_sample_index(r,first));}
    let out=0;let device=0;let direct=0;
    if mp4 {
        let driver=video_encoder_cpu();let arg=0;
        if h_equal(encoder,"vcn") {
            device=video_vcn_open(0,dir);h_assert(device,"VCN encoder device");
            driver=video_encoder_vcn();arg=device;
        }else if h_equal(encoder,"rdna") {driver=video_encoder_rdna();arg=dir;}
        out=video_export_open(driver,arg,VIDEO_AVC,width,height,video_timescale(r),scale,48,count,19,0);
        direct=video_export_surface_type(out)==VIDEO_SURFACE_HSA_RGBA8;
        if !out || (arg && !direct) || !video_export_file(out,output,0) {
            video_export_abort(out);video_vcn_close(device);h_die("MP4 encoder or output");
        }
    }else {out=video_mov_open(output,VIDEO_QTRLE,width,height,video_timescale(r),scale,48,count);}
    h_assert(out,"output movie");
    let capture=0;let rgba=0;
    if mp4 && !direct {capture=video_rdna_capture_open(dir,width,height);}
    if !direct && !capture {rgba=h_take(width*height*4);}
    let i=0;let ok=1;
    while i<count && ok {
        if i {ok=screen_picture(g,stream)==tex;}
        let t=32768;if count>1 {t=i*65536/(count-1);}
        let eased=((t*t>>16)*(196608-2*t))>>16;
        let x=114688-(eased*7>>1);
        let z=247000+((x*x)>>19);
        cine_look(world,x,23600+(x>>3),z,0,-6000,0,0,38300,0,0);
        if ok && (direct || capture) {
            let surface=rdna_draw_surface(renderer,world,width,height);
            if direct {ok=surface && video_export_surface(out,surface,width*height*4);}
            else {
                let yuv=video_rdna_capture_yuv(capture,surface,width*height*4);
                ok=yuv && video_export_yuv(out,yuv);
            }
        }else if ok {
            ok=rdna_draw(renderer,world,width,height,rgba,0);
            if ok && mp4 {ok=video_export_frame(out,rgba);}
            else if ok {ok=video_mov_frame(out,rgba);}
        }
        if ok {i=i+1;}
    }
    if stream && count==total && ok {
        // A declared cut may have a final audio-only fragment. Consume
        // it and verify clean EOF before publishing this recording.
        let event=video_rdna_live_next(g);
        while event==VIDEO_LIVE_SOUND {event=video_rdna_live_next(g);}
        ok=!event;
    }
    let complete=0;
    if !ok {
        if mp4 {video_export_abort(out);}else {video_mov_abort(out);}
    }else if mp4 {complete=video_export_close(out);}else {complete=video_mov_close(out);}
    video_vcn_close(device);
    video_rdna_capture_close(capture);
    video_rdna_unbind(g,world,mat);
    rdna_destroy(renderer);scene_drop(world);path_mesh_drop(mesh);
    video_rdna_close(g);
    if stream {video_live_close(stream);}else {video_close(r);}
    hsa_close();
    h_assert(complete,"incomplete recording");
    h_print(1,h_cat3(h_int(i)," frames written to ",h_cat(output,"\n")));
    return 0;
}
