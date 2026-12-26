// Exercise byte-level circular storage and independently decodable clips,
// including snapshots taken while pictures are still being submitted.
import "../../scripts/lib/host.flex";
import "../../libs/video.flex";

fn check_ring_wrap(path) {
    // All-intra packets allow any retained suffix to stand on its own.
    let x=video_export_create(VIDEO_AVC,32,32,30,1,1,0,20,0);
    h_assert(x && !video_export_buffer(x,4,63) && video_export_buffer(x,4,401) &&
             !video_export_replay(x,4,401) && !video_export_save(x,path),"empty ring and limits");
    let r=load64(load64(x+8)+72);let frame=h_zero(h_take(4096),4096);
    let i=0;let header=0;let payload=0;
    while i<130 {
        bytes_fill(frame,i,4096);h_assert(video_export_frame(x,frame),"record a solid picture");
        let at=load64(r+16);let end=at+load64(r+24);
        while at<end {
            let q=vm_record(r,at);let start=at%401;
            if start+48>401 {header=1;}
            if start+48<401 && start+48+load64(q+8)>401 {payload=1;}
            at=at+48+load64(q+8);
        }
        let count=video_export_replay_frames(x);
        h_assert(count>=1 && count<=4 && video_export_save(x,path),"snapshot after wrap");
        let v=video_open(path);h_assert(v && video_frames(v)==count && video_is_key(v,0),"decodable suffix");
        let j=0;
        while j<count {
            let p=video_read_yuv(v);let y=16+((220*(i-count+1+j)+128)>>8);
            h_assert(p && load8(p)>=y-3 && load8(p)<=y+3,"ordered replay pixels");j=j+1;
        }
        video_close(v);i=i+1;
    }
    h_assert(header && payload && load64(r+32)>0 && video_export_close(x),"header and payload wrap");
    return 1;
}
fn check_ring_gaps(path) {
    let frame=h_zero(h_take(4096),4096);
    let x=video_export_create(VIDEO_AVC,32,32,24,1,4,0,20,0);
    h_assert(x && video_export_buffer(x,2,65536) && video_export_frame(x,frame) &&
             video_export_save(x,path),"initial replay");
    h_assert(video_export_frame(x,frame) && video_export_frame(x,frame) &&
             !video_export_replay_frames(x) && !video_export_save(x,path),"no key inside window");
    h_assert(video_export_frame(x,frame) && video_export_frame(x,frame) &&
             video_export_replay_frames(x)==1 && video_export_close(x),"resume on next key");
    x=video_export_create(VIDEO_AVC,32,32,24,1,1,0,0,0);
    h_assert(x && video_export_buffer(x,12,512) && video_export_frame(x,frame),"small ring");
    let i=0;let seed=413;
    while i<4096 {seed=(seed*1664525+1013904223)&4294967295;store8(frame+i,seed>>24);i=i+1;}
    h_assert(video_export_frame(x,frame) && !video_export_replay_frames(x) &&
             !video_export_save(x,path),"oversized packet must invalidate old replay");
    bytes_fill(frame,128,4096);
    h_assert(video_export_frame(x,frame) && video_export_replay_frames(x)==1 &&
             video_export_close(x),"recover after oversized sample");
    let v=video_open(path);h_assert(v && video_frames(v)==1 && load8(video_read_yuv(v))==16,
                                  "failed save preserves existing clip");
    return video_close(v);
}
fn check_replay_destinations(path) {
    let x=video_export_create(VIDEO_AVC,32,32,30,1,1,1,20,0);
    let frame=h_zero(h_take(4096),4096);
    h_assert(x && video_export_replay(x,1,8192) && video_export_file(x,path,0) &&
             video_export_frame(x,frame),"recording with secondary replay");
    let mux=load64(x+8);
    h_assert(!video_export_save(x,path) && !video_mux_save(mux,mux+4224) &&
             video_export_replay_frames(x)==1 && video_export_close(x),
             "a replay cannot replace the primary or its temporary sibling");
    let v=video_open(path);h_assert(v && video_read_yuv(v),"primary publication after failed snapshot");
    return video_close(v);
}
fn check_retarget() {
    let r=video_rate_open(30000,1001,30,26,3000000);
    h_assert(r && !video_rate_target(r,999) && !video_rate_target(r,1000000001) &&
             !video_rate_note(r,0,0,26) && !video_rate_note(r,1,1,52),"rate limits");
    let i=0;let total=0;
    while i<300 {
        let q=video_rate_qp(r);let n=12512*vr_step(26)/vr_step(q);
        h_assert(q>=0 && q<=51 && video_rate_note(r,n,!(i%30),q),"rate update");
        total=total+n*8;i=i+1;
        if i==100 {h_assert(video_rate_target(r,750000),"retarget down");}
        if i==200 {h_assert(q>=36 && q<=40 && video_rate_target(r,6000000),"less budget raises QP");}
    }
    h_assert(video_rate_qp(r)>=18 && video_rate_qp(r)<=22 && video_rate_bits(r)==total,
             "extra budget lowers QP and preserves accounting");
    return video_rate_close(r);
}
fn check_queued_replay(path) {
    let x=video_export_create(VIDEO_HIGH,64,48,24000,1001,10,37,21,3);
    h_assert(x && video_export_bitrate(x,160000) && video_export_buffer(x,19,1048576),"queue setup");
    let a=video_export_queue(x,2);h_assert(a,"queued replay");
    let i=0;let p=h_take(64*48*4);
    while i<37 {
        bytes_fill(p,31+3*i,64*48*4);h_assert(video_async_frame_wait(a,p)==1,"queue frame");i=i+1;
        if i==16 || i==24 {
            h_assert(video_async_flush(a) && video_export_save(x,path) &&
                     video_export_bitrate(x,240000),"snapshot and retarget while paused");
            let r=video_open(path);h_assert(r && video_frames(r)==video_export_replay_frames(x) &&
                 video_is_key(r,0) && video_seek(r,video_frames(r)-1) && video_read_yuv(r),"partial group");
            video_close(r);
        }
    }
    h_assert(video_async_close(a) && video_export_finish(x) && video_export_replay_frames(x)==17 &&
             video_export_save(x,path) && video_export_close(x),"final B drain");
    let r=video_open(path);h_assert(r && video_frames(r)==17 && video_duration(r)==17017,"final replay span");
    i=0;while i<17 {h_assert(video_read_yuv(r),"final replay decode");i=i+1;}
    return video_close(r);
}
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(argc==2,"replay scratch.mp4");let path=load64(argv+8);
    check_retarget();check_ring_wrap(path);check_ring_gaps(path);check_replay_destinations(path);
    check_queued_replay(path);return 0;
}
