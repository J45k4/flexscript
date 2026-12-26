// End-to-end native video + AAC. Irregular PCM chunks deliberately cross
// hop and video boundaries, and a short B group must drain at close.
import "../../scripts/lib/host.flex";
import "../../libs/video.flex";

// Exercise the forward reader against two independent file readers. Each
// event must have identical bytes and the unshifted presentation time.
fn check_export_live(path,n,samples,rate,scale) {
    let fd=syscall(2,path,0,0,0,0,0);let s=video_live_open(fd,0);
    let v=video_open(path);let a=video_audio_open(path);
    h_assert(s && v && a && video_live_width(s)==82 && video_live_height(s)==46 &&
             video_live_codec(s)==video_codec(v) && video_live_depth(s)==8 &&
             video_live_rate(s)==rate && video_live_scale(s)==scale &&
             video_live_audio_rate(s)==44100 && video_live_channels(s)==2,"live configuration");
    let frame=0;let at=0;let event=video_live_next(s);
    while event>0 {
        let p=video_live_data(s);let bytes=video_live_bytes(s);
        if event==VIDEO_LIVE_PICTURE {
            let ref=video_read_yuv(v);
            h_assert(frame<n && video_live_timescale(s)==rate && video_live_pts(s)==frame*scale &&
                     p && ref && bytes==video_yuv_bytes(v) && h_bytes(p,ref,bytes) &&
                     video_live_rgba(s),"live presentation order");
            frame=frame+1;
        }else {
            let ref=video_audio_read(a);
            h_assert(event==VIDEO_LIVE_SOUND && video_live_timescale(s)==44100 && video_live_pts(s)==at &&
                     p && ref && bytes==video_audio_count(a)*4 && h_bytes(p,ref,bytes) &&
                     !video_live_rgba(s),"live audio priming and tail");
            at=at+bytes/4;
        }
        event=video_live_next(s);
    }
    h_assert(!event && !video_live_next(s) && !video_live_data(s) && frame==n && at==samples,"clean live EOF");
    video_close(v);video_audio_close(a);video_live_close(s);
    h_assert(!syscall(3,fd,0,0,0,0,0),"borrowed file descriptor");return 1;
}

