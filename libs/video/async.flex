// Linux x86-64. One producer owns the handle, submits and finishes it once.
// The worker alone uses the movie until joined. Capacity includes the frame
// in flight, so even capacity 1 never overwrites a buffer being encoded.
import "mp4_encode.flex";
import "encoder.flex";
import "../thread.flex";

// 0 mapping bytes, 8 capacity, 16/24 width/height, 32 movie or user data,
// 40 optional consumer, 48 thread, 56 frame limit, 64 accepted, 72 dropped,
// 80 futex timeout, 96 optional pthread_join, 104 optional encoder session,
// 112 borrowed target, 120 optional per-frame PCM slots, 128 written,
// 136 worker done, 144 owner release callback, 152 staged PCM samples,
// 160 ready PCM frame plus one, 168 host slot stride, 192 input kinds
// (0 RGBA, 1 YUV, 2 device handle), 256 host pixels or one opaque handle.
// Each counter has one writer. The other thread may only mark it for wakeup.
// Failure on either side is sticky. A drain request preserves the final count.
global VID_ASYNC_COUNT=0x0fffffff; // VID_STREAM_FRAMES, with high bits reserved below
global VID_ASYNC_DRAIN=0x10000000;
global VID_ASYNC_FAIL=0x20000000;
global VID_ASYNC_WAIT=0x40000000;

fn video_async_width(a) {if a<=0 {return 0;}return load64(a+16);}
fn video_async_height(a) {if a<=0 {return 0;}return load64(a+24);}
fn video_async_accepted(a) {if a<=0 {return 0;}return atomic_load32(a+64)&VID_ASYNC_COUNT;}
fn video_async_written(a) {if a<=0 {return 0;}return atomic_load32(a+128)&VID_ASYNC_COUNT;}
fn video_async_pending(a) {return video_async_accepted(a)-video_async_written(a);}
fn video_async_dropped(a) {if a<=0 {return 0;}return atomic_load64(a+72);}
fn video_async_failed(a) {
    return a<=0 || ((atomic_load32(a+64)|atomic_load32(a+128))&VID_ASYNC_FAIL)!=0;
}

