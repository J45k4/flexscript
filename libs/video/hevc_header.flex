// One complete independent slice per sample. Repeated static configuration
// NALs, AUD, prefix/suffix SEI, filler and end markers are allowed.
fn hevc_packet(b,packet,n) {
    let size=load64(b+240);let at=0;let src=0;
    while at<n {
        if n-at<size {return 0;}
        let len=0;let i=0;
        while i<size {len=(len<<8)|load8(packet+at);at=at+1;i=i+1;}
        if len<2 || len>n-at {return 0;}
        let p=packet+at;let h=vid_u16(p);let kind=(h>>9)&63;let tid=(h&7)-1;
        if (h&0x81f8) || tid<0 {return 0;}
        if kind<=9 || (kind>=16 && kind<=21) {
            if src || len<=2 || tid>load64(b+224) || (kind>=16 && tid) {return 0;}
            src=p+2;store64(b+824,len-2);store64(b+832,kind);store64(b+840,tid);
        }else if kind>=32 && kind<=34 {
            let slot=b+768+16*(kind-32);
            if len!=load64(slot+8) || bytes_common_prefix(load64(slot),p,len)!=len {return 0;}
        }else if kind<35 || kind>40 {return 0;}
        at=at+len;
    }
    return src;
}
fn hevc_picture_order(b,nal) {
    let bits=load64(b+152);let lsb=hevc_bits(b,bits);
    if (nal>=16 && nal<=18) || (nal==21 && !load64(b+560)) {return lsb;}
    let max=1<<bits;let prev=load64(b+552);let low=prev&(max-1);
    let poc=prev-low+lsb;
    if low-lsb>=max/2 {poc=poc+max;}
    if lsb-low>max/2 {poc=poc-max;}
    return poc;
}
fn hevc_weights(b) {
    let y=hevc_ue(b);let uv=y+hevc_se(b);
    if y>7 || uv<0 || uv>7 {return 0;}
    store64(b+672,y);store64(b+680,uv);
    let list=0;let total=0;
    while list<2 {
        let n=hevc_refs(b,list);
        let yflags=hevc_bits(b,n);let cflags=hevc_bits(b,n);
        let i=0;
        while i<n {
            let ref=hevc_ref(b,list,i);let mask=1<<(n-i-1);
            let c=0;
            while c<3 {
                let present=yflags&mask;if c {present=cflags&mask;}
                let shift=hevc_denom(b,c);
                let weight=1<<shift;let offset=0;
                if present {
                    total=total+1;
                    let delta=hevc_se(b);offset=hevc_se(b);
                    if delta< -128 || delta>127 || total>24 {return 0;}
                    weight=weight+delta;
                    if c {
                        if offset< -512 || offset>508 {return 0;}
                        offset=hevc_clip(offset+128-((128*weight)>>shift),-128,127);
                    }else if offset< -128 || offset>127 {return 0;}
                }
                store64(ref+8+16*c,weight);store64(ref+16+16*c,offset<<(hevc_depth(b)-8));
                c=c+1;
            }
            i=i+1;
        }
        list=list+1;
    }
    return !hevc_error(b);
}
fn hevc_inter_header(b,count) {
    let bi=hevc_slice_type(b)==0;
    if count<=0 {return 0;}
    let override=hevc_bit(b);let list=0;
    while list<=bi {
        let n=load64(b+304+list*8);
        if override {n=hevc_ue(b)+1;}
        if n>15 {return 0;}
        store64(b+608+list*8,n);list=list+1;
    }
    list=0;
    while list<=bi {
        let modify=load64(b+448) && count>1 && hevc_bit(b);
        let i=0;
        while i<hevc_refs(b,list) {
            let idx=i%count;
            if modify {idx=hevc_bits(b,word_high_bit(count-1)+1);}
            if idx>=count {return 0;}
            store64(hevc_ref(b,list,i),load64(b+1600+128*list+8*idx));
            i=i+1;
        }
        list=list+1;
    }
    if bi {store64(b+648,hevc_bit(b));}
    if load64(b+296) && hevc_bit(b) {store64(b+728,bi);}
    if hevc_temporal(b) {
        let col=bi && !hevc_bit(b);store64(b+632,col);
        let n=hevc_refs(b,col);
        if n>1 {
            let idx=hevc_ue(b);if idx>=n {return 0;}store64(b+640,idx);
        }
    }
    if load64(b+376+8*bi) {
        store64(b+664,1);if !hevc_weights(b) {return 0;}
    }
    let merge=5-hevc_ue(b);
    if merge<1 {return 0;}store64(b+656,merge);
    return !hevc_error(b);
}
fn hevc_slice_params(b) {
    let qp=load64(b+320)+hevc_se(b);
    if qp< -6*(hevc_depth(b)-8) || qp>51 {return 0;}
    store64(b+584,qp);
    let c=1;
    while c<=2 {
        let delta=0;if load64(b+368) {delta=hevc_se(b);}
        let offset=hevc_pps_offset(b,c)+delta;
        if delta< -12 || delta>12 || offset< -12 || offset>12 {return 0;}
        store64(b+584+8*c,offset);c=c+1;
    }
    if load64(b+416) && hevc_bit(b) {
        if !hevc_filter_params(b,b+704) {return 0;}
    }else {bytes_copy(b+704,b+424,24);}
    if load64(b+408) && (hevc_sao_luma(b) || hevc_sao_chroma(b) || hevc_deblock(b)) {
        hevc_bit(b);
    }
    if load64(b+400) {
        let n=hevc_ue(b);
        if n!=load64(b+544)-1 {return 0;}
        if n {
            let bits=hevc_ue(b)+1;if bits>32 {return 0;}
            let i=0;
            while i<n {store64(b+26624+8*i,1+hevc_bits(b,bits));i=i+1;}
        }
    }
    if load64(b+464) {
        let n=hevc_ue(b);if n>256 || !hevc_skip_bits(b,8*n) {return 0;}
    }
    return hevc_align(b);
}
fn hevc_header(b,nal) {
    bytes_fill(b+568,0,176);
    if !hevc_bit(b) {return 0;}
    if nal>=16 {hevc_bit(b);}
    if hevc_ue(b)!=load64(b+264) {return 0;}
    hevc_skip_bits(b,load64(b+280));
    let kind=hevc_ue(b);
    if kind>2 || (nal>=16 && kind!=2) || (load64(b+272) && !hevc_bit(b)) {return 0;}
    store64(b+576,kind);store64(b+728,kind);
    let n=load64(b+184);let set=hevc_rps_at(b,n);
    if nal==19 || nal==20 {store64(set,0);}
    else {
        let poc=hevc_picture_order(b,nal);
        if poc< -2147483648 || poc>=2147483647 {return 0;}store64(b+568,poc);
        if hevc_bit(b) {
            if !n {return 0;}
            let idx=hevc_bits(b,word_high_bit(n-1)+1);
            if idx>=n {return 0;}set=hevc_rps_at(b,idx);
        }else if !hevc_read_rps(b,n) {return 0;}
        if load64(b+136) {store64(b+624,hevc_bit(b));}
    }
    store64(b+736,set);
    let count=hevc_lists(b,set);
    if count<0 || (nal>=16 && count) {return 0;}
    if load64(b+128) {
        store64(b+688,hevc_bit(b));store64(b+696,hevc_bit(b));
    }
    if kind!=2 && !hevc_inter_header(b,count) {return 0;}
    return hevc_slice_params(b);
}

