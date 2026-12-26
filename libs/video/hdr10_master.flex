// Offline HDR10 content light measurement and lossless repackaging.
// The hot capture path never waits for a CPU readback or a second decode.
import "read.flex";
import "mux.flex";
import "hevc_enc_headers.flex";

// Maximum of display-referred R, G and B, in Q16 cd/m². PQ is monotonic,
// so a single EOTF evaluation after max(R', G', B') gives the same answer.
// Interpolate a 14-bit table to retain fractional codes after matrixing.
fn vh_max_rgb(table,code) {
    if code<=0 {return 0;}
    if code>=(1<<40) {return 655360000;}
    let p=table+(code>>26)*8;let a=load64(p);
    return a+(((load64(p+8)-a)*(code&67108863)+33554432)>>26);
}
fn vh_light_frame(table,p,w,h,results,frame) {
    let count=w*h;let c=count;let y=0;let total=0;let peak=0;
    while y<h {
        let i=y*w;let end=i+w;
        while i<end {
            // Rec. ITU-R BT.2020 NCL, limited range, Q40. Each 2x2
            // group shares its nearest Cb, Cr and therefore the same
            // largest chroma offset independent of the four Y values.
            let u=vh_component(p,c)-512;let v=vh_component(p,c+count/4)-512;
            let high=1809531078*v;let green= -201928657*u-701126570*v;
            if green>high {high=green;}
            if 2308728992*u>high {high=2308728992*u;}
            let j=i;
            while j<=i+w {
                let a=vh_max_rgb(table,(vh_component(p,j)-64)*1255150260+high);
                let b=vh_max_rgb(table,(vh_component(p,j+1)-64)*1255150260+high);
                if a>peak {peak=a;}if b>peak {peak=b;}
                total=total+a+b;j=j+w;
            }
            c=c+1;i=i+2;
        }
        y=y+2;
    }
    if peak>load64(results) {store64(results,peak);store64(results+16,frame);}
    if total>load64(results+8) {store64(results+8,total);store64(results+24,frame);}
    return 1;
}
fn vh_measure(r,results) {
    let w=video_width(r);let h=video_height(r);let n=video_frames(r);
    if !n || !video_is_hdr10(r) {return 0;}
    let table=alloc(16385*8);if table<=0 {return 0;}
    let i=0;
    while i<=16384 {store64(table+i*8,vh_eotf(i<<16));i=i+1;}
    i=0;
    while i<n {
        let p=video_read_yuv(r);
        if !p {syscall(11,table,16385*8,0,0,0,0);return 0;}
        vh_light_frame(table,p,w,h,results,i);i=i+1;
    }
    syscall(11,table,16385*8,0,0,0,0);
    store64(results,(load64(results)+32768)>>16);
    store64(results+8,(load64(results+8)/(w*h)+32768)>>16);
    return 1;
}

// Native Main 10 IDRs start with the mastering-display and content-light
// messages in a single prefix SEI. Preserve the mastering display. A pair
// of light levels can change emulation prevention, hence the new NAL size.
fn vh_light_packet(dst,p,n,levels) {
    if n<39 || vid_u16(p+4)!=0x4e01 {return 0;}
    let old=vid_u32(p);let raw=dst+68;
    if old<35 || old>64 || old+4>=n || hevc_unescape(raw,p+6,old-2)!=33 ||
       vid_u16(raw)!=0x8918 || vid_u16(raw+26)!=0x9004 || load8(raw+32)!=128 {return 0;}
    vid_put16(raw+28,load64(levels));vid_put16(raw+30,load64(levels+8));
    let size=hevce_nal(dst+4,64,39,raw,33);if !size {return 0;}
    vid_put32(dst,size);bytes_copy(dst+4+size,p+4+old,n-4-old);
    return n+size-old;
}
fn vh_copy_tracks(m,r,a,levels,buf) {
    let nv=video_frames(r);let na=0;if a {na=video_frames(a);}
    let i=0;let j=0;let step=video_sample_duration(r,0);
    while i<nv || j<na {
        // Preserve the interleaving and the AAC priming packet.
        if j<na && (i==nv || load64(vid_entry(a,j))<load64(vid_entry(r,i))) {
            if !video_mux_audio(m,video_packet(a,j),video_sample_size(a,j),video_sample_duration(a,j)) {return 0;}
            j=j+1;
        }else {
            if video_sample_duration(r,i)!=step || video_dts(r,i)!=i*step || video_pts(r,i)!=i*step {return 0;}
            let p=video_packet(r,i);let n=video_sample_size(r,i);let key=video_is_key(r,i);
            if !p {return 0;}
            if key {n=vh_light_packet(buf,p,n,levels);p=buf;}
            if !n || !video_mux_video(m,p,n,key,i) {return 0;}
            i=i+1;
        }
    }
    return 1;
}

// Rebuild a native single-video, optional AAC movie. Refuse extra tracks
// instead of silently publishing a movie missing part of the programme.
fn vh_master_file(r,a,target,levels) {
    // The movie writer copies the colour description from the HEVC
    // sequence. A container-only colour override would be lost on export.
    if !hevc_is_hdr10(load64(r+128)) {return 0;}
    let count=0;let movie=r+192;let p=movie+8;let end=movie+vid_u32(movie);
    while p<end {
        if end-p<8 {return 0;}
        let size=vid_u32(p);if size<8 || size>end-p {return 0;}
        if vid_tag(p+4,"trak") {count=count+1;}
        p=p+size;
    }
    if count!=1+(a!=0) {return 0;}
    let m=video_mux_create(VIDEO_HEVC,video_width(r),video_height(r),video_timescale(r),
                           video_sample_duration(r,0),video_frames(r),video_config(r),video_config_size(r));
    if !m {return 0;}
    let buf=alloc(144+load64(r+88));if buf<=0 {return video_mux_abort(m);}
    // The muxer's source identity check also covers path aliases and links.
    let ok=!syscall(5,load64(r+8),buf,0,0,0,0);
    if ok {
        let t=vm_audio(m);bytes_copy(t+144,buf,16);
        if a {
            ok=!syscall(5,load64(a+8),buf,0,0,0,0) && bytes_common_prefix(t+144,buf,16)==16 &&
               !video_dts(a,0) && video_mux_aac(m,video_config(a),video_config_size(a),0,
                                                load64(a+168),video_audio_samples(a));
        }
    }
    ok=ok && video_mux_file(m,target,0) && vh_copy_tracks(m,r,a,levels,buf);
    syscall(11,buf,144+load64(r+88),0,0,0,0);
    if !ok {return video_mux_abort(m);}
    return video_mux_close(m);
}

// A 32-byte result receives MaxCLL and MaxFALL in whole cd/m², then the
// zero-based first display frame of each maximum (four 64-bit words).
// A null target requests measurement only. The caller owns both paths.
fn video_hdr10_master(path,target,results) {
    if path<=0 || results<=0 {return 0;}
    let r=video_open(path);if !r {return 0;}
    bytes_fill(results,0,32);let ok=vh_measure(r,results);
    if ok && target {
        let a=video_audio_open(path);
        ok=vh_master_file(r,a,target,results);video_audio_close(a);
    }
    video_close(r);return ok;
}
