// Native Linux only. Exercise backpressure without depending on encoder speed.
import "../../scripts/lib/host.flex";
import "../../libs/video/async.flex";

fn async_signal(p) {
    atomic_exchange32(p,1);syscall(202,p,129,1,0,0,0);return 1;
}
fn async_await(p,timeout) {
    while !atomic_load32(p) {
        let r=syscall(202,p,128,0,timeout,0,0);
        if r<0 && r!= -11 && r!= -4 {return 0;}
    }
    return 1;
}
// Stop inside the first callback until the producer has filled every slot
// and destroyed its own input. No host allocator or shared scratch on worker.
fn async_probe(ctx,p,planar,i,w,h) {
    if !i {
        async_signal(ctx+16);
        if !async_await(ctx+20,ctx+32) {return 0;}
    }
    if w!=6 || h!=4 || planar!=(i&1) || load64(ctx+8)!=i ||
       syscall(186,0,0,0,0,0,0)==load64(ctx) || load64(p)!=i {return 0;}
    let bytes=96;if planar {bytes=36;}
    let j=8;
    while j<bytes {if load8(p+j)!=((i+j)&255) {return 0;}j=j+1;}
    store64(ctx+8,i+1);return i!=load64(ctx+24);
}
fn async_context(fail) {
    let ctx=h_zero(h_take(48),48);store64(ctx,syscall(186,0,0,0,0,0,0));
    store64(ctx+24,fail);store64(ctx+32,5);return ctx;
}
fn async_put(a,end,i,wait) {
    let bytes=96;if i&1 {bytes=36;}
    let src=end-bytes;store64(src,i);let j=8;
    while j<bytes {store8(src+j,i+j);j=j+1;}
    let r=0;
    if i&1 {
        if wait {r=video_async_yuv_wait(a,src);}else {r=video_async_yuv(a,src);}
    }else {
        if wait {r=video_async_frame_wait(a,src);}else {r=video_async_frame(a,src);}
    }
    bytes_fill(src,0xee,bytes);return r;
}
fn async_stress(end,cap) {
    let ctx=async_context(-1);
    let a=video_async_open_callback(6,4,cap,native_callback(async_probe),ctx);
    h_assert(a && video_async_flush(a) && async_put(a,end,0,0)==1 &&
             async_await(ctx+16,ctx+32),"start gated worker");
    let i=1;
    while i<cap {h_assert(async_put(a,end,i,0)==1,"fill queue");i=i+1;}
    h_assert(video_async_frame(a,end-96)==0 && video_async_yuv(a,end-36)==0 &&
             video_async_dropped(a)==2 && video_async_accepted(a)==cap &&
             video_async_pending(a)==cap && !video_async_written(a) && !video_async_failed(a),
             "full includes in-flight frame and never overwrites it");
    async_signal(ctx+20);
    while i<8195 {
        h_assert(async_put(a,end,i,1)==1,"blocking submit or slot reuse");
        i=i+1;
        if i%1024==0 {
            h_assert(video_async_flush(a) && video_async_written(a)==i && !video_async_pending(a) &&
                     video_async_accepted(a)==i && video_async_dropped(a)==2,"flush and resume");
        }
    }
    h_assert(video_async_close(a) && load64(ctx+8)==i,"drain every callback in order");
    return 1;
}
fn async_queue() {
    let cb=native_callback(async_probe);
    h_assert(!video_async_open_callback(6,4,1,0,0) && !video_async_open_callback(5,4,1,cb,0) &&
             !video_async_open_callback(4096,4096,9,cb,0) &&
             !video_async_open_callback(6,4,0x7fffffffffffffff,cb,0),"queue bounds");
    // Both formats end immediately before an inaccessible guard page.
    let p=alloc(8192);h_assert(p>0 && !syscall(10,p+4096,4096,0,0,0,0),"guard input");
    let end=p+4096;
    async_stress(end,1);async_stress(end,3);async_stress(end,64);
    let ctx=async_context(0);let a=video_async_open_callback(6,4,1,cb,ctx);
    h_assert(a && async_put(a,end,0,0)==1 && async_await(ctx+16,ctx+32),"failing callback");
    async_signal(ctx+20);
    h_assert(async_put(a,end,1,1)==-1 && video_async_failed(a) && !video_async_flush(a) &&
             !video_async_written(a) && video_async_accepted(a)==1 && video_async_frame(a,p)==-1 &&
             !video_async_close(a),"worker failure stops submissions and close");
    ctx=async_context(-1);a=video_async_open_callback(6,4,3,cb,ctx);
    h_assert(a && async_put(a,end,0,0)==1 && async_await(ctx+16,ctx+32) &&
             async_put(a,end,1,0)==1 && async_put(a,end,2,0)==1 &&
             video_async_yuv_wait(a,0)==-1 && video_async_failed(a),"poison a full queue");
    async_signal(ctx+20);
    h_assert(!video_async_close(a) && load64(ctx+8)==1,"discard backlog after producer error");
    syscall(11,p,8192,0,0,0,0);return 1;
}

