// rdna_hevc_motion KERNEL_DIR [HEVC_MOVIE [MAX_FRAMES]]
// With no movie, exercise the motion callback directly. With a movie,
// compare independent decoders before filtering and after output packing.
import "../../scripts/lib/host.flex";
import "../../libs/video/mp4.flex";
import "../../libs/video/rdna/hevc_motion.flex";

fn hmc_same(cpu,gpu,n,b) {
    let i=bytes_common_prefix(cpu,gpu,n);
    if i<n {
        h_print(2,h_cat("POC ",h_int(hevc_poc(b))));
        h_print(2,h_cat(" byte ",h_int(i)));
        h_print(2,h_cat(" CPU ",h_int(load8(cpu+i))));
        h_print(2,h_cat(" RDNA ",h_int(load8(gpu+i))));
        h_die("HEVC motion mismatch");
    }
    return 1;
}
fn hmc_weights(b,frame) {
    store64(b+664,frame!=0);
    store64(b+672,frame&7);store64(b+680,7-(frame&7));
    let i=0;
    while i<4 {
        let c=0;
        // Two L0 indices deliberately point at the same DPB slot.
        let row=hevc_ref(b,i>>1,i&1);
        store64(row,b+1056+32*(i==2));
        while c<3 {
            let weight=(1<<hevc_denom(b,c))+((frame*71+123*i+33*c)&255)-128;
            let offset=((frame*61+91*i+79*c)&255)-128;
            store64(row+8+16*c,weight);
            store64(row+16+16*c,offset<<(hevc_depth(b)-8));
            c=c+1;
        }
        i=i+1;
    }
    return 0;
}
fn hmc_pattern(b,g,expected,frame) {
    let w=hevc_width(b);let n=load64(b+528);let max=(1<<hevc_depth(b))-1;
    h_assert(hevc_current(b),"HEVC synthetic slot");
    hmc_weights(b,frame);store64(b+568,frame);
    let pic=load64(load64(b+496));let k=0;
    while k<n/16 {
        let x=(4*k)%w;let y=4*((4*k)/w);
        // Every luma and chroma phase, negative displacement and extended
        // borders, including signed-16 extremes in opposite directions.
        let dx=(k&7)-4;let dy=((k>>3)&7)-4;
        if k%73==0 {dx= -32768;dy=32767;}
        if k%79==1 {dx=32767;dy= -32768;}
        let a=hevc_ip_pack((k+frame)&1,dx,dy);
        let d=hevc_ip_pack(((k>>1)+frame)&1,dy,dx);
        if (k+frame)%3==0 {a=0;}else if (k+frame)%3==1 {d=0;}
        hevc_ip_store(b,x,y,4,4,a,d);
        let m=hevc_meta(b,x,y);store8(m+5,1);
        if k&1 {store8(m+2,load8(m+2)|64);}
        hevc_ip_predict(b,0,x,y,4,4,a,d);
        hevc_ip_predict(b,1,x>>1,y>>1,2,2,a,d);
        hevc_ip_predict(b,2,x>>1,y>>1,2,2,a,d);
        k=k+1;
    }
    bytes_copy(expected,pic,4*n);
    let i=0;
    while i<3*n {
        let delta=((i*53+frame*17)&127)-64;
        if i%106==0 {delta= -32768;}
        if i%118==0 {delta=32767;}
        hevc_put16(expected+i,hevc_clip(hevc_get16(pic+i)+delta,0,max));
        hevc_put16(pic+i,delta);i=i+2;
    }
    // The first and last blocks are already complete, one as an inter
    // neighbour, the other marked intra. Neither can be predicted twice.
    let m=hevc_meta(b,0,0);
    h_assert(hevc_ip_border_block(b,m,0,0,0),"HEVC border reconstruction");
    let last=hevc_meta(b,w-1,hevc_height(b)-1);
    h_assert(hevc_ip_border_block(b,last,w-1,hevc_height(b)-1,0),"HEVC last block");
    store8(last+2,16);store8(last+5,1);
    if !frame {
        // A bad device-side list index must reject the entire picture
        // without exposing a partial result or stranding the HSA queue.
        let bad=m+8;let idx=load8(bad+6);store8(bad+6,3);
        let before=bytes_copy(h_take(4*n),pic,4*n);
        h_assert(!ffi_call(load64(g),g,b,0,0,0,0) && !hsa_pending_sync,"HEVC bad reference index");
        hmc_same(before,pic,4*n,b);store8(bad+6,idx);
    }
    h_assert(ffi_call(load64(g),g,b,0,0,0,0) && !hsa_pending_sync,"HEVC motion callback");
    return hmc_same(expected,pic,4*n,b);
}
fn hmc_patterns(dir,depth,w,h) {
    let n=w*h;let b=h_zero(h_take(HEVC_STATE_BYTES),HEVC_STATE_BYTES);
    store64(b+48,w);store64(b+56,h);store64(b+64,depth);store64(b+160,2);
    store64(b+504,h_take(n/2));store64(b+528,n);
    store64(b+608,2);store64(b+616,2);
    store64(b+1024,h_take(4*n));
    let k=1;
    while k<=2 {
        let slot=b+1024+32*k;let ref=h_take(4*n);
        store64(slot,ref);store64(slot+8,2*k-3);store64(slot+16,1);
        let i=0;
        while i<3*n {
            let v=i*i*171+(i>>2)*113+i*k*53+29*k;
            hevc_put16(ref+i,v&((1<<depth)-1));i=i+2;
        }
        k=k+1;
    }
    let g=vid_hevc_motion_open(dir,b);if !g {h_die(hsa_error());}
    h_assert(!ffi_call(load64(g),g,b,0,0,0,0),"HEVC missing slot");
    h_assert(hevc_current(b),"HEVC synthetic current");
    store64(b+64,18-depth);
    h_assert(!ffi_call(load64(g),g,b,0,0,0,0),"HEVC changed depth");
    store64(b+64,depth);
    // Simulate another owner's pending signal on this known idle queue.
    h_assert(!hsa_pending_sync,"idle test queue");hsa_pending_sync=1;
    let busy=!ffi_call(load64(g),g,b,0,0,0,0) && !vid_hevc_motion_open(dir,b) && hsa_pending_sync;
    hsa_pending_sync=0;
    h_assert(busy,"HEVC busy queue");
    let expected=h_take(4*n);let frame=0;
    while frame<=8 {hmc_pattern(b,g,expected,frame);frame=frame+1;}
    return vid_hevc_motion_close(g);
}

