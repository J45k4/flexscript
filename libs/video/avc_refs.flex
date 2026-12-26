// Short-term decoded picture buffer for frame-coded AVC. Each slot contains
// a coded-size picture, its colocated motion field, a stable slot ID, POC
// and frame_num. Keep the DPB unchanged until the entire picture succeeds.
import "common.flex";
import "avc_bits.flex";

fn avc_slot(b,i) {return b+10240+40*i;}
fn avc_copy_tag(b,i) {return b+10920+8*i;}
fn avc_current(b,slot) {
    store64(b+168,slot);store64(b+176,load64(slot));store64(b+200,load64(slot+8));
    return 1;
}
fn avc_picture_storage(b) {
    let count=load64(b+48)*load64(b+56);let frame=count*384;
    let refs=load64(b+3712);
    // Baseline has no colocated prediction. Reuse its motion field.
    let fields=refs+1;if load64(b+4048)==66 {fields=1;}
    let bytes=(refs+2+fields)*frame+count*48;
    if bytes>268435456 {return 0;}
    let p=alloc(bytes);if p<=0 {return 0;}
    store64(b+152,p);store64(b+160,bytes);
    let mv=p+(refs+2)*frame;
    let i=0;
    while i<=refs {
        let q=avc_slot(b,i);
        store64(q,p+frame*i);store64(q+8,mv);store64(q+16,i+1);
        if fields>1 {mv=mv+frame;}
        i=i+1;
    }
    let meta=p+(refs+2+fields)*frame;
    store64(b+184,p+(refs+1)*frame);store64(b+192,meta);store64(b+208,meta+32*count);
    return avc_current(b,avc_slot(b,0));
}

// Picture order count types 0 and 2, using the previous reference picture
// across both frame_num and pic_order_cnt_lsb wrap-around.
fn avc_picture_order(b,nal,num) {
    let idr=(nal&31)==5;let poc=0;let top=0;
    let n=load64(b+88);let max=1<<load64(b+80);
    let prev=load64(b+3976);if idr {prev=0;}
    let extended=(prev&(-max))+num;
    if extended<prev {extended=extended+max;}
    store64(b+3992,extended);
    if n {
        let size=1<<n;let lsb=avc_bits(b,n);prev=load64(b+3968);
        if idr {prev=0;}
        let diff=lsb-(prev&(size-1));
        if diff<=0-size/2 {diff=diff+size;}
        else if diff>size/2 {diff=diff-size;}
        top=prev+diff;poc=top;
        if load64(b+3952) {poc=vid_min(top,top+avc_se(b));}
    }else {
        poc=2*extended;if !(nal&96) {poc=poc-1;}top=poc;
    }
    store64(b+3984,top);store64(b+3904,poc);store64(b+3960,num);
    return !avc_error(b);
}
fn avc_find_short(b,num) {
    let i=0;
    while i<load64(b+216) {
        if load64(load64(b+3736+8*i)+32)==num {return i;}
        i=i+1;
    }
    return -1;
}
fn avc_ref_precedes(a,d,poc,list) {
    if (a<poc)!=(d<poc) {return (a<poc)!=list;}
    if a<poc {return a>d;}
    return a<d;
}
// The default P list is already in descending PicNum order. B lists start
// on opposite sides of the current POC, nearest picture first on each side.
fn avc_default_lists(b,kind) {
    let n=load64(b+216);let poc=load64(b+3904);
    let list=0;
    while list<kind-1 {
        let r=b+14336+list*256;let i=0;
        while i<n {
            let item=load64(b+3736+i*8);let j=i;
            if kind==3 {
                while j && avc_ref_precedes(load64(item+24),load64(load64(r+j*8-8)+24),poc,list) {
                    store64(r+j*8,load64(r+j*8-8));j=j-1;
                }
            }
            store64(r+j*8,item);i=i+1;
        }
        list=list+1;
    }
    if kind==3 && n>1 {
        let r=b+14336;let i=0;
        while i<n && load64(r+i*8)==load64(r+256+i*8) {i=i+1;}
        if i==n {
            store64(r+256,load64(r+8));store64(r+264,load64(r));
        }
    }
    return 1;
}

// 8.2.4.3. Insert the named picture and discard matching entries only
// after the insertion point. Weighted P prediction can name one picture
// repeatedly with different weights, even when active > DPB size.
fn avc_ref_list(b,list,active) {
    let r=b+14336+256*list;let n=load64(b+216);
    if avc_bit(b) {
        let max=1<<load64(b+80);let pred=load64(b+3960);let i=0;
        let op=avc_ue(b);
        while op!=3 {
            if avc_error(b) || op>1 || i>=active {return 0;}
            let diff=avc_ue(b)+1;if diff>max {return 0;}
            if !op {diff=0-diff;}
            pred=(pred+diff)&(max-1);
            let found=avc_find_short(b,pred);if found<0 {return 0;}
            let item=load64(b+3736+8*found);
            let j=i;let carry=item;
            while j<n && carry!=0 {
                let old=load64(r+j*8);store64(r+j*8,carry);
                carry=old;if old==item {carry=0;}
                j=j+1;
            }
            if carry && n<32 {store64(r+n*8,carry);n=n+1;}
            i=i+1;op=avc_ue(b);
        }
    }
    if avc_error(b) || active>n {return 0;}
    let dst=b+6144+list*1024;let i=0;
    while i<active {
        bytes_copy(dst+32*i,load64(r+8*i),32);
        i=i+1;
    }
    return 1;
}

