// Index a seekable initialization movie followed by moof/mdat pairs.
// Each moof is temporary. Its samples use the ordinary reader's index.
// vid_child validates every sibling's extent before we walk a box again.

global VID_FRAG_TRACKS=64;

fn vid_frag_track_id(track) {
    let h=vid_child(track,"tkhd",92);if h<=0 {return 0;}
    if !load8(h+8) {return vid_u32(h+20);}
    if load8(h+8)==1 && vid_u32(h)>=104 {return vid_u32(h+28);}
    return 0;
}
// Bounded track directory. Each row holds the track ID, its trex and the
// last moof that named it. Track IDs need not be consecutive or ordered.
fn vid_frag_lookup(dir,id) {
    let p=dir+8;let end=p+24*load64(dir);
    while p<end {if load64(p)==id {return p;}p=p+24;}
    return 0;
}
fn vid_frag_defaults(movie,track,dir) {
    let selected=0;let mvex=vid_child(movie,"mvex",8);
    if mvex<=0 {return 0;}
    let p=movie+8;
    while p<movie+vid_u32(movie) {
        if vid_tag(p+4,"trak") {
            let id=vid_frag_track_id(p);let n=load64(dir);
            if !id || n>=VID_FRAG_TRACKS || vid_frag_lookup(dir,id) {return 0;}
            let row=dir+8+24*n;store64(row,id);store64(dir,n+1);
            if p==track {selected=row;}
        }
        p=p+vid_u32(p);
    }
    p=mvex+8;let end=mvex+vid_u32(mvex);
    while p<end {
        if end-p<8 {return 0;}
        let size=vid_u32(p);if size<8 || size>end-p {return 0;}
        if vid_tag(p+4,"trex") {
            if size!=32 || vid_u32(p+8) || !vid_u32(p+16) {return 0;}
            let row=vid_frag_lookup(dir,vid_u32(p+12));
            if !row || load64(row+8) {return 0;}
            store64(row+8,p);
        }
        p=p+size;
    }
    if !selected || !load64(selected+8) || vid_u32(load64(selected+8)+16)!=1 {return 0;}
    return selected;
}
fn vid_frag_empty(box) {
    return box>0 && vid_u32(box)==16 && !vid_u64(box+8);
}
fn vid_frag_tables(table) {
    let sizes=vid_child(table,"stsz",20);
    let offsets=vid_child(table,"stco",16);let wide=vid_child(table,"co64",16);
    let sync=vid_child(table,"stss",16);let ctts=vid_child(table,"ctts",16);
    if ctts && (ctts<0 || vid_u32(ctts)!=16 || (vid_u32(ctts+8)&~0x01000000) || vid_u32(ctts+12)) {return 0;}
    return sizes>0 && vid_u32(sizes)==20 && !vid_u64(sizes+8) && !vid_u32(sizes+16) &&
           vid_frag_empty(vid_child(table,"stts",16)) && vid_frag_empty(vid_child(table,"stsc",16)) &&
           ((!offsets && vid_frag_empty(wide)) || (!wide && vid_frag_empty(offsets))) &&
           (!sync || vid_frag_empty(sync)) && !vid_child(table,"stz2",20);
}

// Each run either supplies a signed offset relative to the tfhd base or
// continues immediately after the previous run. A run cannot escape the
// paired mdat or overlap earlier data for this track. Return its end offset.
fn vid_frag_run(r,run,base,prev,first,last,duration,size,flags) {
    if vid_u32(run)<16 {return 0;}
    let f=vid_u32(run+8);let count=vid_u32(run+12);let i=0;
    if r {i=video_frames(r);}
    if (f&~0x01000f05) || ((f&4) && (f&0x400)) || !count || count>1000000-i {return 0;}
    let head=16;let stride=0;
    if f&1 {head=head+4;}if f&4 {head=head+4;}
    if f&0x100 {stride=stride+4;}if f&0x200 {stride=stride+4;}
    if f&0x400 {stride=stride+4;}if f&0x800 {stride=stride+4;}
    if vid_u32(run)!=head+count*stride {return 0;}
    let p=run+16;let at=prev;if !at {at=base;}
    if f&1 {
        let delta=(vid_u32(p)<<32)>>32;p=p+4;
        if delta>0 && base>last-delta {return 0;}
        at=base+delta;
    }
    if at<first || at<prev || count>last-at {return 0;}
    let first_flags=flags;if f&4 {first_flags=vid_u32(p);p=p+4;}
    // An implicit tfhd base may depend on the end of another track.
    // For that track only read sizes, without allocating an index.
    if !r {
        if !(f&0x200) {
            if !size || count*size>last-at {return 0;}
            return at+count*size;
        }
        if f&0x100 {p=p+4;}
        while count {
            size=vid_u32(p);if !size || size>last-at {return 0;}
            at=at+size;p=p+stride;count=count-1;
        }
        return at;
    }
    let limit=vid_packet_limit(r);
    if !(f&0x200) && (!size || size>limit || count*size>last-at) {return 0;}
    if !vid_index_space(r,i+count) {return 0;}
    let e=load64(r+72)+48*i;let dts=video_duration(r);let max=load64(r+88);
    let j=0;
    while j<count {
        if f&0x100 {duration=vid_u32(p);p=p+4;}
        if f&0x200 {size=vid_u32(p);p=p+4;}
        let sample_flags=flags;
        if f&0x400 {sample_flags=vid_u32(p);p=p+4;}
        else if !j {sample_flags=first_flags;}
        let offset=0;
        if f&0x800 {
            offset=vid_u32(p);p=p+4;
            if f&0x01000000 {offset=(offset<<32)>>32;}
        }
        let room=9223372036854775807-dts;
        if !duration || duration>room || offset>room || !size || size>limit || size>last-at ||
           (offset && video_codec(r)==VIDEO_AAC) || (sample_flags&0xf0000000) {return 0;}
        if size>max {max=size;}
        let sync=!(sample_flags&0x10000) && ((sample_flags>>24)&3)!=1;
        store64(e,at);store64(e+8,size);store64(e+16,dts);store64(e+24,dts+offset);
        store64(e+32,duration);store64(e+40,sync);
        at=at+size;dts=dts+duration;e=e+48;j=j+1;
    }
    store64(r+16,dts);store64(r+32,i+count);store64(r+88,max);return at;
}

