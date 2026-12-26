// ISO BMFF / QuickTime sample index. All offsets are absolute file offsets.
// Each entry holds offset, byte length, DTS, PTS, duration and sync flag.
// Times are in media ticks before any movie-level edit list.
import "common.flex";
import "audio_index.flex";
import "presentation.flex";
import "fragments_read.flex";
import "ivf.flex";

fn vid_read_at(fd,offset,dst,n) {
    while n {
        let k=syscall(17,fd,dst,n,offset,0,0);
        if k>0 {dst=dst+k;offset=offset+k;n=n-k;}
        else if k!=-4 {return 0;}
    }
    return 1;
}
fn vid_tag(p,name) {return bytes_load32(p)==bytes_load32(name);}
fn vid_u64(p) {return (vid_u32(p)<<32)|vid_u32(p+4);}

// Read one top-level header. Preserve its size and type in tmp and put
// the actual header length (8 or 16) in the second word.
fn vid_box_size(fd,at,bytes,tmp) {
    if bytes-at<8 || !vid_read_at(fd,at,tmp,8) {return 0;}
    let size=vid_u32(tmp);let head=8;
    if size==1 {
        if bytes-at<16 || !vid_read_at(fd,at+8,tmp+8,8) {return 0;}
        size=vid_u64(tmp+8);head=16;
    }else if !size {size=bytes-at;}
    if size<head || size>bytes-at {return 0;}
    store64(tmp+8,head);return size;
}

// Optional boxes must distinguish absence (0) from corruption (-1).
fn vid_find(p,stop,tag,min) {
    let found=0;
    while p<stop {
        if stop-p<8 {return -1;}
        let size=vid_u32(p);if size<8 || size>stop-p {return -1;}
        if vid_tag(p+4,tag) {
            if found || size<min {return -1;}
            found=p;
        }
        p=p+size;
    }
    return found;
}
fn vid_child(box,tag,min) {
    if box<=0 {return -1;}
    return vid_find(box+8,box+vid_u32(box),tag,min);
}
fn vid_track(movie,handler_type) {
    let p=movie+8;let end=movie+vid_u32(movie);let result=0;
    while p<end {
        if end-p<8 {return 0;}
        let n=vid_u32(p);if n<8 || n>end-p {return 0;}
        if vid_tag(p+4,"trak") {
            let mdia=vid_child(p,"mdia",8);
            let handler=vid_child(mdia,"hdlr",20);
            if handler<=0 {return 0;}
            if !result && vid_tag(handler+16,handler_type) {result=p;}
        }
        p=p+n;
    }
    return result;
}
// Reader layout in bytes, shared by independent video and audio handles.
// 0 allocation, 8 fd, 16 duration, 24 timescale, 32 sample count, 40 cursor,
// 48 codec, 56/64 dimensions, 72 index, 80/88 compressed packet and capacity,
// 96/104 MOV frames, 112/120 codec configuration and length, 128 decoder,
// 136/144 video allocation and size or current PCM count and position,
// 152 current RGBA, 160 presentation queue, 168/176/184 colour matrix,
// range and colour override (0 none, 1 SDR, 2 HDR10). Audio uses
// 168/176/184 as edit start, end and the first AAC packet's excess duration.
// The moov box or IVF state follows this header and owns the configuration.
fn video_has_picture_track(r) {return r && (video_codec(r)==VIDEO_AV1 || vid_track(r+192,"vide")!=0);}
fn video_width(r) {return load64(r+56);}
fn video_height(r) {return load64(r+64);}
fn video_frames(r) {return load64(r+32);}
fn video_codec(r) {return load64(r+48);}
fn video_timescale(r) {return load64(r+24);}
fn video_duration(r) {return load64(r+16);}
fn video_config(r) {return load64(r+112);}
fn video_config_size(r) {return load64(r+120);}
fn vid_entry(r,i) {
    if !r || i<0 || i>=video_frames(r) {return 0;}
    return load64(r+72)+48*i;
}
fn video_sample_size(r,i) {let e=vid_entry(r,i);if !e {return 0;}return load64(e+8);}
fn video_dts(r,i) {let e=vid_entry(r,i);if !e {return -1;}return load64(e+16);}
fn video_pts(r,i) {let e=vid_entry(r,i);if !e {return -1;}return load64(e+24);}
fn video_sample_duration(r,i) {let e=vid_entry(r,i);if !e {return 0;}return load64(e+32);}
fn video_is_key(r,i) {let e=vid_entry(r,i);if !e {return 0;}return load64(e+40);}
fn video_packet(r,i) {
    let e=vid_entry(r,i);if !e {return 0;}
    let p=load64(r+80);
    if !vid_read_at(load64(r+8),load64(e),p,load64(e+8)) {return 0;}
    return p;
}

