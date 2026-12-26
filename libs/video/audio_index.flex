// ISO/IEC 14496-1 descriptors inside the mp4a sample entry. The length
// uses one to four big-endian groups of seven bits, including padded forms.
import "common.flex";

global VIDEO_AAC=5;

fn vid_descriptor(r,p,end,tag) {
    if p>=end || load8(p)!=tag {return 0;}
    let n=0;let k=0;p=p+1;
    while k<4 && p<end {
        let c=load8(p);p=p+1;k=k+1;n=(n<<7)|(c&127);
        if !(c&128) {
            if n>end-p {return 0;}
            end=p+n;
            if tag==3 {
                if n<3 {return 0;}
                let flags=load8(p+2);p=p+3;
                if flags&128 {p=p+2;}
                if flags&64 {if p>=end {return 0;}p=p+1+load8(p);}
                if flags&32 {p=p+2;}
                return vid_descriptor(r,p,end,4);
            }
            if tag==4 {
                // MPEG-4 Audio, AudioStream. Skip buffer size and bit rates.
                if n<13 || load8(p)!=64 || (load8(p+1)>>2)!=5 {return 0;}
                return vid_descriptor(r,p+13,end,5);
            }
            if n<2 || n>4096 {return 0;}
            store64(r+112,p);store64(r+120,n);store64(r+48,VIDEO_AAC);return 1;
        }
    }
    return 0;
}
fn vid_audio_description(r,desc) {
    if desc<=0 || vid_u32(desc+12)!=1 {return 0;}
    let s=desc+16;let len=vid_u32(s);
    if len<36 || len>vid_u32(desc)-16 || !vid_tag(s+4,"mp4a") ||
       vid_u16(s+14)!=1 || vid_u16(s+16)!=0 {return 0;}
    let box=vid_find(s+36,s+len,"esds",14);
    return box>0 && !vid_u32(box+8) && vid_descriptor(r,box+12,box+vid_u32(box),3);
}

// A single normal-speed edit captures encoder priming and trailing padding.
// Keep the original media timestamps available to compressed packet users.
fn vid_audio_edit(r,movie,track) {
    let duration=video_duration(r);
    store64(r+176,duration);
    let edts=vid_child(track,"edts",8);
    if !edts {return 1;}
    let edit=vid_child(edts,"elst",28);let mvhd=vid_child(movie,"mvhd",32);
    if edit<=0 || mvhd<=0 || vid_u32(edit+12)!=1 || load8(mvhd+8)>1 {return 0;}
    let scale=vid_u32(mvhd+20);
    if load8(mvhd+8) {scale=vid_u32(mvhd+28);}
    let span=vid_u32(edit+16);let start=vid_u32(edit+20);let rate=vid_u32(edit+24);
    if load8(edit+8)==1 {
        if vid_u32(edit)<36 {return 0;}
        span=vid_u64(edit+16);start=vid_u64(edit+24);rate=vid_u32(edit+32);
    }else if load8(edit+8) {return 0;}
    if !scale || rate!=65536 || start<0 || start>=duration || span<=0 {return 0;}
    // Split whole seconds from the remainder before rescaling large durations.
    let ticks=video_timescale(r);
    if ticks>768000 || span/scale>duration/ticks+1 {return 0;}
    let count=(span/scale)*ticks+((span%scale)*ticks+scale/2)/scale;
    if count<1 {return 0;}
    store64(r+168,start);store64(r+176,vid_min(duration,start+count));return 1;
}
