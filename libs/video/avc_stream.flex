// Write the last encoded access unit as a self-contained Annex B stream
// to an open file descriptor. Repeat SPS and PPS before every IDR so a
// new receiver can start there. Leave the borrowed MP4 packet intact.
import "avc_encode.flex";
import "../io/atomic.flex";

fn video_h264_write_annexb(e,fd) {
    let n=video_h264_size(e);if !n || fd<0 {return 0;}
    // The mode-decision buffer is free between frame calls. Its first
    // 256 bytes suffice for the encoder's two parameter sets and prefixes.
    let prefix=e+16384;let p=prefix;
    if video_h264_is_key(e) {
        let config=video_h264_config(e);
        let sps=vid_u16(config+6);let pps=vid_u16(config+9+sps);
        bytes_copy(vid_put32(p,1),config+8,sps);p=p+4+sps;
        bytes_copy(vid_put32(p,1),config+11+sps,pps);p=p+4+pps;
    }
    p=vid_put32(p,1);
    return file_atomic_write(fd,prefix,p-prefix) && file_atomic_write(fd,load64(e+80)+4,n-4);
}