fn vid_async_publish(p,value) {
    if atomic_exchange32(p,value)&VID_ASYNC_WAIT {syscall(202,p,129,1,0,0,0);}
    return 0;
}
// Register only if the observation is still current. FUTEX_WAIT_PRIVATE
// checks again before sleeping. Recheck after signals, races or timeout
// (also bounds a missed wake if the kernel refuses FUTEX_WAKE_PRIVATE).
fn vid_async_wait(a,p,seen) {
    let expected=seen|VID_ASYNC_WAIT;
    if seen==expected || atomic_compare_exchange32(p,seen,expected)==seen {
        let r=syscall(202,p,128,expected,a+80,0,0);
        if r<0 && r!= -11 && r!= -4 && r!= -110 {return 0;}
    }
    return 1;
}
fn vid_async_consume(a,i) {
    let k=i%load64(a+8);let w=load64(a+16);let h=load64(a+24);
    let ctx=load64(a+32);let callback=load64(a+40);
    let kind=load8(a+192+k);let p=a+256+k*load64(a+168);
    if kind==VIDEO_INPUT_SURFACE {p=load64(p);}
    if callback {return ffi_call(callback,ctx,p,kind,i,w,h)==1;}
    if kind {return video_mp4_yuv(ctx,p);}
    return video_mp4_frame(ctx,p);
}
fn vid_async_run(a) {
    let i=0;
    while 1 {
        let head=atomic_load32(a+64);
        if head&VID_ASYNC_FAIL {return 0;}
        if i<(head&VID_ASYNC_COUNT) {
            if !vid_async_consume(a,i) {return 0;}
            i=i+1;vid_async_publish(a+128,i);
        }else if head&VID_ASYNC_DRAIN {return 1;}
        else if !vid_async_wait(a,a+64,head) {return 0;}
    }
    return 0;
}
fn vid_async_worker(a,b,c,d,e,f) {
    let ok=vid_async_run(a);
    if !ok {vid_async_publish(a+128,video_async_written(a)|VID_ASYNC_FAIL);}
    atomic_exchange32(a+136,1);
    return ok;
}
// Host formats use at least a YUV frame per slot. Fault in those pages at
// open so the render loop can copy immediately, leaving RGBA-only pages lazy.
// Older kernels can reject MADV_POPULATE_WRITE and fault on the first copy.
fn vid_async_prefault(a,pixels,capacity) {
    let p=a+256;
    while capacity {
        let base=p& -4096;
        if syscall(28,base,p-base+pixels*3/2,23,0,0,0)<0 {return 0;}
        p=p+load64(a+168);capacity=capacity-1;
    }
    return 1;
}
// A device driver needs a system thread with its own libc TLS. Its
// adapter supplies both pthread entry points, keeping CPU-only use static.
fn vid_async_start(w,h,capacity,ctx,callback,limit,s) {
    let create=0;let join=0;let stride=w*h*4;
    if s {
        create=load64(s+120);join=load64(s+128);
        if !(load64(s+8)&VIDEO_CAP_RGBA) {
            stride=8;
            if load64(s+8)&VIDEO_CAP_YUV {stride=(w*h*3/2+7)& -8;}
            if load64(s+8)&VIDEO_CAP_YUV10 {stride=(w*h*3+7)& -8;}
        }
    }
    if !thread_supported() || capacity<1 || capacity>64 || limit<0 || limit>VID_ASYNC_COUNT ||
       (!create)!=(!join) || !video_bound(VIDEO_QTRLE,w,h) ||
       ((w|h)&1) || capacity*stride>536870912 {return 0;}
    let total=256+capacity*stride;let a=alloc(total);if a<=0 {return 0;}
    store64(a,total);store64(a+8,capacity);store64(a+16,w);store64(a+24,h);
    store64(a+32,ctx);store64(a+40,callback);store64(a+56,limit);store64(a+80,1);
    store64(a+104,s);store64(a+168,stride);
    if stride>8 {vid_async_prefault(a,w*h,capacity);}
    let worker=native_callback(vid_async_worker);
    if create {
        store64(a+96,join);
        if !worker || (ffi_call(create,a+48,0,worker,a,0,0)&4294967295) {
            syscall(11,a,total,0,0,0,0);return 0;
        }
        return a;
    }
    let thread=thread_start(worker,a);
    if thread<=0 {syscall(11,a,total,0,0,0,0);return 0;}
    store64(a+48,thread);return a;
}
// Configure encoder threads first. Ownership transfers only on success.
// A synchronous prefix is allowed and counts against the movie limit.
fn video_async_open(movie,capacity) {
    if movie<=0 || load64(movie+112) {return 0;}
    let mux=load64(movie+120);let b=load64(movie+8);
    if !mux || load64(mux+72) || load64(movie+32)!=load64(mux+24) {return 0;}
    return vid_async_start(load64(b+32),load64(b+40),capacity,movie,0,load64(mux+16)-load64(mux+24),0);
}
// Optional native_callback(consume) for other CPU sinks. The callback
// receives (ctx,borrowed_pixels,planar,index,w,h) and must return 1. Its
// context remains caller-owned and must outlive close or abort.
fn video_async_open_callback(w,h,capacity,callback,ctx) {
    if callback<=0 {return 0;}
    return vid_async_start(w,h,capacity,ctx,callback,VID_ASYNC_COUNT,0);
}

fn vid_async_poison(a) {
    vid_async_publish(a+64,video_async_accepted(a)|VID_ASYNC_FAIL);return -1;
}
fn vid_async_progress(a,goal,wait) {
    let tail=atomic_load32(a+128);
    while !(tail&VID_ASYNC_FAIL) {
        if (tail&VID_ASYNC_COUNT)>=goal {return 1;}
        if !wait {atomic_fetch_add64(a+72,1);return 0;}
        if !vid_async_wait(a,a+128,tail) {return vid_async_poison(a);}
        tail=atomic_load32(a+128);
    }
    return -1;
}
// 1 available, 0 full, -1 fatal. Only commit advances the timeline.
fn vid_async_reserve(a,wait) {
    if video_async_failed(a) {return -1;}
    let i=video_async_accepted(a);let cap=load64(a+8);
    if i>=load64(a+56) {return vid_async_poison(a);}
    return vid_async_progress(a,i+1-cap,wait);
}
fn vid_async_commit(a,i,kind) {
    if load64(a+120) {
        if load64(a+160)!=i+1 {return vid_async_poison(a);}
        store64(a+152,0);
    }
    store64(a+112,0);store8(a+192+i%load64(a+8),kind);
    if atomic_load32(a+128)&VID_ASYNC_FAIL {return -1;}
    vid_async_publish(a+64,i+1);return 1;
}
fn vid_async_submit(a,src,planar,wait) {
    if video_async_failed(a) {return -1;}
    let s=load64(a+104);
    if src<=0 || (planar!=VIDEO_INPUT_RGBA && planar!=VIDEO_INPUT_YUV && !(s && planar==VIDEO_INPUT_YUV10)) ||
       (s && !venc_accepts(s,planar)) {return vid_async_poison(a);}
    let ready=vid_async_reserve(a,wait);if ready!=1 {return ready;}
    let i=video_async_accepted(a);let k=i%load64(a+8);let pixels=load64(a+16)*load64(a+24);
    let bytes=4*pixels;if planar {bytes=pixels*3/2;}
    if planar==VIDEO_INPUT_YUV10 {bytes=pixels*3;}
    bytes_copy(a+256+k*load64(a+168),src,bytes);return vid_async_commit(a,i,planar);
}
fn video_async_frame(a,rgba) {return vid_async_submit(a,rgba,0,0);}
fn video_async_yuv(a,yuv) {return vid_async_submit(a,yuv,1,0);}
fn video_async_frame_wait(a,rgba) {return vid_async_submit(a,rgba,0,1);}
fn video_async_yuv_wait(a,yuv) {return vid_async_submit(a,yuv,1,1);}
fn video_async_yuv10(a,yuv) {return vid_async_submit(a,yuv,VIDEO_INPUT_YUV10,0);}
fn video_async_yuv10_wait(a,yuv) {return vid_async_submit(a,yuv,VIDEO_INPUT_YUV10,1);}

