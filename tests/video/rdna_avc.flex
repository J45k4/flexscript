// Usage: rdna_avc KERNEL_DIR [MOVIE.mp4 ...]
// Compare the entire coded frame after every slice, before cropping and
// before publishing a reference picture. GPU time includes both transfers.
import "../../scripts/lib/host.flex";
import "../../libs/video/mp4.flex";
import "../../libs/video/rdna/avc.flex";

fn avcgt_now(t) {
    syscall(228,1,t,0,0,0,0);
    return 1000000000*load64(t)+load64(t+8);
}
fn avcgt_check(ctx,b,first,end,unused1,unused2) {
    let bytes=load64(b+48)*load64(b+56)*384;
    let frame=load64(b+176);let ref=load64(ctx+8);let t=ctx+40;
    bytes_copy(ref,frame,bytes);
    store64(b+176,ref);
    let start=avcgt_now(t);
    avc_filter_slice(b,first,end);
    store64(ctx+16,load64(ctx+16)+avcgt_now(t)-start);
    store64(b+176,frame);
    start=avcgt_now(t);
    let ok=vid_avc_gpu_filter(load64(ctx),b,first,end);
    store64(ctx+24,load64(ctx+24)+avcgt_now(t)-start);
    h_assert(ok && !hsa_pending_sync,"AVC GPU dispatch");
    let i=bytes_common_prefix(ref,frame,bytes);
    if i!=bytes {
        h_print(2,h_cat3("slice ",h_int(load64(ctx+32)),h_cat(" first ",h_int(first))));
        h_print(2,h_cat3(" byte ",h_int(i),h_cat(" expected ",h_int(load8(ref+i)))));
        h_die(h_cat(" got ",h_int(load8(frame+i))));
    }
    store64(ctx+32,load64(ctx+32)+1);
    return 1;
}
fn avcgt_open(dir,b) {
    let ctx=h_zero(h_take(56),56);
    store64(ctx,vid_avc_gpu_open(dir,b));
    h_assert(load64(ctx),"AVC GPU modules");
    store64(ctx+8,h_take(load64(b+48)*load64(b+56)*384));
    return ctx;
}
fn avcgt_close(ctx) {
    h_print(1,h_cat3("  ",h_int(load64(ctx+32))," slices"));
    h_print(1,h_cat3("  CPU ",h_int(load64(ctx+16)/1000)," us"));
    h_print(1,h_cat3("  RDNA ",h_int(load64(ctx+24)/1000)," us\n"));
    vid_avc_gpu_close(load64(ctx));
    h_assert(hsa_is_open && !hsa_pending_sync,"shared HSA lifetime");
    return 0;
}