fn hmc_time(t) {
    syscall(228,1,t,0,0,0,0);return load64(t)*1000000000+load64(t+8);
}
fn hmc_before_filter(t,b,c,d,e,f) {
    let ns=hmc_time(t+48)-load64(t+16);let side=load64(t+8);
    if side<2 {store64(t+24+side*8,load64(t+24+side*8)+ns);}
    let pic=load64(load64(b+496));let n=4*load64(b+528);
    if !side {
        bytes_copy(load64(t),pic,n);
        if !hevc_slice_type(b) {store64(t+40,load64(t+40)+1);}
    }else {hmc_same(load64(t),pic,n,b);}
    return hevc_filter(b);
}
fn hmc_reject(g,b,c,d,e,f) {return 0;}
fn hmc_decoder(r) {
    let b=hevc_open(video_config(r),video_config_size(r),video_width(r),video_height(r));
    h_assert(b,"HEVC configuration");return b;
}
fn hmc_movie(dir,path,limit) {
    let r=video_read_open(path);
    h_assert(r && video_codec(r)==VIDEO_HEVC,"open HEVC movie");
    let old=hmc_decoder(r);let g=vid_hevc_motion_open(dir,old);
    if !g {h_die(hsa_error());}
    // Replace the decoder as on seek, then alternate the same motion
    // handle between two independent DPBs during the first few pictures.
    let cpu=hmc_decoder(r);let gpu=hmc_decoder(r);hevc_close(old);
    let mixed=hmc_decoder(r);
    let t=h_zero(h_take(64),64);store64(t,h_take(4*load64(cpu+528)));
    let cb=native_callback(hmc_before_filter);
    let reject=h_take(8);store64(reject,native_callback(hmc_reject));
    let bytes=video_width(r)*video_height(r)*3/2*(1+(hevc_depth(cpu)==10));
    let frames=video_frames(r);if limit && limit<frames {frames=limit;}
    let i=0;
    while i<frames {
        let p=video_packet(r,i);let n=video_sample_size(r,i);
        store64(t+8,0);store64(t+16,hmc_time(t+48));
        let a=hevc_decode_into(cpu,p,n,0,cb,t);h_assert(a,"HEVC CPU decode");
        if reject && hevc_slice_type(cpu)!=2 {
            let prev=hevc_poc(gpu);
            h_assert(!hevc_decode_with(gpu,p,n,0,cb,t,reject) && hevc_poc(gpu)==prev &&
                     !hevc_deferred(gpu),"HEVC failed motion rollback");
            reject=0;
        }
        store64(t+8,1);store64(t+16,hmc_time(t+48));
        let b=hevc_decode_with(gpu,p,n,0,cb,t,g);
        h_assert(b && !hsa_pending_sync,"HEVC GPU decode");hmc_same(a,b,bytes,gpu);
        if i<8 {
            let motion=g;if i&1 {motion=0;}
            store64(t+8,2);
            let c=hevc_decode_with(mixed,p,n,0,cb,t,motion);
            h_assert(c,"HEVC interleaved decode");hmc_same(a,c,bytes,mixed);
        }
        i=i+1;
    }
    h_print(1,h_cat3(path," frames=",h_int(frames)));
    h_print(1,h_cat(" depth=",h_int(hevc_depth(cpu))));
    h_print(1,h_cat(" B=",h_int(load64(t+40))));
    h_print(1,h_cat(" cpu_before_filter_us=",h_int(load64(t+24)/1000)));
    h_print(1,h_cat(" rdna_before_filter_us=",h_int(load64(t+32)/1000)));
    h_print(1,"\n");
    vid_hevc_motion_close(g);hevc_close(cpu);hevc_close(gpu);hevc_close(mixed);
    h_close(load64(r+8));vid_drop_index(r);return 0;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(argc>=2 && argc<=4,"rdna_hevc_motion KERNEL_DIR [HEVC_MOVIE [MAX_FRAMES]]");
    if !hsa_open() {h_die(hsa_error());}
    h_print(1,h_cat3("HEVC motion on ",hsa_device_name(),"\n"));
    let dir=load64(argv+8);
    if argc==2 {
        hmc_patterns(dir,8,8,8);hmc_patterns(dir,10,8,8);
        hmc_patterns(dir,8,136,88);hmc_patterns(dir,10,136,88);
        h_print(1,"HEVC Main and Main 10 synthetic motion passed\n");
    }else {
        let limit=0;if argc==4 {limit=h_number(load64(argv+24));}
        hmc_movie(dir,load64(argv+16),limit);
    }
    h_assert(hsa_is_open && !hsa_pending_sync,"HEVC shared HSA session");
    return hsa_close();
}
