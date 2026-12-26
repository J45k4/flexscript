// Independent sound-track reader for MP4 and M4A. The overlap state of
// the AAC decoder must advance through priming even when no PCM is emitted.
import "mp4.flex";
import "aac.flex";

fn video_audio_close(a) {
    if !a || video_codec(a)!=VIDEO_AAC {return 0;}
    if load64(a+128) {aac_close(load64(a+128));}
    syscall(3,load64(a+8),0,0,0,0,0);
    vid_drop_index(a);return 1;
}
fn video_audio_open(path) {
    let a=vid_open_track(path,1);if !a {return 0;}
    let dec=aac_open(video_config(a),video_config_size(a));
    store64(a+128,dec);
    if !dec || aac_rate(dec)!=video_timescale(a) ||
       aac_channels(dec)<1 || aac_channels(dec)>2 {
        video_audio_close(a);return 0;
    }
    let i=0;
    while i<video_frames(a) {
        let n=video_sample_duration(a,i);
        if !i {n=n-load64(a+184);}
        if n<1 || n>1024 || (i+1<video_frames(a) && n!=1024) {
            video_audio_close(a);return 0;
        }
        i=i+1;
    }
    return a;
}
fn video_audio_rate(a) {return video_timescale(a);}
fn video_audio_channels(a) {return aac_channels(load64(a+128));}
fn video_audio_samples(a) {return load64(a+176)-load64(a+168);}
fn video_audio_count(a) {return load64(a+136);}
fn video_audio_position(a) {return load64(a+144);}
// Position the next block at an exact PCM sample. Replay the prefix
// when moving backwards so overlap and noise synthesis remain deterministic.
// Forward seeks retain the current decoder and discard only skipped PCM.
fn video_audio_seek(a,sample) {
    if !a || video_codec(a)!=VIDEO_AAC || sample<0 || sample>video_audio_samples(a) {return 0;}
    if sample<video_audio_position(a) {
        let dec=aac_open(video_config(a),video_config_size(a));if !dec {return 0;}
        aac_close(load64(a+128));store64(a+128,dec);store64(a+40,0);
    }
    store64(a+136,0);store64(a+144,sample);return 1;
}
fn video_audio_read(a) {
    if !a || video_codec(a)!=VIDEO_AAC {return 0;}
    store64(a+136,0);
    let i=load64(a+40);
    while i<video_frames(a) && video_audio_position(a)<video_audio_samples(a) {
        let p=video_packet(a,i);if !p {return 0;}
        let pcm=aac_decode(load64(a+128),p,video_sample_size(a,i));
        if !pcm {return 0;}
        let at=video_dts(a,i);let end=vid_min(at+video_sample_duration(a,i),load64(a+176));
        if !i {at=at+load64(a+184);}
        let begin=load64(a+168)+video_audio_position(a);if begin<at {begin=at;}
        i=i+1;store64(a+40,i);
        if end>begin {
            store64(a+136,end-begin);store64(a+144,end-load64(a+168));
            return pcm+(begin-at)*2*video_audio_channels(a);
        }
    }
    return 0;
}
