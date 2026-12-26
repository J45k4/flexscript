// Usage: rdna_hevc KERNEL_DIR [HEVC_MOVIE [MAX_FRAMES]]
// Compare the entire coded DPB slot, including invisible cropped samples
// and the motion records, before making the GPU result the next reference.
import "../../scripts/lib/host.flex";
import "../../libs/video/mp4.flex";
import "../../libs/video/rdna/hevc.flex";

fn rdna_hevc_time(tmp) {
    syscall(228,1,tmp,0,0,0,0);
    return load64(tmp)*1000000000+load64(tmp+8);
}
fn rdna_hevc_check(t,b,first,end,unused1,unused2) {
    let slot=load64(b+496);let picture=load64(slot);let cpu=load64(t+8);
    let bytes=4*load64(b+528);
    bytes_copy(cpu,picture,bytes);store64(slot,cpu);
    let start=rdna_hevc_time(t+48);let ok=hevc_filter(b);
    let elapsed=rdna_hevc_time(t+48)-start;store64(slot,picture);
    h_assert(ok,"HEVC CPU filter");
    store64(t+16,load64(t+16)+elapsed);
    start=rdna_hevc_time(t+48);
    ok=vid_hevc_gpu_filter(load64(t),b);
    elapsed=rdna_hevc_time(t+48)-start;
    if !ok {h_die(hsa_error());}
    store64(t+24,load64(t+24)+elapsed);
    h_assert(!hsa_pending_sync,"HEVC incomplete dispatch");
    let n=bytes_common_prefix(cpu,picture,bytes);
    if n<bytes {
        h_print(2,h_cat("POC ",h_int(hevc_poc(b))));
        h_print(2,h_cat(" byte ",h_int(n)));
        h_print(2,h_cat(" CPU ",h_int(load8(cpu+n))));
        h_print(2,h_cat(" RDNA ",h_int(load8(picture+n))));
        h_die("HEVC DPB mismatch");
    }
    if !hevc_slice_type(b) {store64(t+32,load64(t+32)+1);}
    if hevc_sao_luma(b) || hevc_sao_chroma(b) {store64(t+40,load64(t+40)+1);}
    if hevc_deblock(b) {store64(t+64,load64(t+64)+1);}
    if load64(b+392) {
        let p=load64(b+504)+2;let stop=p+load64(b+528)/2;
        while p<stop {
            if load8(p)&64 {store64(t+72,load64(t+72)+1);}
            p=p+8;
        }
    }
    return 1;
}
fn rdna_hevc_decoder(r) {
    return hevc_open(video_config(r),video_config_size(r),video_width(r),video_height(r));
}
fn rdna_hevc_context(dir,b) {
    let g=vid_hevc_gpu_open(dir,b);if !g {h_die(hsa_error());}
    let t=h_zero(h_take(80),80);
    store64(t,g);store64(t+8,h_take(4*load64(b+528)));
    return t;
}

