// Native encoder checks and a packet-by-packet harness for avc_high.py.
import "../../scripts/lib/host.flex";
import "../../libs/video/avc_high.flex";

fn high_test_cabac() {
    let c=h_take(1056);let tables=h_take(320);avc_cab_tables(tables);
    let buf=h_take(32768);let b=h_zero(h_take(8192),8192);
    let i=0;
    while i<156 {
        let kind=1+i%3;let qp=i%52;let n=i;
        if i>=32 {n=4096;}
        avch_cab_init(c,tables,kind,qp,buf,buf+32768);
        let seed=i+471;let k=0;
        while k<n {
            seed=(seed*1664525+1013904223)&4294967295;
            let x=seed>>16;
            if x%8==0 {avch_bypass(c,x,16);}
            else if x%16==1 {avch_continue(c);}
            else {avch_bin(c,x%460,seed&8192);}
            k=k+1;
        }
        h_assert(avch_terminate(c),"arithmetic termination");
        let end=(load64(c+488)-buf)*8-1;let last=load8(load64(c+488)-1);
        h_assert(last,"CABAC stop bit");
        while !(last&1) {last=last>>1;end=end-1;}
        store64(b,buf);store64(b+8,0);store64(b+16,end);
        h_assert(avc_cab_init(b,kind,0,qp),"CABAC decoder init");
        k=0;seed=i+471;
        while k<n {
            seed=(seed*1664525+1013904223)&4294967295;
            let x=seed>>16;
            if x%8==0 {
                let j=0;let v=0;
                while j<16 {v=2*v+avc_cab_bypass(b);j=j+1;}
                h_assert(v==x,"bypass word");
            }else if x%16==1 {h_assert(!avc_cab_end(b),"end_of_slice_flag zero");}
            else {h_assert(avc_cab_bin(b,x%460)==((seed&8192)!=0),"CABAC decision");}
            k=k+1;
        }
        h_assert(avc_cab_end(b) && !avc_error(b) && load64(b+8)==end+1 &&
                 h_bytes(c,b+4112,460),"final interval and adapted contexts");
        i=i+1;
    }
    avch_cab_init(c,tables,1,25,buf,buf+1);
    h_assert(!avch_terminate(c),"bounded arithmetic output");
    avch_cab_init(c,tables,1,25,buf,buf+4);
    h_assert(avch_byte(c,254) && avch_byte(c,255) && avch_byte(c,255) && avch_byte(c,256) &&
             vid_u32(buf)==0xff000000,"carry through outstanding bytes");
    // Two escaped cabac_zero_words. The last prevention byte has no
    // follower. Inside a NAL, a follower above three is still invalid.
    let padded=h_unhex("650180000003000003");
    bytes_copy(buf,padded,3);
    h_assert(!avch_pad(buf,3,8,192,1) && avch_pad(buf,3,9,192,1)==9 &&
             h_bytes(buf,padded,9),"cabac_zero_word bin bound");
    h_assert(avc_rbsp(b,buf,padded+1,8) && load64(b+16)==8 && avc_bits(b,8)==1,
             "terminal CABAC prevention byte");
    h_assert(!avc_rbsp(b,buf,h_unhex("018000000304"),6),"invalid internal prevention byte");
    return 1;
}

