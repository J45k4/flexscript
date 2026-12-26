import "../../scripts/lib/host.flex";
import "../../libs/video/hevc.flex";

// Three constant-colour x265 frames, CTU 16, QP 14, one B picture.
// The Main vector has an 18x18 conformance window in a 24x24 coded
// picture. The Main 10 vector uses three WPP rows. No file I/O or codecs
// are needed to verify the hvcC and length-prefixed samples below.
fn check_hevc_picture(b,p,n,poc,samples,y,u,v) {
    let dst=hevc_decode(b,p,n);
    h_assert(dst && hevc_poc(b)==poc,"HEVC decode order");
    let i=0;
    while i<samples*3/2 {
        let expected=y;
        if i>=samples {expected=u;}
        if i>=samples*5/4 {expected=v;}
        let actual=load8(dst+i);
        if hevc_depth(b)==10 {actual=hevc_get16(dst+2*i);}
        h_assert(actual==expected,"HEVC planar output");
        i=i+1;
    }
    return 0;
}
fn check_hevc(depth,w,h,cfg,ihex,phex,bhex,y,u,v) {
    let conf=h_unhex(cfg);let bytes=h_len(cfg)/2;
    let idr=h_unhex(ihex);let ni=h_len(ihex)/2;
    let pred=h_unhex(phex);let np=h_len(phex)/2;
    let bi=h_unhex(bhex);let nb=h_len(bhex)/2;
    let n=0;
    while n<bytes {
        h_assert(!hevc_open(conf,n,w,h),"truncated hvcC");n=n+1;
    }
    h_assert(!hevc_open(conf,bytes,w+2,h),"HEVC dimensions");
    let b=hevc_open(conf,bytes,w,h);
    h_assert(b && hevc_depth(b)==depth && hevc_max_reorder(b)>0,"HEVC configuration");
    h_assert(!hevc_full_range(b) && hevc_matrix(b)==1,"HEVC BT.709");
    h_assert(!hevc_decode(b,pred,np),"missing P reference");
    n=4;
    while n<ni {
        vid_put32(idr,n-4);
        h_assert(!hevc_decode(b,idr,n),"truncated HEVC IDR");n=n+1;
    }
    vid_put32(idr,ni-4);
    let joined=h_take(ni*2);
    bytes_copy(joined,idr,ni);bytes_copy(joined+ni,idr,ni);
    h_assert(!hevc_decode(b,joined,ni*2),"multiple slices");
    let size=w*h;
    check_hevc_picture(b,idr,ni,0,size,y,u,v);
    h_assert(!hevc_decode(b,bi,nb),"missing B reference");
    // A rejected P picture must leave the previous reference usable.
    let last=load8(pred+np-1);store8(pred+np-1,0);
    h_assert(!hevc_decode(b,pred,np) && hevc_poc(b)==0,"missing CABAC stop bit");
    store8(pred+np-1,last);
    check_hevc_picture(b,pred,np,2,size,y,u,v);
    check_hevc_picture(b,bi,nb,1,size,y,u,v);
    check_hevc_picture(b,idr,ni,0,size,y,u,v);
    hevc_close(b);
    // hvcC also supports one- and two-byte lengths. Three is reserved.
    let field=load8(conf+21)&252;
    n=1;
    while n<=3 {
        store8(conf+21,field+n-1);
        b=hevc_open(conf,bytes,w,h);
        if n==3 {h_assert(!b,"reserved HEVC NAL size");}
        else {
            h_assert(b,"short HEVC NAL size");
            check_hevc_picture(b,idr+4-n,ni-4+n,0,size,y,u,v);
            hevc_close(b);
        }
        n=n+1;
    }
    return 0;
}
// Put each part of an escape sequence on either side of a word
// boundary. The fast path must still check a pending two-zero prefix.
fn check_hevc_escape() {
    let src=h_take(48);let dst=h_take(48);let at=0;
    while at<40 {
        bytes_fill(src,177,48);store8(dst+47,192);
        store8(src+at,0);store8(src+at+1,0);store8(src+at+2,3);
        store8(src+at+3,1);
        h_assert(hevc_unescape(dst,src,48)==47 && load8(dst+47)==192,"HEVC escape size");
        h_assert(bytes_common_prefix(src,dst,at+2)==at+2 &&
                 bytes_common_prefix(src+at+3,dst+at+2,45-at)==45-at,"HEVC escape data");
        h_assert(hevc_unescape(dst,src,at+3)==at+2,"terminal escape");
        store8(src+at+3,4);
        h_assert(!hevc_unescape(dst,src,48),"invalid escape");
        store8(src+at+2,1);
        h_assert(!hevc_unescape(dst,src,48),"unescaped start code");
        at=at+1;
    }
    return 0;
}
fn main() {
    check_hevc_escape();
    check_hevc(8,18,18,
        "0101600000009000000000001ef000fcfdf8f800000f03200001001840010c01ffff01600000030090000003000003001e913024210001002b42010101600000030090000003000003001ea0c8672499644eaf0b9a81010082000003000200000300301022000100064401c171a112",
        "000000192801ac3f80e029ffd39d7ffd34fc87ae3ea35c11822c6a5be0",
        "0000000c0201d0115610c619408c35a0",
        "0000000a0001e024be18578ef340",62,102,239);
    check_hevc(10,64,48,
        "0102200000009000000000001ef000fcfdfafa00000f03200001001840010c01ffff02200000030090000003000003001e913024210001002b42010102200000030090000003000003001ea020831365913abc2e6a04040208000003000800000300c04022000100064401c171a312",
        "000000252801ac3f6581a0e029ffd32cf917d5c87a40ce94c57e6fa0d5989eb454b7404d6f5b39a378",
        "000000110201d0115610c61935308c3de001e30302",
        "000000100001e024be1856d4c08ef8c003be0584",250,549,904);
    return 0;
}