// A flat index has a known size. Fragments append runs, growing the same
// array geometrically. Keep its capacity just before the first entry.
fn vid_free_entries(index) {
    if index {syscall(11,index-8,8+48*load64(index-8),0,0,0,0);}
    return 0;
}
fn vid_index_space(r,n) {
    if n<1 || n>1000000 {return 0;}
    let old=load64(r+72);let cap=n;
    if old {
        let prev=load64(old-8);if n<=prev {return 1;}
        if cap<2*prev {cap=vid_min(2*prev,1000000);}
    }
    let mem=alloc(8+48*cap);if mem<=0 {return 0;}
    store64(mem,cap);
    if old {bytes_copy(mem+8,old,48*video_frames(r));vid_free_entries(old);}
    store64(r+72,mem+8);return 1;
}
fn vid_packet_limit(r) {
    let limit=67108864;let codec=video_codec(r);
    if codec==VIDEO_QTRLE || codec==VIDEO_RPZA {limit=16+8*video_width(r)*video_height(r)+32*video_height(r);}
    if codec==VIDEO_RPZA {limit=vid_min(limit,16777215);}
    if codec==VIDEO_AAC {limit=1048576;}
    return limit;
}

fn vid_description_read(r,desc) {
    if desc<=0 || vid_u32(desc+12)!=1 {return 0;}
    let s=desc+16;let len=vid_u32(s);
    if len<86 || len>vid_u32(desc)-16 || vid_u16(s+14)!=1 {return 0;}
    let w=vid_u16(s+32);let h=vid_u16(s+34);let codec=0;let config=0;
    if vid_tag(s+4,"rle ") && vid_u16(s+82)==32 {codec=VIDEO_QTRLE;}
    if vid_tag(s+4,"rpza") {codec=VIDEO_RPZA;}
    if vid_tag(s+4,"avc1") || vid_tag(s+4,"avc3") {
        codec=VIDEO_AVC;config=vid_find(s+86,s+len,"avcC",15);
    }
    if vid_tag(s+4,"hvc1") || vid_tag(s+4,"hev1") {
        codec=VIDEO_HEVC;config=vid_find(s+86,s+len,"hvcC",31);
    }
    if vid_tag(s+4,"av01") {
        codec=VIDEO_AV1;config=vid_find(s+86,s+len,"av1C",12);
    }
    if codec==VIDEO_AVC || codec==VIDEO_HEVC || codec==VIDEO_AV1 {
        let version=1;if codec==VIDEO_AV1 {version=129;}
        if config<=0 || load8(config+8)!=version || !video_bound(VIDEO_QTRLE,w,h) {return 0;}
        let color=vid_find(s+86,s+len,"colr",12);
        if color>0 && vid_u32(color)>=19 && vid_tag(color+8,"nclx") {
            store64(r+168,vid_u16(color+16));store64(r+176,load8(color+18)>>7);store64(r+184,1);
            if vid_u16(color+12)==9 && vid_u16(color+14)==16 && load64(r+168)==9 && !load64(r+176) {
                store64(r+184,2);
            }
        }
        store64(r+112,config+8);store64(r+120,vid_u32(config)-8);
    }else if !video_bound(codec,w,h) {return 0;}
    store64(r+48,codec);store64(r+56,w);store64(r+64,h);
    return 1;
}
fn vid_table_count(p,stride) {
    if p<=0 {return 0;}
    let count=vid_u32(p+12);
    if count>1000000 || vid_u32(p)!=16+stride*count {return 0;}
    return count;
}
fn vid_timing(r,table,composition) {
    let runs=vid_table_count(table,8);
    if !runs || load8(table+8)>composition {return 0;}
    let p=table+16;let i=0;let t=0;
    while runs {
        let count=vid_u32(p);let value=vid_u32(p+4);
        if !count || count>video_frames(r)-i {return 0;}
        if composition && load8(table+8) && value>=2147483648 {value=value-4294967296;}
        while count {
            let e=vid_entry(r,i);
            if composition {store64(e+24,load64(e+16)+value);}
            else {
                store64(e+16,t);store64(e+24,t);store64(e+32,value);t=t+value;
            }
            i=i+1;count=count-1;
        }
        p=p+8;runs=runs-1;
    }
    if !composition {store64(r+16,t);}
    return i==video_frames(r);
}
fn vid_sync(r,box) {
    if box<0 {return 0;}
    let i=0;
    if !box {
        while i<video_frames(r) {store64(vid_entry(r,i)+40,1);i=i+1;}
        return 1;
    }
    let n=vid_table_count(box,4);let last=0;
    if !n {return 0;}
    while i<n {
        let pos=vid_u32(box+16+i*4);
        if pos<=last || pos>video_frames(r) {return 0;}
        store64(vid_entry(r,pos-1)+40,1);last=pos;i=i+1;
    }
    return 1;
}