fn high_test_api() {
    h_assert(!video_high_open(0,2,24,1,4,21,0) && !video_high_open(2,3,24,1,4,21,1) &&
             !video_high_open(4098,4096,24,1,4,21,2) && !video_high_open(4096,4096,1000,1,4,21,2) &&
             !video_high_open(2,2,0,1,4,21,1) && !video_high_open(2,2,24,0,4,21,1) &&
             !video_high_open(2,2,24,1,0,21,1) && !video_high_open(2,2,24,1,4,52,1) &&
             !video_high_open(2,2,24,1,4,21,-1) && !video_high_open(2,2,24,1,4,21,9),
             "invalid High Profile parameters");
    h_assert(!video_high_config(0) && !video_high_config_size(0) && !video_high_next(0) &&
             !video_high_frame(0,0) && !video_high_yuv(0,0) && !video_high_write_annexb(0,1) &&
             !video_high_pts(0) && !video_high_dts(0) && !video_high_is_key(0) &&
             !video_high_finish(0) && !video_high_qp(0,12) && !video_high_close(0),"null encoder");
    let e=video_high_open(2,2,1,4294967295,9,0,8);let raw=h_zero(h_take(16),16);
    h_assert(e && !video_high_next(e) && !video_high_size(e) && !video_high_write_annexb(e,1) &&
             !video_high_qp(e,-1) && !video_high_qp(e,52) &&
             !video_high_set_threads(e,-1) && !video_high_set_threads(e,13),"empty queue");
    h_assert(video_high_frame(e,raw) && !video_high_frame(e,raw) && video_high_next(e) &&
             video_high_is_key(e) && !video_high_write_annexb(e,-1) && !video_high_next(e),
             "undrained packet preserved");
    h_assert(!video_high_yuv(e,0) && !video_high_frame(e,raw) && !video_high_finish(e),
             "sticky input failure");
    video_high_close(e);
    e=video_high_open(2,2,24,1,10,15,2);
    h_assert(e && video_high_finish(e) && video_high_finish(e) && !video_high_next(e) &&
             !video_high_frame(e,raw) && !video_high_qp(e,20),"empty finish and end of input");
    return video_high_close(e);
}