// Partial CTUs, every edge direction, wrapped bands, both reference
// pairings and one-sided bypass. Vary the offsets between calls and use
// every combination of deblocking and the two plane enables.
fn rdna_hevc_patterns(dir,depth,log,w,h,frames) {
    let n=w*h;let size=1<<log;
    let cols=(w+size-1)>>log;let rows=(h+size-1)>>log;
    let b=h_zero(h_take(HEVC_STATE_BYTES),HEVC_STATE_BYTES);
    store64(b+48,w);store64(b+56,h);store64(b+64,depth);store64(b+72,log);
    store64(b+352,8);store64(b+360,-12);store64(b+392,1);
    store64(b+1024,h_take(4*n));store64(b+504,h_take(n/2));
    store64(b+512,h_take(256*cols*rows));store64(b+520,h_take(2*n));
    store64(b+528,n);store64(b+536,cols);store64(b+544,rows);
    let t=rdna_hevc_context(dir,b);let g=load64(t);
    h_assert(!vid_hevc_gpu_filter(g,b),"HEVC missing slot");
    h_assert(hevc_current(b),"HEVC synthetic slot");
    store64(b+64,18-depth);
    h_assert(!vid_hevc_gpu_filter(g,b),"HEVC configuration changed");
    store64(b+64,depth);store64(b+24,1);
    h_assert(!vid_hevc_gpu_filter(g,b),"HEVC damaged slice");
    store64(b+24,0);
    // A caller's outstanding signal must remain theirs, even for a no-op.
    h_assert(!hsa_pending_sync,"idle before busy-guard test");hsa_pending_sync=1;
    h_assert(!vid_hevc_gpu_filter(g,b) && !vid_hevc_gpu_open(dir,b)
        && hsa_pending_sync,"HEVC busy queue");
    hsa_pending_sync=0;
    let frame=0;
    while frame<frames {
        store64(b+688,frame&1);store64(b+696,(frame>>1)&1);
        store64(b+704,(frame>>2)&1);store64(b+712,2*(frame%13)-12);
        store64(b+720,12-2*((frame*5)%13));store64(b+568,frame);
        let i=0;
        while i<3*n/2 {
            let v=(52+((i>>3)&7)+((i>>9)&7))<<(depth-8);
            if frame&8 {v=(i*37+frame)&((1<<depth)-1);}
            hevc_put16(load64(b+1024)+2*i,v);i=i+1;
        }
        i=0;
        while i<n/16 {
            let p=load64(b+504)+8*i;
            let flags=3+12*((i>>3)&1)+16*(((i>>1)+frame)%4)+64*((i>>1)%7==0);
            store8(p+2,flags);store8(p+3,32+((i+frame)&31));
            let q=load64(b+1024)+3*n+16*i;
            bytes_store32(q,3-6*(i&1));bytes_store32(q+8,6*(i&1)-3);
            hevc_put16(q+4,(i%7)-3);hevc_put16(q+12,2-(i%5));
            if i%11==10 {store64(q+8,2147483647);}
            i=i+1;
        }
        i=0;
        while i<cols*rows*3 {
            let p=load64(b+512)+256*(i/3)+64*(i%3);
            let kind=(i+frame)%6;
            store8(p,vid_min(kind,2));store8(p+1,kind-2);
            let limit=(1<<(depth-5))-1;
            bytes_fill(p+8,32,32);
            if kind==1 {
                store8(p+38,32-limit);store8(p+39,32+limit);
                store8(p+8,32+limit);store8(p+9,32-limit);
            }else {
                store8(p+8,32+limit);store8(p+9,31+limit);
                store8(p+11,32-limit);store8(p+12,33-limit);
            }
            i=i+1;
        }
        rdna_hevc_check(t,b,0,0,0,0);frame=frame+1;
    }
    return vid_hevc_gpu_close(g);
}
fn rdna_hevc_movie(dir,path,limit) {
    let r=video_read_open(path);
    h_assert(r && video_codec(r)==VIDEO_HEVC,"open HEVC movie");
    let old=rdna_hevc_decoder(r);h_assert(old,"hvcC");
    let t=rdna_hevc_context(dir,old);
    // As on a seek, replace the decoder and keep the GPU context.
    let b=rdna_hevc_decoder(r);hevc_close(old);h_assert(b,"new decoder");
    let frames=video_frames(r);
    if limit && limit<frames {frames=limit;}
    let callback=native_callback(rdna_hevc_check);h_assert(callback,"HEVC filter callback");
    let i=0;
    while i<frames {
        let out=hevc_decode_into(b,video_packet(r,i),video_sample_size(r,i),0,callback,t);
        h_assert(out,"HEVC decode");i=i+1;
    }
    h_print(1,h_cat3(path," frames=",h_int(frames)));
    h_print(1,h_cat(" depth=",h_int(hevc_depth(b))));
    h_print(1,h_cat(" B=",h_int(load64(t+32))));
    h_print(1,h_cat(" SAO=",h_int(load64(t+40))));
    h_print(1,h_cat(" DB=",h_int(load64(t+64))));
    h_print(1,h_cat(" bypass_4x4=",h_int(load64(t+72))));
    h_print(1,h_cat(" cpu_filter_us=",h_int(load64(t+16)/1000)));
    h_print(1,h_cat(" gpu_filter_us=",h_int(load64(t+24)/1000)));
    h_print(1,"\n");
    vid_hevc_gpu_close(load64(t));hevc_close(b);
    h_close(load64(r+8));vid_drop_index(r);
    return 0;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(argc>=2 && argc<=4,"rdna_hevc KERNEL_DIR [HEVC_MOVIE [MAX_FRAMES]]");
    if !hsa_open() {h_die(hsa_error());}
    h_print(1,h_cat3("HEVC filtering on ",hsa_device_name(),"\n"));
    let limit=0;if argc==4 {limit=h_number(load64(argv+24));}
    let dir=load64(argv+8);
    if argc==2 {
        let log=4;
        while log<=6 {
            let mark=h_mark();
            rdna_hevc_patterns(dir,8,log,136,88,32);
            rdna_hevc_patterns(dir,10,log,136,88,32);
            h_reset(mark);log=log+1;
        }
        // The smallest coded picture and a direct-upload picture.
        rdna_hevc_patterns(dir,8,4,8,8,8);
        rdna_hevc_patterns(dir,10,6,1032,264,8);
        h_print(1,"HEVC Main and Main 10 synthetic filters passed\n");
    }else {rdna_hevc_movie(dir,load64(argv+16),limit);}
    h_assert(hsa_is_open && !hsa_pending_sync,"HEVC shared HSA session");
    hsa_close();return 0;
}
