// Adapt a synchronous, one-picture-per-fragment export to a message transport.
// The muxer still writes an ordinary fMP4 stream. A sealed, anonymous Linux
// memory file holds only the latest segment, with room for a caller prefix.
// No reader thread, pipe capacity assumption or files on disk.
import "export.flex";

global VIDEO_REMOTE_CAPACITY=8388608;

fn video_remote_close(r) {
    if r>0 {
        if load64(r+8)>0 {syscall(11,load64(r+8),VIDEO_REMOTE_CAPACITY,0,0,0,0);}
        if load64(r)>=0 {syscall(3,load64(r),0,0,0,0,0);}
        syscall(11,r,24,0,0,0,0);
    }
    return 0;
}
// The caller owns x and must close or abort it before releasing this sink.
fn video_remote_open(x,prefix) {
    if !x || prefix<0 || prefix>4096 {return 0;}
    let r=alloc(24);if r<=0 {return 0;}
    let fd=syscall(319,"flex-video",3,0,0,0,0); // memfd_create, CLOEXEC | ALLOW_SEALING
    store64(r,fd);store64(r+16,prefix);
    if fd<0 || syscall(77,fd,VIDEO_REMOTE_CAPACITY,0,0,0,0) ||
       syscall(72,fd,1033,7,0,0,0) {return video_remote_close(r);} // seal size
    let p=syscall(9,0,VIDEO_REMOTE_CAPACITY,3,1,fd,0); // MAP_SHARED
    store64(r+8,p);
    if p<=0 || syscall(8,fd,prefix,0,0,0,0)!=prefix || !video_export_stream(x,fd,1,0) {
        return video_remote_close(r);
    }
    return r;
}
fn video_remote_data(r) {return load64(r+8);}
// Take the initialization segment immediately after opening and a media
// segment after each picture. Includes the prefix. Consume before submitting
// again. Zero means no complete segment (e.g. a delayed encoder).
fn video_remote_take(r) {
    let fd=load64(r);let prefix=load64(r+16);let n=syscall(8,fd,0,1,0,0,0);
    if n<=prefix || n>VIDEO_REMOTE_CAPACITY || syscall(8,fd,prefix,0,0,0,0)!=prefix {return 0;}
    return n;
}