// The producer borrows one backend-specific handle. A reservation alone
// never advances the queue. CPU and callback-only queues have no targets.
fn vid_async_target(a,wait) {
    if video_async_failed(a) {return 0;}
    let s=load64(a+104);
    if !s || !(load64(s+8)&VIDEO_CAP_TARGET) {return 0;}
    if load64(a+112) {return load64(a+112);}
    if vid_async_reserve(a,wait)!=1 {return 0;}
    let cap=load64(a+8);
    let dst=venc_call(s,VIDEO_ENC_TARGET,video_async_accepted(a)%cap,cap,0,0);
    if dst<=0 {vid_async_poison(a);return 0;}
    store64(a+112,dst);return dst;
}
fn video_async_target(a) {return vid_async_target(a,0);}
fn video_async_target_wait(a) {return vid_async_target(a,1);}
fn vid_async_surface(a,p,bytes,wait) {
    if video_async_failed(a) {return -1;}
    let s=load64(a+104);
    if !s || !(load64(s+8)&VIDEO_CAP_SURFACE) || p<=0 || bytes<0 {return vid_async_poison(a);}
    let ready=vid_async_reserve(a,wait);if ready!=1 {return ready;}
    let i=video_async_accepted(a);let cap=load64(a+8);let k=i%cap;
    let handle=venc_call(s,VIDEO_ENC_SURFACE,p,bytes,k,cap);
    if handle<=0 {return vid_async_poison(a);}
    // The slot cannot be reused until the worker has released its input.
    // Save the handle itself. Devices need not expose linear memory.
    store64(a+256+k*load64(a+168),handle);
    return vid_async_commit(a,i,VIDEO_INPUT_SURFACE);
}
fn video_async_surface(a,p,bytes) {return vid_async_surface(a,p,bytes,0);}
fn video_async_surface_wait(a,p,bytes) {return vid_async_surface(a,p,bytes,1);}
fn video_async_flush(a) {
    if video_async_failed(a) {return 0;}
    return vid_async_progress(a,video_async_accepted(a),1)==1;
}

fn vid_async_join(a) {
    let thread=load64(a+48);
    if load64(a+96) {
        if !(ffi_call(load64(a+96),thread,0,0,0,0,0)&4294967295) {return 1;}
        while !atomic_load32(a+136) {syscall(24,0,0,0,0,0,0);}
        return 0;
    }
    if thread_join(thread,0)<0 {
        // If shared futex waits are denied, wait for the kernel to clear
        // thread.flex's CLONE_CHILD_CLEARTID word before retrying join.
        // The callback can finish before the kernel processes thread exit.
        while atomic_load32(thread+16) {syscall(24,0,0,0,0,0,0);}
        if thread_join(thread,0)<0 {return 0;}
    }
    return !thread_destroy(thread);
}
fn vid_async_finish(a,publish) {
    if a<=0 {return 0;}
    if publish && !video_async_failed(a) && !load64(a+152) {
        vid_async_publish(a+64,video_async_accepted(a)|VID_ASYNC_DRAIN);
    }else {vid_async_poison(a);}
    let ok=vid_async_join(a) && !video_async_failed(a) && !video_async_pending(a);
    let movie=load64(a+32);let callback=load64(a+40);
    if load64(a+144) {ffi_call(load64(a+144),movie,a,ok,0,0,0);}
    syscall(11,a,load64(a),0,0,0,0);
    if callback {return ok;}
    if !ok {return video_mp4_abort(movie);}
    return video_mp4_close(movie);
}
fn video_async_close(a) {return vid_async_finish(a,1);}
fn video_async_abort(a) {return vid_async_finish(a,0);}