fn async_failures(path) {
    let src=bytes_fill(h_take(1024),128,1024);
    h_assert(!video_async_open(0,1) && video_async_frame(0,src)==-1 && video_async_yuv(0,src)==-1 &&
             !video_async_flush(0) && !video_async_close(0) && !video_async_abort(0),"null arguments");
    let e=video_h264_open(16,16,24,1,1,24);
    h_assert(e && !video_async_open(e,2),"raw encoder is not a movie");video_h264_close(e);
    e=video_mp4_open(path,16,16,24,1,1,1,24);
    h_assert(e && !video_async_open(e,0) && !video_async_open(e,65) && !video_async_open(e,-1) &&
             video_mp4_frame(e,src) && video_mp4_close(e),"open failure retains ownership");
    let before=h_read(path);let size=h_file_size;
    e=video_mp4_record(path,16,16,24,1,1,24);
    h_assert(e && !video_mp4_frame(e,0) && !video_async_open(e,1),"reject poisoned movie");
    video_mp4_abort(e);
    let a=video_async_open(video_mp4_record(path,16,16,24,1,1,24),1);
    h_assert(a && !video_async_close(a),"empty recording");
    a=video_async_open(video_mp4_open(path,16,16,24,1,1,2,24),1);
    h_assert(a && video_async_frame(a,src)==1 && !video_async_close(a),"short movie");
    e=video_mp4_open(path,16,16,24,1,1,2,24);
    h_assert(e && video_mp4_frame(e,src),"synchronous prefix");
    a=video_async_open(e,1);
    h_assert(a && video_async_frame(a,src)==1 && video_async_yuv(a,src)==-1 &&
             video_async_failed(a) && !video_async_close(a),"overrun after prefix");
    a=video_async_open(video_mp4_record(path,16,16,24,2147483648,1,24),2);
    h_assert(a && video_async_yuv(a,src)==1 && video_async_frame_wait(a,src)==-1 &&
             !video_async_close(a),"duration limit");
    a=video_async_open(video_mp4_record(path,16,16,24,1,1,24),1);
    h_assert(a && video_async_frame(a,src)==1 && video_async_flush(a) &&
             video_async_frame(a,0)==-1 && !video_async_close(a),"invalid frame after flush");
    a=video_async_open(video_mp4_record(path,16,16,24,1,1,24),1);
    h_assert(a && video_async_yuv(a,src)==1 && !video_async_abort(a),"explicit abort");
    // Replace the temporary fd with a read-only one before ownership transfer.
    // A real write failure must reach the producer and remove the temporary.
    e=video_mp4_record(path,16,16,24,1,1,24);h_assert(e,"open write failure case");
    let mux=load64(e+120);let fd=load64(mux+8);let temp=h_slice(mux+4224,h_len(mux+4224));
    let ro=syscall(2,path,0,0,0,0,0);
    h_assert(ro>=0 && syscall(33,ro,fd,0,0,0,0)==fd && h_exists(temp),"read-only fd");
    h_close(ro);a=video_async_open(e,1);
    h_assert(a && video_async_frame(a,src)==1 && !video_async_flush(a) && video_async_failed(a) &&
             video_async_yuv_wait(a,src)==-1 && !video_async_close(a) && !h_exists(temp),
             "propagate worker write error");
    // A pipe accepts this small sample but cannot seek to finish the header.
    // Draining successfully must not hide a later publication failure.
    e=video_mp4_open(path,16,16,24,1,1,1,24);h_assert(e,"open close failure case");
    mux=load64(e+120);fd=load64(mux+8);let pipe=h_take(8);
    h_assert(!syscall(293,pipe,0,0,0,0,0) && syscall(33,bytes_load32(pipe+4),fd,0,0,0,0)==fd,
             "non-seekable output");
    h_close(bytes_load32(pipe+4));a=video_async_open(e,1);
    h_assert(a && video_async_yuv(a,src)==1 && video_async_flush(a) && video_async_written(a)==1 &&
             !video_async_failed(a) && !video_async_close(a),"propagate final header error");
    h_close(bytes_load32(pipe));
    let after=h_read(path);
    h_assert(size==h_file_size && h_bytes(before,after,size),"failed recording replaced destination");
    return 1;
}

