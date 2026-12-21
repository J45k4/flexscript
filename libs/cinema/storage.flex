import "timeline.flex";

// FCINE001 wire format. Little-endian i64s, no pointers or spare records.
// The packed form retains capacity so keys can be edited after loading.
fn cine_packed_bytes(seq) {
    if !cine__edit(seq) {return 0;}
    let n=CINE_HEADER_BYTES+cine_cut_count(seq)*CINE_CUT_BYTES;
    let i=0;
    while i<load64(seq+8) {
        n=n+8+cine_count(cine_channel(seq,i))*CINE_KEY_BYTES;
        i=i+1;
    }
    return n;
}

fn cine_pack(out,capacity,seq) {
    let bytes=cine_packed_bytes(seq);
    if !out || !bytes || capacity<bytes {return 0;}
    let p=out+cine__copy_words(out,seq,CINE_HEADER_BYTES+cine_cut_count(seq)*CINE_CUT_BYTES);
    let i=0;
    while i<load64(seq+8) {
        let t=cine_channel(seq,i);
        store64(p,cine_count(t));
        p=p+8+cine__copy_words(p+8,t+16,cine_count(t)*CINE_KEY_BYTES);
        i=i+1;
    }
    return bytes;
}

// Validate the entire input before allocating any sequence or following
// counts. Bounds precede every variable-size read, including the last key.
fn cine__valid_pack(data,bytes) {
    if !data || bytes<CINE_HEADER_BYTES || load64(data)!=CINE_MAGIC {return 0;}
    let channels=load64(data+8);
    let keys=load64(data+16);
    let cuts=load64(data+24);
    let count=load64(data+32);
    if !cine__sequence_bytes(channels,keys,cuts) || count<0 || count>cuts ||
       bytes<CINE_HEADER_BYTES+count*CINE_CUT_BYTES {return 0;}
    let pos=CINE_HEADER_BYTES;
    let i=0;
    while i<count {
        let p=data+pos;
        if !cine__cut_ok(data,load64(p),load64(p+8),load64(p+16),load64(p+24),load64(p+32),load64(p+40)) ||
           (i>0 && load64(p-CINE_CUT_BYTES+8)>load64(p)) {return 0;}
        pos=pos+CINE_CUT_BYTES;
        i=i+1;
    }
    i=0;
    while i<channels {
        if pos+8>bytes {return 0;}
        let n=load64(data+pos);
        pos=pos+8;
        if n<0 || n>keys || pos+n*CINE_KEY_BYTES>bytes {return 0;}
        let k=0;
        while k<n {
            let p=data+pos;
            let mode=load64(p+16);
            if !cine__time_ok(load64(p)) || mode<CINE_AUTO || mode>CINE_HERMITE ||
               (k>0 && load64(p-CINE_KEY_BYTES)>=load64(p)) {return 0;}
            pos=pos+CINE_KEY_BYTES;
            k=k+1;
        }
        i=i+1;
    }
    return pos==bytes;
}

fn cine_unpack(data,bytes) {
    if !cine__valid_pack(data,bytes) {return 0;}
    let seq=cine_sequence(load64(data+8),load64(data+16),load64(data+24));
    if !seq {return 0;}
    let pos=cine__copy_words(seq,data,CINE_HEADER_BYTES+load64(data+32)*CINE_CUT_BYTES);
    let i=0;
    while i<load64(seq+8) {
        let n=load64(data+pos);
        let t=cine_channel(seq,i);
        store64(t,n);
        pos=pos+8+cine__copy_words(t+16,data+pos+8,n*CINE_KEY_BYTES);
        i=i+1;
    }
    return seq;
}

// Native Linux convenience wrappers. In-memory packing and playback above
// do not require a filesystem.
fn cine__io(fd,op,data,bytes) {
    while bytes>0 {
        let n=syscall(op,fd,data,bytes,0,0,0);
        if n!= -4 {
            if n<=0 {return 0;}
            data=data+n;
            bytes=bytes-n;
        }
    }
    return 1;
}

// Write beside the destination, then atomically replace it only after
// every byte has reached the temporary file. Never truncate a prior edit.
fn cine_save(seq,path) {
    if !cine__edit(seq) || !path || !load8(path) {return 0;}
    let length=0;
    while length<4082 && load8(path+length) {length=length+1;}
    if length>=4082 {return 0;}
    let bytes=cine_packed_bytes(seq);
    let data=alloc(bytes+length+14);
    if data<=0 {return 0;}
    let temp=data+bytes;
    let i=0;
    while i<length {
        store8(temp+i,load8(path+i));
        i=i+1;
    }
    let suffix=".tmp-";
    i=0;
    while i<5 {store8(temp+length+i,load8(suffix+i));i=i+1;}
    let digits="0123456789abcdef";
    let pid=syscall(39,0,0,0,0,0,0);
    i=0;
    while i<8 {
        store8(temp+length+5+i,load8(digits+((pid>>(i*4))&15)));
        i=i+1;
    }
    store8(temp+length+13,0);
    let fd=syscall(2,temp,0x800c1,420,0,0,0);
    let ok=0;
    if fd>=0 {
        ok=cine_pack(data,bytes,seq) && cine__io(fd,1,data,bytes) && syscall(74,fd,0,0,0,0,0)==0;
        ok=syscall(3,fd,0,0,0,0,0)==0 && ok;
        if ok {ok=syscall(82,temp,path,0,0,0,0)==0;}
        if !ok {syscall(87,temp,0,0,0,0,0);}
    }
    syscall(11,data,bytes+length+14,0,0,0,0);
    return ok;
}

fn cine_load(path) {
    if !path {return 0;}
    let fd=syscall(2,path,0x80800,0,0,0,0);
    if fd<0 {return 0;}
    let bytes=syscall(8,fd,0,2,0,0,0);
    let limit=CINE_HEADER_BYTES+65536*CINE_CUT_BYTES+16384*8+CINE_MAX_KEYS*CINE_KEY_BYTES;
    let seq=0;
    if bytes>=CINE_HEADER_BYTES && bytes<=limit && syscall(8,fd,0,0,0,0,0)==0 {
        let data=alloc(bytes+1);
        if data>0 {
            if cine__io(fd,0,data,bytes) && syscall(0,fd,data+bytes,1,0,0,0)==0 {
                seq=cine_unpack(data,bytes);
            }
            syscall(11,data,bytes+1,0,0,0,0);
        }
    }
    syscall(3,fd,0,0,0,0,0);
    return seq;
}
