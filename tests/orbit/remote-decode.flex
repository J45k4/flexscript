// Check the public live reader against the actual socket payloads after
// removing their telemetry. Check time and dimensions before returning YUV.
import "../../libs/video/live.flex";
import "../../libs/video/pcm.flex";
import "../../scripts/lib/host.flex";

fn main(argc,argv) {
    h_assert(argc==5,"remote-decode WIDTH HEIGHT FPS AUDIO_HZ");
    let w=h_number(load64(argv+8));let h=h_number(load64(argv+16));let rate=h_number(load64(argv+24));
    let hz=h_number(load64(argv+32));let s=video_live_open(0,0);
    h_assert(s && video_live_width(s)==w && video_live_height(s)==h &&
             video_live_rate(s)==rate && video_live_scale(s)==1 && !video_live_frames(s) &&
             video_live_codec(s)==VIDEO_AVC && video_live_depth(s)==8 && video_live_audio_rate(s)==hz &&
             video_live_channels(s)==2*(hz!=0),
             "remote play initialization movie");
    let event=video_live_next(s);let frame=0;let bytes=w*h*3/2;
    let samples=0;let audible=0;let stereo=0;
    while event>0 {
        let p=video_live_data(s);
        if event==VIDEO_LIVE_SOUND {
            h_assert(hz && video_live_pts(s)==samples && video_live_timescale(s)==hz &&
                     video_live_bytes(s)==4096,"remote play sound or clock");
            let i=0;
            while i<4096 {
                let pair=bytes_load32(p+i);
                if pair {audible=1;}
                if (pair&65535)!=(pair>>16) {stereo=1;}
                i=i+4;
            }
            samples=samples+1024;
        }else {
            h_assert(event==VIDEO_LIVE_PICTURE && video_live_pts(s)==frame && video_live_timescale(s)==rate &&
                     video_live_bytes(s)==bytes && h_write(1,p,bytes)==bytes,
                     "remote play picture or clock");
            frame=frame+1;
        }
        event=video_live_next(s);
    }
    // Disconnect before drain. Only complete AAC hops after priming play.
    if hz {
        h_assert(audible && stereo && samples==(video_samples_at(frame,rate,1,hz)/1024-1)*1024,
                 "remote play stereo or AAC duration");
    }
    video_live_close(s);h_assert(!event && frame,"remote play stream end");return 0;
}
