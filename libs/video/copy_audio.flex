// Preserve the selected AAC-LC track when changing pictures or frame rate.
// Both handles stay caller-owned. Packet reads leave the PCM cursor intact.
// Use the synchronous MP4 sink and one audio handle throughout the export.
import "export.flex";
import "audio.flex";

fn video_has_audio_track(r) {
    // IVF keeps decoder state in place of the MP4 movie.
    if r<=0 || load64(r)<200 || !vid_tag(r+196,"moov") || vid_u32(r+192)!=load64(r)-192 {return 0;}
    return vid_track(r+192,"soun")!=0;
}
fn video_export_aac_begin(x,a) {
    if x<=0 || a<=0 || video_codec(a)!=VIDEO_AAC || !load64(a+128) ||
       load64(x+96) || load64(x+24) || load64(x+8448) {return 0;}
    let delay=load64(a+168)-video_dts(a,0)-load64(a+184);
    return video_mux_aac(load64(x+8),video_config(a),video_config_size(a),0,delay,video_audio_samples(a));
}
// After each picture, copy through the corresponding audio boundary. With
// finish=1 copy the original track to its edit end, even if it runs longer
// than the pictures. Preserve encoder priming and shorten only the last
// sample's duration. Compressed bytes are not changed.
fn video_export_aac_sync(x,a,finish) {
    if x<=0 || a<=0 || video_codec(a)!=VIDEO_AAC || !load64(a+128) ||
       load64(x+96)!=1 || load64(x+24) || load64(x+8448) || load64(x+72) || load64(x+80) {return 0;}
    let m=load64(x+8);let audio=vm_audio(m);let v=vm_video(m);
    if !load64(audio) || load64(audio+8)!=video_audio_rate(a) ||
       load64(audio+24)!=video_audio_samples(a) || load64(audio+104)!=video_config_size(a) ||
       bytes_common_prefix(load64(audio+96),video_config(a),video_config_size(a))!=video_config_size(a) {
        return ve_fail(x);
    }
    let end=load64(audio+128)+load64(audio+24);let through=end;
    if !finish {
        let n=video_samples_at(video_export_frames(x),load64(v+8),load64(v+16),video_audio_rate(a));
        if n<0 {return ve_fail(x);}
        through=vid_min(end,n+load64(audio+128));
    }
    while load64(audio+32)<through {
        let i=load64(audio+40);let data=video_packet(a,i);
        let duration=video_sample_duration(a,i);
        if !i {duration=duration-load64(a+184);}
        duration=vid_min(duration,end-load64(audio+32));
        if !data || !video_mux_audio(m,data,video_sample_size(a,i),duration) {return ve_fail(x);}
    }
    return 1;
}
