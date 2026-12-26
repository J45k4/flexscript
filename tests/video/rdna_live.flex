// Consume a non-seekable fMP4 on stdin and compare every device picture
// and PCM block with an independent file reader. Only the test reads back.
import "../../scripts/lib/host.flex";
import "../../libs/video.flex";
import "../../libs/video/rdna.flex";

fn ql_make(path,name) {
    let codec=VIDEO_AVC;let b=0;
    if h_equal(name,"high") {codec=VIDEO_HIGH;b=4;}
    if h_equal(name,"hevc") {codec=VIDEO_HEVC;}
    if h_equal(name,"av1") {codec=VIDEO_AV1;}
    let x=video_export_create(codec,322,210,30000,1001,11,23,24,b);
    let samples=video_samples_at(23,30000,1001,48000);
    h_assert(x && video_export_audio(x,48000,2,192000,samples) &&
             video_export_file(x,path,2),"live fixture setup");
    let rgba=h_take(322*210*4);let pcm=h_take(1602*4);
    let i=0;let at=0;
    while i<23 {
        let n=video_samples_at(i+1,30000,1001,48000)-at;let j=0;
        while j<n {
            bytes_store32(pcm+j*4,((at+j)*513)&0xffffffff);j=j+1;
        }
        j=0;
        while j<322*210 {
            bytes_store32(rgba+j*4,((j+3*i)&255)|(((j/322+i)&255)<<8)|(((j/128+7*i)&255)<<16));
            j=j+1;
        }
        h_assert(video_export_pcm(x,pcm,n) && video_export_frame(x,rgba),"live picture and sound");
        at=at+n;i=i+1;
    }
    h_assert(video_export_close(x),"live fixture complete");return 0;
}
fn ql_verify(dir,path,linear,mode) {
    let s=video_live_open(0,0);let r=video_open(path);let a=video_audio_open(path);
    h_assert(s && r && a && hsa_open(),"live input");
    let format=1+linear;let bytes=video_width(r)*video_height(r)*format*4;
    let host=hsa_alloc_host(bytes);let tex=hsa_alloc_gpu(bytes);
    if mode==VIDEO_DECODE_VCN {
        let fresh=video_rdna_live_create(s,dir,format,mode,0,0);
        h_assert(fresh && !video_rdna_live_open(s,dir,format) && video_live_next(s)== -1,
                 "VCN owns live picture history");
        video_rdna_close(fresh);
    }
    let g=video_rdna_live_create(s,dir,format,mode,tex,bytes);
    h_assert(g && tex && host && !video_rdna_texture(g) && !video_rdna_eof(g) &&
             !video_rdna_seek(g,0) && !video_rdna_next(g) &&
             video_rdna_accelerated(g)==(mode!=VIDEO_DECODE_CPU),"live texture setup");
    if mode==VIDEO_DECODE_VCN {store64(load64(g+24),0x6ab115070cde5aab);}
    let scene=scene_new(1,1,1);let mat=scene_material(scene,sc_rgb(4096,4096,4096),0,1000,1);
    let lut=h_take(2048);let j=0;
    while j<256 {store64(lut+8*j,comp_srgb8_linear(j));j=j+1;}
    let frame=0;let samples=0;let event=video_rdna_live_next(g);
    while event>0 {
        if event==VIDEO_LIVE_PICTURE {
            if mode==VIDEO_DECODE_VCN {
                h_assert(load64(load64(g+24))==0x6ab115070cde5aab && video_live_next(s)== -1,
                         "VCN live direct surface and exclusive reader");
            }
            h_assert(video_rdna_index(g)==frame && video_live_pts(s)==1001*frame &&
                     video_rdna_pts(g)==video_live_pts(s) && video_rdna_texture(g)==tex &&
                     !video_live_data(s) && !video_live_bytes(s) && !video_live_rgba(s) &&
                     !load64(vl_video(s)+136),"display order and no CPU RGBA allocation");
            if !frame && linear {h_assert(video_rdna_bind(g,scene,mat),"bind live material");}
            let ref=video_read_frame(r);
            h_assert(ref && !hsa_call("hsa_memory_copy",host,tex,bytes,0,0,0),"texture readback");
            if !linear {h_assert(h_bytes(ref,host,bytes),"live RGBA8 pixels");}
            else {
                j=0;
                while j<bytes/8 {
                    let p=ref+j*4;
                    let rgb=sc_rgb(load64(lut+8*load8(p)),load64(lut+8*load8(p+1)),load64(lut+8*load8(p+2)));
                    h_assert(load64(host+8*j)==(rgb|(4096<<48)),"live linear texel");j=j+1;
                }
            }
            frame=frame+1;
        }else {
            let p=video_audio_read(a);
            h_assert(event==VIDEO_LIVE_SOUND && video_live_pts(s)==samples && p &&
                     video_live_bytes(s)==video_audio_count(a)*4 &&
                     h_bytes(p,video_live_data(s),video_live_bytes(s)),"unchanged PCM event");
            samples=samples+video_audio_count(a);
        }
        event=video_rdna_live_next(g);
    }
    h_assert(!event && !video_rdna_live_next(g) && video_rdna_eof(g) && !video_rdna_error(g) &&
             frame==video_frames(r) && samples==video_audio_samples(a) &&
             video_rdna_texture(g)==tex,"live EOF and final texture");
    if linear {h_assert(video_rdna_unbind(g,scene,mat),"unbind live material");}
    scene_drop(scene);video_rdna_close(g);hsa_free(host);hsa_free(tex);video_live_close(s);
    video_audio_close(a);video_close(r);h_print(1,"Live texture and PCM match file playback\n");
    return hsa_close();
}
fn ql_early(dir) {
    let s=video_live_open(0,0);h_assert(s && hsa_open(),"live early-close input");
    let g=video_rdna_live_create(s,dir,VIDEO_RDNA_RGBA8,VIDEO_DECODE_VCN,0,0);
    h_assert(g,"live early-close session");
    let event=video_rdna_live_next(g);
    while event==VIDEO_LIVE_SOUND {event=video_rdna_live_next(g);}
    h_assert(event==VIDEO_LIVE_PICTURE,"live first picture");
    video_rdna_close(g);
    h_assert(video_live_next(s)== -1 && !video_live_data(s) && !video_rdna_live_open(s,dir,1),
             "no forward reference recovery after early VCN teardown");
    video_live_close(s);return hsa_close();
}
fn main(argc,argv) {
    h_environment(argc,argv);
    if argc==3 && h_equal(load64(argv+8),"early") {return ql_early(load64(argv+16));}
    h_assert(argc==4 || argc==5,"rdna_live make PATH CODEC, early DIR or DIR PATH LINEAR MODE");
    let cmd=load64(argv+8);let path=load64(argv+16);let arg=load64(argv+24);
    if h_equal(cmd,"make") {return ql_make(path,arg);}
    h_assert(argc==5,"expected device mode");
    return ql_verify(cmd,path,h_number(arg),h_number(load64(argv+32)));
}
