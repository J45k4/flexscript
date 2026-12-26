// Parameter sets. Only single-layer, progressive 4:2:0 pictures are handled.
// The profile/tier syntax has a fixed 88-bit profile part at each layer.
// Check the actual coding tools and dimensions as they are signalled.
fn hevc_profile(b,last) {
    if last>6 || !hevc_skip_bits(b,96) {return 0;}
    let sub=hevc_bits(b,2*last);
    if last && hevc_bits(b,16-2*last) {return 0;}
    while last {
        last=last-1;
        let f=(sub>>(2*last))&3;
        if f&2 {hevc_skip_bits(b,88);}
        if f&1 {hevc_skip_bits(b,8);}
    }
    return !hevc_error(b);
}
fn hevc_ordering(b,last) {
    let i=last;if hevc_bit(b) {i=0;}
    let capacity=0;let reorder=0;
    while i<=last {
        let n=hevc_ue(b)+1;let r=hevc_ue(b);hevc_ue(b);
        if n>16 || n<capacity || r>=n || r<reorder {return 0;}
        capacity=n;reorder=r;i=i+1;
    }
    store64(b+160,capacity);store64(b+168,reorder);
    return !hevc_error(b);
}
// HRD timing cannot affect decoded samples, but its variable-length syntax
// must be consumed to reach the extension and RBSP trailing bits.
fn hevc_hrd(b,last) {
    let kinds=hevc_bit(b)+hevc_bit(b);let sub=0;
    if kinds {
        sub=hevc_bit(b);
        if sub {hevc_skip_bits(b,19);}
        hevc_skip_bits(b,23+4*sub);
    }
    let i=0;
    while i<=last {
        let low=0;
        if hevc_bit(b) || hevc_bit(b) {hevc_ue(b);}else {low=hevc_bit(b);}
        let count=1;if !low {count=hevc_ue(b)+1;}
        if count>32 {return 0;}
        let n=count*kinds;
        while n {
            hevc_ue(b);hevc_ue(b);
            if sub {hevc_ue(b);hevc_ue(b);}
            hevc_bit(b);n=n-1;
        }
        i=i+1;
    }
    return !hevc_error(b);
}
fn hevc_timing(b) {
    if !hevc_bits(b,32) || !hevc_bits(b,32) {return 0;}
    if hevc_bit(b) {hevc_ue(b);}
    return !hevc_error(b);
}
fn hevc_vps(b) {
    store64(b+232,hevc_bits(b,4));
    if hevc_bits(b,8)!=192 {return 0;}
    let last=hevc_bits(b,3);store64(b+224,last);
    let nested=hevc_bit(b);
    if (!last && !nested) || hevc_bits(b,16)!=65535 ||
       !hevc_profile(b,last) || !hevc_ordering(b,last) {return 0;}
    if hevc_bits(b,6) || hevc_ue(b) {return 0;}
    if hevc_bit(b) {
        if !hevc_timing(b) {return 0;}
        let n=hevc_ue(b);
        if n>1 || (n && (hevc_ue(b) || !hevc_hrd(b,last))) {return 0;}
    }
    return !hevc_bit(b) && hevc_trailing(b);
}
fn hevc_vui(b,last) {
    if hevc_bit(b) && hevc_bits(b,8)==255 {hevc_skip_bits(b,32);}
    if hevc_bit(b) {hevc_bit(b);}
    if hevc_bit(b) {
        hevc_bits(b,3);store64(b+208,hevc_bit(b));
        if hevc_bit(b) {
            store64(b+1000,hevc_bits(b,8));store64(b+1008,hevc_bits(b,8));
            store64(b+216,hevc_bits(b,8));
        }
    }
    if hevc_bit(b) {hevc_ue(b);hevc_ue(b);}
    hevc_bit(b);if hevc_bit(b) {return 0;}hevc_bit(b);
    if hevc_bit(b) {hevc_ue(b);hevc_ue(b);hevc_ue(b);hevc_ue(b);}
    if hevc_bit(b) && (!hevc_timing(b) || (hevc_bit(b) && !hevc_hrd(b,last))) {return 0;}
    if hevc_bit(b) {
        hevc_bits(b,3);hevc_ue(b);hevc_ue(b);hevc_ue(b);hevc_ue(b);hevc_ue(b);
    }
    return !hevc_error(b);
}
fn hevc_sps(b) {
    if hevc_bits(b,4)!=load64(b+232) {return 0;}
    let last=hevc_bits(b,3);let nested=hevc_bit(b);
    if last>load64(b+224) || (!last && !nested) || !hevc_profile(b,last) {return 0;}
    store64(b+224,last);
    let id=hevc_ue(b);
    if id>15 || hevc_ue(b)!=1 {return 0;}
    store64(b+176,id);
    let w=hevc_ue(b);let h=hevc_ue(b);
    if !w || !h || w>16384 || h>16384 || w*h>16777216 {return 0;}
    let x=0;let y=0;let r=0;let bot=0;
    if hevc_bit(b) {
        x=2*hevc_ue(b);r=2*hevc_ue(b);y=2*hevc_ue(b);bot=2*hevc_ue(b);
    }
    if w-x-r!=load64(b+32) || h-y-bot!=load64(b+40) {return 0;}
    store64(b+48,w);store64(b+56,h);store64(b+192,x);store64(b+200,y);
    let depth=8+hevc_ue(b);
    if (depth!=8 && depth!=10) || hevc_ue(b)+8!=depth {return 0;}
    store64(b+64,depth);
    let bits=hevc_ue(b)+4;
    if bits>16 || !hevc_ordering(b,last) {return 0;}
    store64(b+152,bits);
    let cb=hevc_ue(b)+3;let ctb=cb+hevc_ue(b);
    let tb=hevc_ue(b)+2;let max=tb+hevc_ue(b);
    let inter=hevc_ue(b);let intra=hevc_ue(b);
    if ctb<4 || ctb>6 || tb>=cb || max>5 || max>ctb || inter>ctb-tb ||
       intra>ctb-tb || ((w|h)&((1<<cb)-1)) {return 0;}
    store64(b+72,ctb);store64(b+80,cb);store64(b+88,tb);store64(b+96,max);
    store64(b+104,inter);store64(b+112,intra);
    if hevc_bit(b) {return 0;} // scaling lists
    store64(b+120,hevc_bit(b));store64(b+128,hevc_bit(b));
    if hevc_bit(b) {return 0;} // PCM
    let sets=hevc_ue(b);if sets>64 {return 0;}
    store64(b+184,sets);
    let i=0;
    while i<sets {
        if !hevc_read_rps(b,i) {return 0;}
        i=i+1;
    }
    if hevc_bit(b) {return 0;} // long-term references
    store64(b+136,hevc_bit(b));store64(b+144,hevc_bit(b));
    store64(b+216,2);store64(b+1000,2);store64(b+1008,2); // unspecified colour
    if hevc_bit(b) && !hevc_vui(b,last) {return 0;}
    return !hevc_bit(b) && hevc_trailing(b);
}
fn hevc_filter_params(b,dst) {
    let enable=!hevc_bit(b);let beta=0;let tc=0;
    if enable {
        beta=2*hevc_se(b);tc=2*hevc_se(b);
        if beta< -12 || beta>12 || tc< -12 || tc>12 {return 0;}
    }
    store64(dst,enable);store64(dst+8,beta);store64(dst+16,tc);
    return !hevc_error(b);
}
fn hevc_pps(b) {
    let id=hevc_ue(b);
    if id>63 || hevc_ue(b)!=load64(b+176) || hevc_bit(b) {return 0;}
    store64(b+264,id);store64(b+272,hevc_bit(b));store64(b+280,hevc_bits(b,3));
    store64(b+288,hevc_bit(b));store64(b+296,hevc_bit(b));
    let l0=hevc_ue(b)+1;let l1=hevc_ue(b)+1;let qp=26+hevc_se(b);
    if l0>15 || l1>15 || qp< -6*(hevc_depth(b)-8) || qp>51 {return 0;}
    store64(b+304,l0);store64(b+312,l1);store64(b+320,qp);
    store64(b+328,hevc_bit(b));store64(b+336,hevc_bit(b));
    if hevc_bit(b) {
        let qg=hevc_ctb_log(b)-hevc_ue(b);
        if qg<load64(b+80) {return 0;}store64(b+344,qg);
    }
    let cb=hevc_se(b);let cr=hevc_se(b);
    if cb< -12 || cb>12 || cr< -12 || cr>12 {return 0;}
    store64(b+352,cb);store64(b+360,cr);store64(b+368,hevc_bit(b));
    store64(b+376,hevc_bit(b));store64(b+384,hevc_bit(b));store64(b+392,hevc_bit(b));
    if hevc_bit(b) {return 0;} // tiles
    store64(b+400,hevc_bit(b));store64(b+408,hevc_bit(b));store64(b+424,1);
    if hevc_bit(b) {
        store64(b+416,hevc_bit(b));
        if !hevc_filter_params(b,b+424) {return 0;}
    }
    if hevc_bit(b) {return 0;} // scaling lists
    store64(b+448,hevc_bit(b));store64(b+456,2+hevc_ue(b));store64(b+464,hevc_bit(b));
    return hevc_merge_log(b)<=hevc_ctb_log(b) && !hevc_bit(b) && hevc_trailing(b);
}