fn async_movie(path,w,h,n,record) {
    let pixels=w*h;let src=h_take(pixels*4);let yuv=h_take(pixels*3/2);
    let expected=0;let size=0;let pass=0;
    while pass<2 {
        let movie=0;
        if record {movie=video_mp4_record(path,w,h,24000,1001,5,22);}
        else {movie=video_mp4_open(path,w,h,24000,1001,5,n,22);}
        h_assert(movie && video_h264_set_threads(movie,1+2*pass),"movie and thread configuration");
        let a=0;
        if pass {a=video_async_open(movie,1+2*record);h_assert(a,"wrap movie");}
        let i=0;
        while i<n {
            let j=0;
            while j<pixels {
                let c=(j%w+i*3)^(j/w+i);
                bytes_store32(src+j*4,0xff207080+c*0x010101);j=j+1;
            }
            if !pass {h_assert(video_mp4_frame(movie,src),"reference frame");}
            else if i&1 {
                avce_rgba(src,w,h,yuv,w,pixels);
                h_assert(video_async_yuv_wait(a,yuv)==1,"planar frame");
                bytes_fill(yuv,0,pixels*3/2);
            }else {h_assert(video_async_frame_wait(a,src)==1,"RGBA frame");}
            bytes_fill(src,0,pixels*4);i=i+1;
        }
        if !pass {
            h_assert(video_mp4_close(movie),"reference close");
            expected=h_read(path);size=h_file_size;h_save(path,"prior");
        }else {
            let old=h_read(path);
            h_assert(h_file_size==5 && h_bytes(old,"prior",5) && video_async_accepted(a)==n &&
                     !video_async_dropped(a) && video_async_close(a),"publish on close");
            let actual=h_read(path);
            h_assert(size==h_file_size && h_bytes(expected,actual,size),"MP4 bytes changed");
        }
        pass=pass+1;
    }
    return 1;
}

// Run last. Where available, seccomp denies one syscall at a time in this
// test process only. The kernel still clears the TID on worker exit.
fn async_deny(number) {
    let f=h_take(32);let program=h_take(16);
    store64(f,0x20);store64(f+8,(number<<32)|0x01000015);
    store64(f+16,(0x00050001<<32)|6);store64(f+24,(0x7fff0000<<32)|6);
    store64(program,4);store64(program+8,f);
    return !syscall(157,38,1,0,0,0,0) && !syscall(317,1,0,program,0,0,0);
}
fn async_lifecycle(path) {
    let check=h_take(1024);let i=0;
    async_deny(202);
    while i<32 {
        let a=video_async_open_callback(6,4,1,native_callback(async_probe),0);
        h_assert(a,"start idle worker");
        let thread=load64(a+48);let stack=load64(thread+32);
        video_async_abort(a);
        h_assert(syscall(27,a,4096,check,0,0,0)==-12 && syscall(27,thread,4096,check,0,0,0)==-12 &&
                 syscall(27,stack,4096,check,0,0,0)==-12,"queue, thread or stack mapping leaked");
        i=i+1;
    }
    if async_deny(56) {
        let e=video_mp4_open(path,16,16,24,1,1,1,24);
        h_assert(e && !video_async_open(e,2) && video_mp4_frame(e,bytes_fill(check,128,1024)),
                 "clone failure retains movie ownership");
        video_mp4_abort(e);
    }
    return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(argc==2,"async scratch.mp4");let path=load64(argv+8);
    async_queue();async_failures(path);
    async_movie(path,66,34,19,0);async_movie(path,194,114,11,1);
    async_lifecycle(path);
    h_print(1,"Native async video queue, backpressure, errors and byte-identical MP4 passed\n");
    return 0;
}