// Bias neighbouring samples towards the filter thresholds. Include dense
// intra edges, 8x8 suppression, distinct chroma QPs, swapped list entries
// and motion differences on either side of the quarter-pel threshold.
fn avcgt_pattern(b,n,t) {
    let r=t+61;let i=0;
    let frame=load64(b+176);let meta=load64(b+192);let mvs=load64(b+200);
    while i<n*384 {
        r=(r*1664525+1013904223)&0xffffffff;
        let value=112+((r>>24)&15);
        if (t&3)==1 {value=avc_db_clip((r>>27)-8,0,255);}
        if (t&3)==2 {value=255-((r>>24)&7);}
        store8(frame+i,value);i=i+1;
    }
    i=0;
    while i<n {
        let m=meta+32*i;
        r=(r*1664525+1013904223)&0xffffffff;
        let qp=(r>>16)%52;if !(t&3) {qp=51;}
        store8(m,qp);store8(m+1,avc_chroma_qp(qp+6));
        store8(m+31,avc_chroma_qp(qp-6)<<2);
        store8(m+2,!(t&3) || ((t&3)==3 && (r&8)));
        store8(m+3,(t&1) && (r&4));
        let k=0;
        while k<16 {
            r=(r*1664525+1013904223)&0xffffffff;
            store8(m+4+k,(t&3)==1 && (r&32));
            let cell=mvs+384*i+24*k;
            let swap=(r>>16)&1;
            let dx= -32768+((r>>25)&7);let dy=32767-((r>>28)&7);
            store64(cell+12*swap,0x141|avc_mv_xy(dx,dy));
            store64(cell+12*(1-swap),0x241|avc_mv_xy(-3,-8));
            k=k+1;
        }
        i=i+1;
    }
    store64(b+232,t&2);
    store64(b+240,2*(t%13)-12);store64(b+248,12-2*((t*7)%13));
    return 0;
}
fn avcgt_busy(dir,g,b) {
    // Simulate another owner's pending signal on this known idle queue.
    h_assert(!hsa_pending_sync,"idle test queue");
    hsa_pending_sync=1;
    let ok=!vid_avc_gpu_open(dir,b) && !vid_avc_gpu_filter(g,b,0,1) && hsa_pending_sync;
    hsa_pending_sync=0;
    h_assert(ok,"busy HSA queue");
    return 0;
}
fn avcgt_grid(dir,cols,rows) {
    let mark=h_mark();let n=cols*rows;
    let config=h_zero(h_take(256),256);
    store64(config+48,cols);store64(config+56,rows);
    let ctx=avcgt_open(dir,config);let g=load64(ctx);
    // Replace both the decoder and the picture storage after opening.
    let b=bytes_copy(h_take(256),config,256);
    store64(b+176,h_take(384*n));store64(b+192,h_take(32*n));store64(b+200,h_take(384*n));
    h_assert(!vid_avc_gpu_filter(g,b,-1,n) && !vid_avc_gpu_filter(g,b,0,n+1),"slice bounds");
    if n==1 {
        avcgt_busy(dir,g,b);
        h_assert(!vid_avc_gpu_open("",b) && hsa_is_open,"recoverable module failure");
        store64(b+232,1);store64(load64(b+176),12345);
        h_assert(vid_avc_gpu_filter(g,b,0,1) && load64(load64(b+176))==12345,"disabled filter");
    }
    let t=0;
    while t<52 {
        avcgt_pattern(b,n,t);
        let first=0;let end=n;
        if t&4 {
            first=(t*7)%n;
            end=first+1+(t*11)%(n-first);
        }
        avcgt_check(ctx,b,first,end,0,0);t=t+1;
    }
    h_print(1,h_cat3(h_int(cols),"x",h_cat(h_int(rows)," macroblocks")));
    avcgt_close(ctx);h_reset(mark);
    return 0;
}

fn avcgt_movie(dir,path) {
    h_print(1,path);
    let r=video_read_open(path);h_assert(r && video_codec(r)==VIDEO_AVC,"AVC track");
    let w=video_width(r);let h=video_height(r);
    let b=avc_open(video_config(r),video_config_size(r),w,h);h_assert(b,"avcC");
    let ctx=avcgt_open(dir,b);let filter=native_callback(avcgt_check);
    h_assert(filter,"AVC test callback");
    let i=0;
    while i<video_frames(r) {
        let out=avc_decode_into(b,video_packet(r,i),video_sample_size(r,i),0,filter,ctx);
        h_assert(out,"AVC picture");i=i+1;
    }
    h_print(1,h_cat3("  ",h_int(i)," pictures"));
    avcgt_close(ctx);avc_close(b);h_close(load64(r+8));return vid_drop_index(r);
}
fn main(argc,argv) {
    h_assert(argc>=2,"need kernel directory");
    let dir=load64(argv+8);
    if !hsa_open() {h_die(hsa_error());}
    h_print(1,h_cat("AVC deblocking on ",h_cat(hsa_device_name(),"\n")));
    avcgt_grid(dir,1,1);avcgt_grid(dir,1,7);avcgt_grid(dir,11,1);avcgt_grid(dir,13,9);
    let i=2;
    while i<argc {
        let mark=h_mark();
        avcgt_movie(dir,load64(argv+8*i));
        h_reset(mark);i=i+1;
    }
    return hsa_close();
}