// Save the hvcC NAL records to accept identical in-band repetitions. Parse
// in dependency order, independent of the order of the hvcC arrays.
fn hevc_config(b,p,n,tmp) {
    if load8(p)!=1 {return 0;}
    let size=(load8(p+21)&3)+1;
    if size==3 {return 0;}store64(b+240,size);
    let count=load8(p+22);let at=23;
    while count {
        if n-at<3 {return 0;}
        let kind=load8(p+at)&63;let num=vid_u16(p+at+1);at=at+3;
        while num {
            if n-at<2 {return 0;}
            let len=vid_u16(p+at);at=at+2;
            if len<3 || len>n-at || (vid_u16(p+at)>>3)!=(kind<<6) || !(load8(p+at+1)&7) {return 0;}
            if kind>=32 && kind<=34 {
                let slot=b+768+16*(kind-32);
                if load64(slot) || (load8(p+at+1)&7)!=1 {return 0;}
                store64(slot,p+at);store64(slot+8,len);
            }else if kind!=39 && kind!=40 {return 0;}
            at=at+len;num=num-1;
        }
        count=count-1;
    }
    if at!=n {return 0;}
    let i=0;
    while i<3 {
        let slot=b+768+16*i;
        if !load64(slot) {return 0;}
        let bytes=hevc_unescape(tmp,load64(slot)+2,load64(slot+8)-2);
        if !hevc_reader(b,tmp,bytes) {return 0;}
        if i==0 && !hevc_vps(b) {return 0;}
        if i==1 && !hevc_sps(b) {return 0;}
        if i==2 && !hevc_pps(b) {return 0;}
        i=i+1;
    }
    return 1;
}