// Expand stsc runs across chunks. Validate each sample inside mdat before
// allocating the reusable packet buffer. Interleaved audio creates gaps.
fn vid_chunks(r,table,sizes,first,last) {
    let map=vid_child(table,"stsc",28);let runs=vid_table_count(map,12);
    let offsets=vid_child(table,"stco",20);let wide=vid_child(table,"co64",24);
    if !runs || offsets<0 || wide<0 || (offsets && wide) {return 0;}
    let stride=4;if wide {offsets=wide;stride=8;}
    let chunks=vid_table_count(offsets,stride);
    if !chunks || vid_u32(map+16)!=1 {return 0;}
    let fixed=vid_u32(sizes+12);let i=0;let max=0;let run=0;
    let limit=vid_packet_limit(r);
    while run<runs {
        let row=map+16+run*12;let chunk=vid_u32(row);let per=vid_u32(row+4);
        let end=chunks+1;if run+1<runs {end=vid_u32(row+12);}
        if !per || vid_u32(row+8)!=1 || end<=chunk || end>chunks+1 {return 0;}
        while chunk<end {
            let ptr=offsets+16+(chunk-1)*stride;let at=vid_u32(ptr);
            if wide {at=vid_u64(ptr);}
            if at<first || at>=last || per>video_frames(r)-i {return 0;}
            let j=0;
            while j<per {
                let size=fixed;if !size {size=vid_u32(sizes+20+i*4);}
                if !size || size>last-at || size>limit {return 0;}
                let e=vid_entry(r,i);store64(e,at);store64(e+8,size);
                if size>max {max=size;}
                at=at+size;i=i+1;j=j+1;
            }
            chunk=chunk+1;
        }
        run=run+1;
    }
    if i!=video_frames(r) {return 0;}
    return max;
}
fn vid_flat_index(r,table,first,last) {
    let sizes=vid_child(table,"stsz",20);if sizes<=0 {return 0;}
    let n=vid_u32(sizes+16);let fixed=vid_u32(sizes+12);
    if (!fixed && vid_u32(sizes)<20+4*n) || !vid_index_space(r,n) {return 0;}
    store64(r+32,n);
    let max=vid_chunks(r,table,sizes,first,last);let ctts=vid_child(table,"ctts",16);
    if !max || !vid_timing(r,vid_child(table,"stts",24),0) ||
       (ctts && !vid_timing(r,ctts,1)) || !vid_sync(r,vid_child(table,"stss",16)) {return 0;}
    return max;
}
// The seekable and forward-only readers use the same track configuration.
fn vid_track_table(r,track,audio) {
    let mdia=vid_child(track,"mdia",8);let mdhd=vid_child(mdia,"mdhd",32);
    if mdhd<=0 || load8(mdhd+8)>1 {return 0;}
    let scale=vid_u32(mdhd+20);
    if load8(mdhd+8) {if vid_u32(mdhd)<44 {return 0;}scale=vid_u32(mdhd+28);}
    if !scale {return 0;}store64(r+24,scale);
    let table=vid_child(vid_child(mdia,"minf",8),"stbl",8);
    if audio {
        if !vid_audio_description(r,vid_child(table,"stsd",52)) {return 0;}
    }else if !vid_description_read(r,vid_child(table,"stsd",102)) {return 0;}
    return table;
}
fn vid_read_index(r,first,last,audio,peak,tmp) {
    let kind="vide";if audio {kind="soun";}
    let track=vid_track(r+192,kind);
    let table=vid_track_table(r,track,audio);if table<=0 {return 0;}
    let max=0;
    if peak {max=vid_fragment_index(r,track,table,first,last,peak,tmp);}
    else {max=vid_flat_index(r,table,first,last);}
    if !max {return 0;}
    if audio && !vid_audio_edit(r,r+192,track,peak!=0) {return 0;}
    if (video_codec(r)==VIDEO_AVC || video_codec(r)==VIDEO_HEVC || video_codec(r)==VIDEO_AV1) &&
       (peak || vid_child(table,"ctts",16)) && !vid_make_order(r) {return 0;}
    let packet=alloc(max);if packet<=0 {return 0;}
    store64(r+80,packet);store64(r+88,max);return 1;
}
fn vid_drop_index(r) {
    vid_drop_order(r);
    vid_free_entries(load64(r+72));
    if load64(r+80) {syscall(11,load64(r+80),load64(r+88),0,0,0,0);}
    syscall(11,r,load64(r),0,0,0,0);return 0;
}
fn vid_read_boxes(fd,bytes,tmp,audio) {
    let at=0;let first=0;let last=0;let movie=0;let len=0;let peak=0;
    while at<bytes {
        let size=vid_box_size(fd,at,bytes,tmp);if !size {return 0;}
        if vid_tag(tmp+4,"moov") {
            if len || size>33554432 || vid_u32(tmp)!=size {return 0;}
            movie=at;len=size;
        }else if vid_tag(tmp+4,"moof") {
            // For a fragmented track, first..last spans every fragment
            // after the initialization movie. Never mix flat and run data.
            if !len || size>33554432 || vid_u32(tmp)!=size {return 0;}
            if !peak {if first {return 0;}first=at;last=bytes;}
            if size>peak {peak=size;}
        }else if !peak && vid_tag(tmp+4,"mdat") {
            if first {return 0;}first=at+load64(tmp+8);last=at+size;
        }
        at=at+size;
    }
    if !first || !len {return 0;}
    let r=alloc(192+len);if r<=0 {return 0;}
    store64(r,192+len);store64(r+8,fd);
    if !vid_read_at(fd,movie,r+192,len) || vid_u32(r+192)!=len || !vid_tag(r+196,"moov") ||
       !vid_read_index(r,first,last,audio,peak,tmp) {
        return vid_drop_index(r);
    }
    return r;
}
fn vid_open_track(path,audio) {
    if path<=0 {return 0;}
    let fd=syscall(2,path,0x80800,0,0,0,0);if fd<0 {return 0;}
    let tmp=alloc(32);let r=0;
    if tmp>0 {
        let bytes=syscall(8,fd,0,2,0,0,0);
        if bytes>=32 && vid_read_at(fd,0,tmp,32) && vid_tag(tmp,"DKIF") {
            if !audio {r=vid_read_ivf(fd,bytes,tmp);}
        }else {r=vid_read_boxes(fd,bytes,tmp,audio);}
        syscall(11,tmp,32,0,0,0,0);
    }
    if !r {syscall(3,fd,0,0,0,0,0);}
    return r;
}
fn video_read_open(path) {return vid_open_track(path,0);}