fn check_export_read(path,codec,n,samples,rate,scale) {
    let v=video_open(path);let a=video_audio_open(path);
    h_assert(v && a && video_frames(v)==n && video_duration(v)==n*scale &&
             video_timescale(v)==rate && video_audio_samples(a)==samples,"combined duration");
    h_assert((video_codec(v)==VIDEO_HEVC)==(codec==VIDEO_HEVC),"video codec");
    if codec==VIDEO_HIGH {h_assert(load8(video_config(v)+1)==100,"High configuration");}
    let i=0;let reordered=0;let start=video_frame_pts(v,0);
    while i<n {
        h_assert(video_read_yuv(v) && video_frame_pts(v,i)==start+i*scale,"display timestamp");
        if i!=video_sample_index(v,i) {reordered=1;}i=i+1;
    }
    h_assert(reordered==(codec==VIDEO_HIGH) && !video_read_yuv(v),"picture reordering");
    h_assert(video_seek(v,n-1) && video_read_frame(v),"final picture");
    let sum=0;
    while video_audio_position(a)<samples {
        let p=video_audio_read(a);h_assert(p,"audio decode");
        let j=0;while j<video_audio_count(a)*4 {sum=sum+load8(p+j);j=j+1;}
    }
    h_assert(sum>0 && video_audio_position(a)==samples && !video_audio_read(a),"PCM length");
    h_assert(video_audio_seek(a,samples-1) && video_audio_read(a) && video_audio_count(a)==1,"audio seek");
    video_close(v);video_audio_close(a);return 1;
}
fn check_export_movie(path,codec,fragment,known,slots) {
    let n=14;let rate=30000;let scale=1001;
    let samples=video_samples_at(n,rate,scale,44100);
    let bframes=0;if codec==VIDEO_HIGH {bframes=3;}
    let x=video_export_create(codec,82,46,rate,scale,8,n*known,22,bframes);
    h_assert(x && video_export_threads(x,1) && video_export_audio(x,44100,2,160000,samples*known) &&
             video_export_file(x,path,fragment) && !video_export_file(x,path,0),"combined setup");
    let frame=h_take(82*46*4);let pcm=h_take(1500*4);
    let i=0;let count=0;let queue=0;
    while i<n {
        if i==2 && slots {
            queue=video_export_queue(x,slots);
            h_assert(queue && !video_export_queue(x,1) && !video_export_frame(x,frame) &&
                     !video_export_pcm(x,pcm,1) && !video_export_finish(x) && !video_export_close(x),
                     "exclusive export queue");
        }
        let end=video_samples_at(i+1,rate,scale,44100);let j=0;
        while j<end-count {
            let at=count+j;let value=((at*421)&32767)-16384;
            bytes_store32(pcm+j*4,(value&65535)|((-value)<<16));j=j+1;
        }
        if queue {
            h_assert(video_async_samples(queue)==j && video_async_pcm_wait(queue,pcm,1)==1 &&
                     video_async_samples(queue)==j-1 && video_async_pcm(queue,pcm+4,j-1)==1 &&
                     !video_async_samples(queue),"staged PCM input");
            bytes_fill(pcm,0,j*4);
        }else {h_assert(video_export_pcm(x,pcm,1) && video_export_pcm(x,pcm+4,j-1),"PCM input");}
        j=0;
        while j<82*46 {
            bytes_store32(frame+j*4,((j+7*i)&255)|(((j/82)*5)<<8)|((31+7*i)<<16));j=j+1;
        }
        if queue {h_assert(video_async_frame_wait(queue,frame)==1,"queued frame");}
        else {h_assert(video_export_frame(x,frame),"frame encode");}
        i=i+1;count=end;
    }
    if queue {h_assert(video_async_close(queue),"queue drain");}
    h_assert(video_export_finish(x) && video_export_packets(x)==n &&
             video_export_frames(x)==n && video_export_close(x),"movie drain");
    if fragment {check_export_live(path,n,samples,rate,scale);}
    return check_export_read(path,codec,n,samples,rate,scale);
}
fn check_export_modes(path,codec,fragment,known) {
    check_export_movie(path,codec,fragment,known,0);
    let reference=h_read(path);let size=h_file_size;
    check_export_movie(path,codec,fragment,known,1+known);
    let queued=h_read(path);
    h_assert(size==h_file_size && h_bytes(reference,queued,size),"queued A/V changed the movie");return 1;
}
fn check_export_errors(path) {
    h_assert(!video_export_create(VIDEO_AVC,32,32,30,1,16,1,21,2) &&
             !video_export_create(VIDEO_HIGH,32,32,30,1,16,1,21,9),"invalid B-frame cap");
    let x=video_export_create(VIDEO_AVC,32,32,30,1,16,1,21,0);
    h_assert(x && !video_export_wav(x,"",0) && video_export_audio(x,48000,1,64000,128) &&
             !video_export_annexb(x,path) && video_export_file(x,path,0),"raw audio guard");
    let frame=h_zero(h_take(4096),4096);
    h_assert(video_export_frame(x,frame) && video_export_pcm(x,frame,127) &&
             !video_export_close(x),"short audio must fail");
    x=video_export_create(VIDEO_HEVC,32,32,30,1,16,0,21,0);
    h_assert(x && video_export_file(x,path,1) && video_export_frame(x,frame) &&
             !video_export_frame(x,0) && !video_export_close(x),"frame error must stick");
    let i=0;let pcm=h_zero(h_take(3200),3200);
    while i<3 {
        x=video_export_create(VIDEO_AVC,32,32,30,1,16,0,21,0);
        h_assert(x && video_export_audio(x,48000,1,64000,0) && video_export_file(x,path,0),"queue error setup");
        let a=video_export_queue(x,1);
        h_assert(a && video_async_pcm_wait(a,pcm,1600)==1 && video_async_frame_wait(a,frame)==1 &&
                 video_async_flush(a),"valid prefix");
        if !i {h_assert(video_async_pcm(a,pcm,1601)== -1,"too much PCM");}
        if i==1 {h_assert(video_async_frame(a,frame)== -1,"missing PCM");}
        if i==2 {h_assert(video_async_pcm(a,pcm,799)==1,"partial PCM");}
        h_assert(!video_async_close(a) && !video_export_close(x),"queue failure blocks publication");
        i=i+1;
    }
    return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(argc==2,"export scratch.mp4");let path=load64(argv+8);
    h_assert(video_samples_at(600,24,1,48000)==1200000 &&
             video_samples_at(14,30000,1001,44100)==20601 &&
             video_samples_at(1000032,50000,5000,48000)==4800153600 &&
             video_samples_at(VID_STREAM_FRAMES,1,4294967295,768000)== -1,"absolute clock");
    check_export_modes(path,VIDEO_AVC,0,1);check_export_modes(path,VIDEO_HIGH,0,0);
    check_export_modes(path,VIDEO_HEVC,3,1);check_export_modes(path,VIDEO_AVC,4,0);
    check_export_modes(path,VIDEO_HEVC,0,0);check_export_modes(path,VIDEO_HIGH,2,1);
    check_export_errors(path);
    check_export_read(path,VIDEO_HIGH,14,20601,30000,1001);
    return 0;
}