// Exact temporal interpolation of three B pictures between two different
// anchors. Overwrite the source immediately after every submission.
fn high_test_bipred() {
    let e=video_high_open(16,16,24,1,24,0,3);
    let b=avc_open(video_high_config(e),video_high_config_size(e),16,16);
    h_assert(b && load64(b+3712)==2 && load64(b+3936)==2,"implicit bipred config");
    let raw=h_take(384);let t=0;let emitted=0;
    while t<5 {
        bytes_fill(raw,40+20*t,256);bytes_fill(raw+256,50+10*t,64);bytes_fill(raw+320,210-15*t,64);
        h_assert(video_high_yuv(e,raw),"interpolation frame");
        bytes_fill(raw,0,384);let packet=video_high_next(e);
        while packet {
            let pts=video_high_pts(e);let decoded=avc_decode(b,packet,video_high_size(e));
            h_assert(decoded && pts==load8("04123"+emitted)-48 && video_high_dts(e)==emitted,
                     "decode-order timestamps");
            h_assert(load8(decoded)==40+20*pts && load8(decoded+256)==50+10*pts &&
                     load8(decoded+320)==210-15*pts,"weighted Y, Cb and Cr");
            if pts && pts<4 {
                let cell=load64(b+200);
                h_assert((load8(load64(b+192)+30)&3)==3 && avc_mv_ref(cell,0)==0 &&
                         avc_mv_ref(cell,1)==0 && avc_mv_id(cell,0)!=avc_mv_id(cell,1) &&
                         load64(b+6144+24)==0 && load64(b+7168+24)==8 &&
                         avc_mc_implicit(b,0,8)==16*pts,"two-reference B-skip");
            }
            emitted=emitted+1;packet=video_high_next(e);
        }
        if t<4 {h_assert(emitted==1,"lookahead before P anchor");}
        t=t+1;
    }
    h_assert(emitted==5 && video_high_finish(e) && !video_high_next(e),"complete B group");
    avc_close(b);return video_high_close(e);
}
fn high_pattern(p,w,h,t) {
    let i=0;let seed=233+173*t;
    while i<w*h*3/2 {
        let x=i%w;let y=i/w;let z=x+t*(1+2*(y>h/2));
        let v=((z*23+y*19)^(z*y))&255;
        if t%11==4 {v=255*((x+y)&1);}
        if t%11==5 {v=0;}
        if t%11==6 {v=255;}
        if t%11==7 || t%11==8 {
            seed=(seed*1664525+1013904223)&4294967295;v=seed>>24;
        }
        store8(p+i,v);i=i+1;
    }
    return p;
}
fn high_test_pcm() {
    let e=video_high_open(32,16,24,1,8,0,0);
    let b=avc_open(video_high_config(e),video_high_config_size(e),32,16);
    let raw=high_pattern(h_take(768),32,16,7);
    h_assert(e && b && video_high_yuv(e,raw),"dense picture");
    let p=video_high_next(e);let bytes=video_high_size(e);
    h_assert(p && bytes>768,"PCM packet beyond input size");
    let decoded=avc_decode(b,p,bytes);
    h_assert(decoded && h_bytes(decoded,raw,768),"PCM sample values");
    let m=load64(b+192);
    h_assert(load8(m+29)==7 && load8(m+61)==7 && load8(m+4)==16 && load8(m+36)==16,
             "consecutive CABAC PCM restarts");
    h_assert(!video_high_next(e) && video_high_yuv(e,raw),"reuse after dense picture");
    p=video_high_next(e);bytes=video_high_size(e);
    h_assert(p && bytes<20,"P-skip after PCM");
    decoded=avc_decode(b,p,bytes);
    h_assert(decoded && h_bytes(decoded,raw,768),"P-skip sample values");
    avc_close(b);return video_high_close(e);
}
fn high_test_sequence(w,h,frames,interval,bs,parallel) {
    let mark=h_mark();let raw=h_take(w*h*3/2);let seen=h_zero(h_take(frames),frames);
    let e=video_high_open(w,h,30000,1001,interval,20,bs);
    h_assert(e && video_high_set_threads(e,1),"serial encoder");
    let other=0;
    if parallel {
        other=video_high_open(w,h,30000,1001,interval,20,bs);
        h_assert(other && video_high_set_threads(other,3),"parallel encoder");
    }
    let config=video_high_config(e);let len=video_high_config_size(e);
    let b=avc_open(config,len,w,h);let recon=load64(e+8);
    h_assert(b && load8(config+1)==100 && vid_u32(config+len-4)==0xfdf8f800 &&
             load64(b+3880)==1 && load64(b+3944)==1 && load64(b+88)==8 &&
             !avc_full_range(b) && avc_matrix(b)==1,"High CABAC config");
    let padded=load64(b+48)*load64(b+56)*384;let t=0;let emitted=0;
    while t<=frames {
        if t==frames {
            h_assert(video_high_finish(e) && (!other || video_high_finish(other)),"flush tail");
        }else {
            high_pattern(raw,w,h,t);
            let qp=(t*17)%52;
            h_assert(video_high_qp(e,qp) && video_high_yuv(e,raw),"submit display-order frame");
            if other {h_assert(video_high_qp(other,qp) && video_high_yuv(other,raw),"parallel frame");}
        }
        let packet=video_high_next(e);
        while packet {
            let pts=video_high_pts(e);let n=video_high_size(e);let key=!(pts%interval);
            let disposable=pts<emitted;
            h_assert(pts>=0 && pts<=t && pts<frames && !load8(seen+pts) && video_high_dts(e)==emitted &&
                     pts>=emitted-1 && pts<=emitted+bs && video_high_is_key(e)==key &&
                     (!key || pts==emitted) && n==vid_u32(packet)+4 &&
                     (load8(packet+4)&31)==1+4*key && !(load8(packet+4)&96)==disposable,
                     "packet length, IDR and PTS/DTS");
            if other {
                let q=video_high_next(other);
                h_assert(q && n==video_high_size(other) && pts==video_high_pts(other) &&
                         h_bytes(packet,q,n),"thread-dependent output");
            }
            let decoded=avc_decode_coded(b,packet,n,0,0,0);
            h_assert(decoded && load64(b+3904)==2*(pts%interval) && load64(b+224)==(pts*17)%52,
                     "POC wrap and QP captured at submission");
            if !disposable {
                h_assert(h_bytes(decoded,load64(load64(recon+3736)),padded),"filtered anchor drift");
            }else if load64(e+17424)==load64(e+17416) {
                // Only the final B of the group remains in the reusable slot.
                avc_filter_slice(recon,0,padded/384);
                h_assert(h_bytes(decoded,load64(recon+176),padded),"filtered B drift");
            }
            store8(seen+pts,1);emitted=emitted+1;packet=video_high_next(e);
        }
        if other {h_assert(!video_high_next(other),"parallel queue length");}
        t=t+1;
    }
    h_assert(emitted==frames && video_high_finish(e) && !video_high_next(e) &&
             !video_high_yuv(e,raw),"end of sequence");
    avc_close(b);video_high_close(e);video_high_close(other);h_reset(mark);
    return 1;
}