// WPP entry point offsets include emulation prevention bytes. Translate
// them into lengths in the unescaped data, accounting for header escapes
// before counting individual rows. Each row ends with a stop bit.
fn hevc_substreams(b,src,n,rbsp_len) {
    let header=load64(b+8)/8;let left=rbsp_len-header;
    let count=1;if load64(b+400) {count=load64(b+544);}
    let raw=header;
    if count>1 && rbsp_len!=n {
        raw=0;let i=0;let zeros=0;
        while i<header {
            if raw>=n {return 0;}
            let v=load8(src+raw);raw=raw+1;
            if zeros==2 && v==3 {zeros=0;}
            else {
                if v {zeros=0;}else {zeros=zeros+1;}
                i=i+1;
            }
        }
    }
    let row=0;
    while row<count-1 {
        let p=b+26624+8*row;let size=load64(p);
        if size>n-raw {return 0;}
        let end=raw+size;
        if rbsp_len!=n {
            let zeros=0;
            while raw<end {
                if zeros<2 && end-raw>=8 && hevc_no_zero(load64(src+raw)) {
                    raw=raw+8;zeros=0;
                }else {
                    let v=load8(src+raw);raw=raw+1;
                    if zeros==2 && v==3 {size=size-1;}
                    if v {zeros=0;}else {zeros=zeros+1;}
                }
            }
        }
        if size<2 || size>left {return 0;}
        store64(p,size);left=left-size;raw=end;row=row+1;
    }
    if left<2 {return 0;}
    store64(b+26624+8*row,left);
    return load64(b)+header;
}
