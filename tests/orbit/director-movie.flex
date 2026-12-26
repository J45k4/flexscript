// Native decode checks. All-intra reference movies use the same timeline
// with one camera locked, so the two sides of the cut must match exactly.
import "../../scripts/lib/host.flex";
import "../../libs/video/read.flex";
import "../../libs/video/audio.flex";

fn trial_reader(dir,name,frames,fps) {
    let v=video_open(h_cat(dir,name));
    h_assert(v && video_codec(v)==VIDEO_AVC && video_width(v)==192 && video_height(v)==108 &&
        video_frames(v)==frames && video_timescale(v)==fps && video_duration(v)==frames,"director movie metadata");
    let i=0;
    while i<frames {
        h_assert(video_frame_pts(v,i)==i && video_sample_duration(v,i)==1,"presentation timestamp");
        i=i+1;
    }
    return v;
}
fn trial_format(dir,name,codec,hdr) {
    let v=video_open(h_cat(dir,name));
    h_assert(v && video_codec(v)==codec && video_width(v)==192 && video_height(v)==108 &&
        video_frames(v)==3 && video_timescale(v)==24 && video_duration(v)==3 &&
        video_depth(v)==8+hdr*2 && video_is_hdr10(v)==hdr,"director codec and transfer");
    let i=0;
    while i<3 {h_assert(video_read_yuv(v),"new director format frame decode");i=i+1;}
    h_assert(!video_read_yuv(v) && video_seek(v,1) && video_read_frame(v),"director seek and preview");
    return video_close(v);
}
fn main(argc,argv) {
    if argc==3 && h_equal(load64(argv+16),"--formats") {
        trial_format(load64(argv+8),"h264.mp4",VIDEO_AVC,0);
        trial_format(load64(argv+8),"av1.mp4",VIDEO_AV1,0);
        trial_format(load64(argv+8),"hevc10.mp4",VIDEO_HEVC,1);
        h_print(1,"Director movie formats and SDR preview passed.\n");return 0;
    }
    h_assert(argc==2,"pass movie directory");let dir=load64(argv+8);
    let v=trial_reader(dir,"trigger.mp4",5,24);
    let a=video_audio_open(h_cat(dir,"trigger.mp4"));
    h_assert(a && video_audio_rate(a)==48000 && video_audio_channels(a)==2 &&
             video_audio_samples(a)==10000,"five frames with sample-accurate AAC");
    let sum=0;let samples=0;let p=video_audio_read(a);
    while p {
        let i=0;
        while i<video_audio_count(a)*4 {sum=sum+load8(p+i);i=i+1;}
        samples=samples+video_audio_count(a);p=video_audio_read(a);
    }
    h_assert(sum && samples==10000,"audible stereo effects");video_audio_close(a);
    let i=0;
    while i<5 {h_assert(video_read_yuv(v),"hotkey frame decode");i=i+1;}
    h_assert(!video_read_yuv(v),"end of queued clip");video_close(v);
    v=trial_reader(dir,"cut.mp4",4,16);
    let x=trial_reader(dir,"chase.mp4",4,16);let y=trial_reader(dir,"crane.mp4",4,16);
    let sharp=trial_reader(dir,"sharp.mp4",4,16);let unlit=trial_reader(dir,"original-light.mp4",4,16);
    let bytes=video_yuv_bytes(v);i=0;
    while i<4 {
        let got=video_read_yuv(v);let first=video_read_yuv(x);let second=video_read_yuv(y);
        let clean=video_read_yuv(sharp);let light=video_read_yuv(unlit);
        h_assert(got && first && second && clean && light,"cut frame decode");
        h_assert(h_bytes(got,first,bytes)==(i<2) && h_bytes(got,second,bytes)==(i>=2),
            "shutter includes only the selected rig");
        h_assert(!h_bytes(got,clean,bytes) && !h_bytes(got,light,bytes),"motion blur and cinematic lighting");
        i=i+1;
    }
    h_assert(!video_audio_open(h_cat(dir,"cut.mp4")),"silent output");
    video_close(v);video_close(x);video_close(y);video_close(sharp);video_close(unlit);
    h_print(1,"Director movie cut, lighting, shutter and synchronized AAC passed.\n");return 0;
}