fn avc_weight_record(b,list,i) {return b+11264+48*(list*32+i);}
fn avc_weight_component(b,p,flag,denom) {
    let w=1<<denom;let d=0;
    if flag {
        w=avc_se(b);d=avc_se(b);
        if w< -128 || w>127 || d< -128 || d>127 {return 0;}
    }
    store64(p,w);store64(p+8,d);return !avc_error(b);
}
fn avc_weight_table(b,kind) {
    let mode=load64(b+3928);if kind==3 {mode=load64(b+3936);}
    store64(b+4008,mode);
    if mode!=1 {return 1;}
    let y=avc_ue(b);let c=avc_ue(b);
    if y>7 || c>7 {return 0;}
    store64(b+4016,y);store64(b+4024,c);
    let list=0;let n=load64(b+3728);
    while list<kind-1 {
        let i=0;
        while i<n {
            let p=avc_weight_record(b,list,i);
            if !avc_weight_component(b,p,avc_bit(b),y) {return 0;}
            let flag=avc_bit(b);
            if !avc_weight_component(b,p+16,flag,c) || !avc_weight_component(b,p+32,flag,c) {return 0;}
            i=i+1;
        }
        list=list+1;n=load64(b+3912);
    }
    return 1;
}
fn avc_slice_lists(b,kind) {
    let n=load64(b+3720);let m=0;
    if kind==3 {
        store64(b+3896,avc_bit(b));m=load64(b+3920);
    }
    if avc_bit(b) {
        n=avc_ue(b)+1;if kind==3 {m=avc_ue(b)+1;}
    }
    if n>32 || m>32 || avc_error(b) {return 0;}
    store64(b+3728,n);store64(b+3912,m);
    avc_default_lists(b,kind);
    if !avc_ref_list(b,0,n) || (m && !avc_ref_list(b,1,m)) {return 0;}
    return avc_weight_table(b,kind);
}

// Sliding-window marking, or explicit removal of short-term pictures
// (MMCO 1, common in hierarchical B streams). Reject long-term marking.
fn avc_marking(b,nal) {
    let remove=0;
    if (nal&31)==5 {
        avc_bit(b);if avc_bit(b) {return 0;}
        remove=65535;
    }else if avc_bit(b) {
        let max=1<<load64(b+80);
        let op=avc_ue(b);
        while op {
            if op!=1 || avc_error(b) {return 0;}
            let diff=avc_ue(b)+1;if diff>max {return 0;}
            let i=avc_find_short(b,(load64(b+3960)-diff)&(max-1));
            if i<0 || (remove&(1<<i)) {return 0;}
            remove=remove|(1<<i);op=avc_ue(b);
        }
        if !remove && load64(b+216)>=load64(b+3712) {return 0;}
    }
    store64(b+4000,remove);return !avc_error(b);
}
fn avc_finish_picture(b,nal) {
    if !(nal&96) {return 1;}
    let remove=load64(b+4000);let slots=b+3736;
    let slot=load64(b+168);let used=1<<(load64(slot+16)-1);
    let i=0;let n=0;
    while i<load64(b+216) && n+1<load64(b+3712) {
        if !(remove&(1<<i)) {
            let keep=load64(slots+i*8);store64(slots+n*8,keep);
            used=used|(1<<(load64(keep+16)-1));n=n+1;
        }
        i=i+1;
    }
    store64(b+216,n+1);
    while n {store64(slots+8*n,load64(slots+8*n-8));n=n-1;}
    store64(slot+24,load64(b+3904));store64(slot+32,load64(b+3960));store64(slots,slot);
    store64(b+3968,load64(b+3984));store64(b+3976,load64(b+3992));
    i=0;while used&(1<<i) {i=i+1;}
    return avc_current(b,avc_slot(b,i));
}

// Return 1 for I, 2 for P, 3 for B. Slices arrive in raster order.
fn avc_header(b,nal) {
    let first=load64(b+4056);
    if avc_ue(b)!=first {return 0;}
    let t=avc_ue(b);if t>9 {return 0;}t=t%5;
    let idr=(nal&31)==5;let kind=1;
    if t!=2 {
        if t>1 || idr || !load64(b+216) || (t && load64(b+4048)==66) {return 0;}
        kind=2+t;
    }
    if avc_ue(b)!=load64(b+104) {return 0;}
    let num=avc_bits(b,load64(b+80));
    if first && num!=load64(b+3960) {return 0;}
    if idr {
        let id=avc_ue(b);
        if num || id>65535 || (first && id!=load64(b+4064)) {return 0;}
        store64(b+4064,id);
    }
    let poc=load64(b+3904);let top=load64(b+3984);
    if !avc_picture_order(b,nal,num) {return 0;}
    if first && (poc!=load64(b+3904) || top!=load64(b+3984)) {return 0;}
    if kind>1 && !avc_slice_lists(b,kind) {return 0;}
    if nal&96 {
        let prev=load64(b+4000);
        if !avc_marking(b,nal) || (first && prev!=load64(b+4000)) {return 0;}
    }
    let idc=0;
    if load64(b+3880) && kind>1 {
        idc=avc_ue(b);if idc>2 {return 0;}
    }
    store64(b+4040,idc);
    let qp=load64(b+112)+avc_se(b);if qp<0 || qp>51 {return 0;}
    store64(b+224,qp);
    let disable=0;let a=0;let d=0;
    if load64(b+128) {
        disable=avc_ue(b);if disable>2 {return 0;}
        if disable!=1 {
            a=2*avc_se(b);d=2*avc_se(b);
            if a< -12 || a>12 || d< -12 || d>12 {return 0;}
        }
    }
    store64(b+232,disable);store64(b+240,a);store64(b+248,d);
    store64(b+4032,0);
    if avc_error(b) {return 0;}
    return kind;
}
