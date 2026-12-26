// Monotonic 60 Hz producer timing shared by the recorder and game tests.
import "host.flex";
import "../../libs/video/read.flex";

fn veb_now(t) {
    h_assert(!syscall(228,1,t,0,0,0,0),"monotonic clock");
    return load64(t)*1000000000+load64(t+8);
}
fn veb_fps(frames,ns) {
    let n=(frames*100000000000+ns/2)/ns;
    let tail=h_int(n%100);if n%100<10 {tail=h_cat("0",tail);}
    return h_cat3(h_int(n/100),".",tail);
}
fn veb_wait(t,deadline) {
    store64(t,deadline/1000000000);store64(t+8,deadline%1000000000);
    let status=syscall(230,1,1,t,0,0,0);
    while status== -4 {status=syscall(230,1,1,t,0,0,0);}
    h_assert(!status,"producer clock");return 0;
}
// Nearest-rank percentile in microseconds. Scan after publication so the
// timed section only stores one duration per submission.
fn veb_p99(times,n,peak) {
    let lo=0;let hi=peak/1000;let rank=n-n/100;
    while lo<hi {
        let mid=(lo+hi)/2;let count=0;let i=0;
        while i<n {
            if load64(times+i*8)<=mid {count=count+1;}
            i=i+1;
        }
        if count>=rank {hi=mid;}else {lo=mid+1;}
    }
    return lo;
}
fn veb_check(path,frames,bps,audio) {
    let r=video_open(path);
    h_assert(r && video_frames(r)==frames && video_timescale(r)==60 &&
             video_duration(r)==frames,"published timeline");
    let i=0;let bytes=0;
    while i<frames {bytes=bytes+video_sample_size(r,i);i=i+1;}
    video_close(r);
    h_print(1,h_cat("\n  video kb/s=",h_int((bytes*480+frames*500)/(frames*1000))));
    if bps {h_print(1,h_cat("  target kb/s=",h_int(bps/1000)));}
    if audio {
        let a=video_audio_open(path);
        h_assert(a && video_audio_samples(a)==video_samples_at(frames,60,1,video_audio_rate(a)),
                 "published audio length");
        h_print(1,h_cat("  audio samples/channel=",h_int(video_audio_samples(a))));
        video_audio_close(a);
    }
    return 0;
}