fn vid_frag_track(r,traf,tfhd,trex,moof,first,last,base) {
    // Validate the entire optional header before reading any field.
    let f=vid_u32(tfhd+8);let n=16;
    if (f&~0x2003b) || ((f&1) && (f&0x20000)) {return 0;}
    if f&1 {n=n+8;}if f&2 {n=n+4;}if f&8 {n=n+4;}
    if f&16 {n=n+4;}if f&32 {n=n+4;}
    if n!=vid_u32(tfhd) {return 0;}
    let p=tfhd+16;
    if f&0x20000 {base=moof;}
    if f&1 {base=vid_u64(p);p=p+8;if base<0 {return 0;}}
    if f&2 {if !vid_u32(p) || (r && vid_u32(p)!=1) {return 0;}p=p+4;}
    let duration=vid_u32(trex+20);let size=vid_u32(trex+24);let flags=vid_u32(trex+28);
    if f&8 {duration=vid_u32(p);p=p+4;}
    if f&16 {size=vid_u32(p);p=p+4;}
    if f&32 {flags=vid_u32(p);}

    let tfdt=vid_child(traf,"tfdt",16);if tfdt<=0 {return 0;}
    let dts=vid_u32(tfdt+12);
    if vid_u32(tfdt+8)==0x01000000 && vid_u32(tfdt)==20 {dts=vid_u64(tfdt+12);}
    else if vid_u32(tfdt+8) || vid_u32(tfdt)!=16 {return 0;}
    // While building the index r+16 is the next absolute decode time.
    if dts<0 || (r && video_frames(r) && dts!=video_duration(r)) {return 0;}
    if r {store64(r+16,dts);}
    let prev=0;p=traf+8;
    while p<traf+vid_u32(traf) {
        if vid_tag(p+4,"trun") {
            prev=vid_frag_run(r,p,base,prev,first,last,duration,size,flags);
            if !prev {return 0;}
        }
        p=p+vid_u32(p);
    }
    return prev;
}
fn vid_frag_movie(r,box,dir,selected,moof,first,last) {
    let mfhd=vid_child(box,"mfhd",16);
    if mfhd<=0 || vid_u32(mfhd)!=16 || vid_u32(mfhd+8) {return 0;}
    let p=box+8;let base=moof;
    while p<box+vid_u32(box) {
        if vid_tag(p+4,"traf") {
            let tfhd=vid_child(p,"tfhd",16);
            if tfhd<=0 {return 0;}
            let row=vid_frag_lookup(dir,vid_u32(tfhd+12));
            if !row || !load64(row+8) || load64(row+16)==moof {return 0;}
            store64(row+16,moof);
            let dest=0;if row==selected {dest=r;}
            base=vid_frag_track(dest,p,tfhd,load64(row+8),moof,first,last,base);
            if !base {return 0;}
        }
        p=p+vid_u32(p);
    }
    // separate_moof and an audio-only tail may omit this track.
    return base>moof;
}
fn vid_frag_scan(r,dir,selected,at,bytes,box,peak,tmp) {
    let fd=load64(r+8);let moof=0;
    while at<bytes {
        let size=vid_box_size(fd,at,bytes,tmp);if !size {return 0;}
        if vid_tag(tmp+4,"moof") {
            if moof || size>peak || !vid_read_at(fd,at,box,size) ||
               vid_u32(box)!=size || !vid_tag(box+4,"moof") {return 0;}
            moof=at;
        }else if vid_tag(tmp+4,"mdat") {
            let first=at+load64(tmp+8);let last=at+size;
            if !moof || first>=last || !vid_frag_movie(r,box,dir,selected,moof,first,last) {return 0;}
            moof=0;
        }else if vid_tag(tmp+4,"moov") {return 0;}
        at=at+size;
    }
    if moof || !video_frames(r) {return 0;}
    store64(r+16,video_duration(r)-video_dts(r,0));return load64(r+88);
}
fn vid_fragment_index(r,track,table,at,bytes,peak,tmp) {
    let codec=video_codec(r);
    if (codec!=VIDEO_AVC && codec!=VIDEO_HEVC && codec!=VIDEO_AV1 && codec!=VIDEO_AAC) || !vid_frag_tables(table) {return 0;}
    let header=8+24*VID_FRAG_TRACKS;let dir=alloc(header+peak);if dir<=0 {return 0;}
    let selected=vid_frag_defaults(r+192,track,dir);let max=0;
    if selected {max=vid_frag_scan(r,dir,selected,at,bytes,dir+header,peak,tmp);}
    syscall(11,dir,header+peak,0,0,0,0);return max;
}