// Interoperability mode. Input on stdin, Annex B to the requested file,
// metadata plus the native decode in packet order on stdout.
fn high_fixture(argv,cycle) {
    let w=h_number(load64(argv+8));let h=h_number(load64(argv+16));
    let frames=h_number(load64(argv+24));let key=h_number(load64(argv+32));
    let qp=h_number(load64(argv+40));let bs=h_number(load64(argv+48));
    let rgba=h_number(load64(argv+56));let threads=h_number(load64(argv+64));
    let e=video_high_open(w,h,24000,1001,key,qp,bs);
    h_assert(e && video_high_set_threads(e,threads),"fixture encoder");
    let b=avc_open(video_high_config(e),video_high_config_size(e),w,h);h_assert(b,"fixture decoder");
    let fd=syscall(2,load64(argv+72),577,438,0,0,0);h_assert(fd>=0,"fixture path");
    let size=w*h*3/2;let bytes=size;if rgba {bytes=4*w*h;}
    let raw=h_take(bytes);let meta=h_take(32);let t=0;let emitted=0;
    while t<=frames {
        if t==frames {h_assert(video_high_finish(e),"fixture flush");}
        else {
            if cycle {h_assert(video_high_qp(e,(t*17+qp)%52),"fixture QP");}
            let at=0;
            while at<bytes {
                let n=syscall(0,0,raw+at,bytes-at,0,0,0);h_assert(n>0,"fixture input");
                at=at+n;
            }
            if rgba {h_assert(video_high_frame(e,raw),"RGBA frame");}
            else {h_assert(video_high_yuv(e,raw),"YUV frame");}
        }
        let packet=video_high_next(e);
        while packet {
            let n=video_high_size(e);let pts=video_high_pts(e);
            h_assert(video_high_write_annexb(e,fd) && vid_u32(packet)+4==n,"Annex B write");
            let yuv=avc_decode(b,packet,n);h_assert(yuv,"fixture packet decode");
            let i=0;let tr8=0;let bi=0;let explicit=0;let skipped=0;
            while i<load64(b+48)*load64(b+56) {
                let m=load64(b+192)+32*i;let flags=load8(m+30);
                tr8=tr8+load8(m+3);skipped=skipped+(flags&1);
                if !(load8(packet+4)&96) {
                    let mv=load64(b+200)+384*i;
                    if avc_mv_ref(mv,0)>=0 && avc_mv_ref(mv,1)>=0 {
                        bi=bi+1;explicit=explicit+!(flags&2);
                    }
                }
                i=i+1;
            }
            vid_put32(meta,pts);vid_put32(meta+4,video_high_dts(e));vid_put32(meta+8,n);
            vid_put32(meta+12,video_high_is_key(e));vid_put32(meta+16,tr8);
            vid_put32(meta+20,bi);vid_put32(meta+24,explicit);vid_put32(meta+28,skipped);
            h_assert(file_atomic_write(1,meta,32) && file_atomic_write(1,yuv,size),"fixture stdout");
            emitted=emitted+1;packet=video_high_next(e);
        }
        t=t+1;
    }
    h_assert(emitted==frames && !syscall(3,fd,0,0,0,0,0),"fixture output");
    avc_close(b);return video_high_close(e);
}
fn main(argc,argv) {
    if argc==10 || (argc==11 && h_equal(load64(argv+80),"cycle")) {
        return high_fixture(argv,argc==11);
    }
    h_assert(argc==1,"unexpected High Profile test arguments");
    high_test_cabac();high_test_api();high_test_bipred();high_test_pcm();
    high_test_sequence(2,2,12,1,8,0);high_test_sequence(2,46,19,7,0,0);
    high_test_sequence(30,18,313,273,8,0);high_test_sequence(64,34,60,11,1,0);
    high_test_sequence(194,126,14,9,3,1);
    h_print(1,"Native AVC High CABAC, reference, reorder and QP checks passed\n");
    return 0;
}
