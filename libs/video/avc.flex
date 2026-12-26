// MP4 AVC, progressive 8-bit 4:2:0, I/P/B slices in raster order.
// Keep reference pictures at coded size. Only the returned copy is cropped.
import "avc_refs.flex";
import "avc_scaling.flex";
import "avc_syntax.flex";
import "avc_cab_residual.flex";
import "avc_predict.flex";
import "avc_inter.flex";
import "avc_filter.flex";

// Decoder layout (word offsets in bytes)
// 0..31 bit reader, 32 width, 40 height, 48 columns, 56 rows,
// 64 crop x, 72 crop y, 80 frame_num bits, 88 poc bits (0 for type 2),
// 96 SPS id, 104 PPS id, 112 initial QP, 120 chroma offset,
// 128 filter control present, 136 constrained intra, 144 NAL length bytes,
// 152 picture arena, 160 arena size, 168 current slot, 176 current,
// 184 output, 192 meta, 200 mvs, 208 intra modes, 216 available references,
// 224 QP, 232 deblocking idc, 240 alpha, 248 beta, 256 coefficient scratch.
// 3712 reference capacity, 3720 default L0 count, 3728 slice L0 count,
// 3736..3863 DPB slot pointers in descending PicNum order.
// 3864 range, 3872 matrix, 3880 CABAC, 3888 direct8, 3896 spatial direct,
// 3904 POC, 3912 slice L1 count, 3920 default L1 count, 3928 P weights,
// 3936 B weights, 3944 transform8, 3952 bottom POC present, 3960 frame_num,
// 3968 previous reference top POC, 3976 previous extended frame_num,
// 3984 top POC, 3992 extended frame_num, 4000 marking mask, 4008 weights,
// 4016/4024 luma/chroma denominators, 4032 previous delta, 4040 CABAC idc,
// 4048 profile, 4056 first MB of slice, 4064 IDR picture ID.
// 4072 SPS scaling flag, 4080 Cr QP offset, 4088 saved avcC length,
// 4096..6143 CABAC and motion scratch, 6144 two reference
// lists (32 x 32 bytes each), 10240 DPB slot records, 10920 copy tags,
// 11264 weight table, 14336 list scratch, 14848 CAVLC 8x8 scratch,
// 15360 two packed predictions, border padding and filter scratch,
// 15872..16095 scaling lists, 16384 onward saved avcC for in-band repeats.
// VUI signal range and matrix coefficients for RGB presentation.
fn avc_full_range(b) {return load64(b+3864);}
fn avc_matrix(b) {return load64(b+3872);}
fn avc_sps(b) {
    let profile=avc_bits(b,8);store64(b+4048,profile);avc_bits(b,16);
    let id=avc_ue(b);if id>31 {return 0;}store64(b+96,id);
    bytes_fill(b+15872,16,224);
    if profile==100 {
        if avc_ue(b)!=1 || avc_ue(b) || avc_ue(b) || avc_bit(b) {return 0;}
        store64(b+4072,avc_bit(b));
        if load64(b+4072) && !avc_scaling_lists(b,0) {return 0;}
    }else if profile!=66 && profile!=77 {return 0;}
    let f=avc_ue(b)+4;if f>16 {return 0;}store64(b+80,f);
    let poc=avc_ue(b);
    if !poc {
        let k=avc_ue(b)+4;if k>16 {return 0;}store64(b+88,k);
    }else if poc!=2 {return 0;}
    let refs=avc_ue(b);if refs>16 || avc_bit(b) {return 0;}
    if !refs {refs=1;}store64(b+3712,refs);
    let cols=avc_ue(b)+1;let rows=avc_ue(b)+1;
    if cols>1024 || rows>1024 || cols*rows>65536 || !avc_bit(b) {return 0;}
    store64(b+3888,avc_bit(b));
    let x=0;let y=0;let r=0;let d=0;
    if avc_bit(b) {
        x=2*avc_ue(b);r=2*avc_ue(b);y=2*avc_ue(b);d=2*avc_ue(b);
    }
    if avc_bit(b) {
        if avc_bit(b) && avc_bits(b,8)==255 {avc_bits(b,32);}
        if avc_bit(b) {avc_bit(b);}
        if avc_bit(b) {
            avc_bits(b,3);store64(b+3864,avc_bit(b));
            if avc_bit(b) {avc_bits(b,16);store64(b+3872,avc_bits(b,8));}
        }
    }
    if avc_error(b) || cols*16-x-r!=load64(b+32) || rows*16-y-d!=load64(b+40) {return 0;}
    store64(b+48,cols);store64(b+56,rows);store64(b+64,x);store64(b+72,y);
    return 1;
}
fn avc_pps(b) {
    let id=avc_ue(b);if id>255 || avc_ue(b)!=load64(b+96) {return 0;}
    store64(b+104,id);
    store64(b+3880,avc_bit(b));store64(b+3952,avc_bit(b));
    if avc_ue(b) {return 0;} // slice groups
    let l0=avc_ue(b)+1;let l1=avc_ue(b)+1;
    if l0>32 || l1>32 {return 0;}
    store64(b+3720,l0);store64(b+3920,l1);
    store64(b+3928,avc_bit(b));let bipred=avc_bits(b,2);
    if bipred>2 {return 0;}store64(b+3936,bipred);
    let qp=26+avc_se(b);avc_se(b);let c=avc_se(b);
    if qp<0 || qp>51 || c< -12 || c>12 {return 0;}
    store64(b+112,qp);store64(b+120,c);
    store64(b+128,avc_bit(b));store64(b+136,avc_bit(b));
    if avc_bit(b) {return 0;}
    let cr=c;
    if load64(b+8)<load64(b+16) {
        store64(b+3944,avc_bit(b));
        if avc_bit(b) && !avc_scaling_lists(b,1) {return 0;}
        cr=avc_se(b);if cr< -12 || cr>12 {return 0;}
    }
    store64(b+4080,cr);
    return !avc_error(b) && load64(b+8)==load64(b+16);
}
fn avc_config(b,p,n,tmp) {
    if n<7 || load8(p)!=1 || (load8(p+5)&31)!=1 {return 0;}
    let size=(load8(p+4)&3)+1;if size==3 {return 0;}store64(b+144,size);
    let at=6;let kind=7;
    while kind<=8 {
        if n-at<3 {return 0;}
        let len=vid_u16(p+at);at=at+2;
        if len<2 || len>n-at || (load8(p+at)&159)!=kind ||
           !avc_rbsp(b,tmp,p+at+1,len-1) {return 0;}
        at=at+len;
        if kind==7 {
            if !avc_sps(b) || at>=n || load8(p+at)!=1 {return 0;}
            at=at+1;
        }else if !avc_pps(b) {return 0;}
        kind=kind+1;
    }
    return 1;
}
fn avc_close(b) {
    if b>0 {
        if load64(b+152)>0 {syscall(11,load64(b+152),load64(b+160),0,0,0,0);}
        syscall(11,b,16384+load64(b+4088),0,0,0,0);
    }
    return 0;
}
fn avc_open(config,n,w,h) {
    if config<=0 || n<7 || n>1048576 || w<1 || h<1 || w>16384 || h>16384 {return 0;}
    let b=alloc(16384+n);if b<=0 {return 0;}
    store64(b+4088,n);bytes_copy(b+16384,config,n);
    store64(b+32,w);store64(b+40,h);
    let tmp=alloc(n);if tmp<=0 {return avc_close(b);}
    let ok=avc_config(b,config,n,tmp);syscall(11,tmp,n,0,0,0,0);
    if !ok {return avc_close(b);}
    if !avc_picture_storage(b) {return avc_close(b);}
    return b;
}

// Luma block indices visit 8x8 quadrants, then their four 4x4 blocks.
fn avc_bx(i) {return (i&1)|((i>>1)&2);}
fn avc_by(i) {return ((i>>1)&1)|((i>>2)&2);}
fn avc_bi(x,y) {return (x&1)+2*(y&1)+2*(x&2)+4*(y&2);}
fn avc_nc(m,i,col,row,cols) {
    let a=-1;let d=-1;
    if i<16 {
        let x=avc_bx(i);let y=avc_by(i);
        if x {a=load8(m+4+avc_bi(x-1,y));}
        else if col {a=load8(m-32+4+avc_bi(3,y));}
        if y {d=load8(m+4+avc_bi(x,y-1));}
        else if row {d=load8(m-cols*32+4+avc_bi(x,3));}
    }else {
        if i&1 {a=load8(m+4+i-1);}
        else if col {a=load8(m-32+4+i+1);}
        if i&2 {d=load8(m+4+i-2);}
        else if row {d=load8(m-cols*32+4+i+2);}
    }
    if a<0 {if d<0 {return 0;}return d;}
    if d<0 {return a;}
    return (a+d+1)>>1;
}
// CAVLC interleaves four 4x4 residual scans into one 8x8 scan.
fn avc_cavlc8(b,group) {
    let scratch=b+14848;let i=0;
    while i<64 {
        let src=avc_scan(group+128*(i&3),16,i>>2);
        store64(scratch+8*avc_scan8(i),load64(src));i=i+1;
    }
    bytes_copy(group,scratch,512);return 1;
}
fn avc_coefficients(b,m,col,row,cols,cbp,i16,tr8) {
    let c=b+256;bytes_fill(c,0,27*128);
    let max=16;
    if i16 {
        if avc_residual(b,avc_nc(m,0,col,row,cols),16,c+24*128)<0 {return 0;}
        max=15;
    }
    let i=0;
    while i<16 {
        if cbp&(1<<(i>>2)) {
            let count=avc_residual(b,avc_nc(m,i,col,row,cols),max,c+128*i);
            if count<0 {return 0;}store8(m+4+i,count);
            if tr8 && (i&3)==3 {avc_cavlc8(b,c+128*(i-3));}
        }
        i=i+1;
    }
    if cbp&48 {
        if avc_residual(b,-1,4,c+25*128)<0 || avc_residual(b,-1,4,c+26*128)<0 {return 0;}
    }
    if cbp&32 {
        while i<24 {
            let count=avc_residual(b,avc_nc(m,i,col,row,cols),15,c+128*i);
            if count<0 {return 0;}store8(m+4+i,count);i=i+1;
        }
    }
    return !avc_error(b);
}
fn avc_modes(b,p,cols,left,top,tr8) {
    let i=0;
    while i<16 {
        let x=avc_bx(i);let y=avc_by(i);let mode=2;
        if (x || left) && (y || top) {
            let a=0;let d=0;
            if x {a=load8(p+avc_bi(x-1,y));}
            else {a=load8(p-16+avc_bi(3,y));}
            if y {d=load8(p+avc_bi(x,y-1));}
            else {d=load8(p-16*cols+avc_bi(x,3));}
            mode=vid_min(a,d);
        }
        mode=avc_pred_mode(b,mode);
        if tr8 {bytes_fill(p+i,mode,4);i=i+4;}
        else {store8(p+i,mode);i=i+1;}
    }
    return !avc_error(b);
}
fn avc_reconstruct4(y,s,p,c,qp,left,top,tl,tr,weights,nz) {
    let i=0;
    while i<16 {
        let x=avc_bx(i);let r=avc_by(i);
        let l=x || left;let t=r || top;
        let corner=tl;if x || r {corner=l && t;}
        let right=tr;
        if r {right=x<3 && avc_bi(x+1,r-1)<i;}
        else if x<3 {right=top;}
        let dst=y+4*x+4*r*s;
        if !avc_pred4(dst,s,load8(p+i),l,t,corner,right) {return 0;}
        if load8(nz+i) {avc_res_add(dst,s,c+128*i,qp,0,weights);}
        i=i+1;
    }
    return 1;
}
fn avc_pcm_plane(b,p,s,w) {
    let r=0;
    while r<w {
        let x=0;
        while x<w {store8(p+x,avc_bits(b,8));x=x+1;}
        p=p+s;r=r+1;
    }
    return !avc_error(b);
}
fn avc_chroma_qp(qp) {
    if qp<0 {return 0;}if qp>51 {qp=51;}
    if qp<30 {return qp;}
    return load8("MNOPPQRRSSTTUUUVVVWWWW"+qp-30)-48;
}
// Motion is optional. Its first five words are the prediction callback,
// command buffer, mapped picture, batch capacity and command count. The
// syntax pass needs neighbouring modes and vectors but no pixel values.
// The callback reconstructs inter blocks, including their residuals. Then
// replay intra blocks in raster order so their edges are fully reconstructed.
fn avc_reconstruct_mb(b,y,u,v,s,m,p,coeff,flags) {
    let left=flags&1;let top=(flags>>1)&1;let tl=(flags>>2)&1;let tr=(flags>>3)&1;
    let pred=flags>>4;let intra=load8(m+2);let i16=(load8(m+30)>>2)&1;
    let cbp=load8(m+28);let chroma=load8(m+31)&3;let qp=load8(m);
    let weights=b+15872+48*!intra;
    if intra {
        if !avc_pred8(u,s/2,chroma,left,top,tl) || !avc_pred8(v,s/2,chroma,left,top,tl) {return 0;}
        if i16 && !avc_pred16(y,s,pred,left,top,tl) {return 0;}
    }
    if load8(m+3) {
        if !avc_reconstruct8(y,s,p,coeff,qp,left,top,tl,tr,intra,b+15968+64*!intra,cbp) {return 0;}
    }else if intra && !i16 {
        if !avc_reconstruct4(y,s,p,coeff,qp,left,top,tl,tr,weights,m+4) {return 0;}
    }else if i16 || (cbp&15) {
        avc_add_luma(y,s,coeff,qp,i16,weights,m+4);
    }
    if cbp&48 {avc_add_chroma(u,v,s,coeff,load8(m+1),load8(m+31)>>2,weights);}
    return 1;
}
fn avc_predict_batch(b,motion,first,end) {
    if !ffi_call(load64(motion),motion,b,first,end,0,0) {return 0;}
    let s=load64(b+48)*16;let size=s*load64(b+56)*16;let frame=load64(b+176);
    let cmd=load64(motion+8);let stop=cmd+3464*load64(motion+32);
    while cmd<stop {
        let index=load64(cmd)&65535;let m=load64(b+192)+32*index;
        if load8(m+2) {
            let row=index/load64(b+48);let col=index%load64(b+48);
            let y=frame+16*(row*s+col);let u=frame+size+8*(row*(s/2)+col);
            let p=load64(b+208)+16*index;
            if !avc_reconstruct_mb(b,y,u,u+size/4,s,m,p,cmd+8,load64(cmd)>>16) {return 0;}
        }
        cmd=cmd+3464;
    }
    store64(motion+32,0);return 1;
}
fn avc_mb(b,index,kind,t,motion) {
    let cols=load64(b+48);let rows=load64(b+56);
    let col=index%cols;let row=index/cols;let s=cols*16;
    let size=cols*rows*256;let frame=load64(b+176);
    let y=frame+16*(row*s+col);
    let u=frame+size+8*(row*(s/2)+col);let v=u+size/4;
    let m=load64(b+192)+32*index;let p=load64(b+208)+16*index;
    let intra=t>=23;let i16=t>=24;let cab=load64(b+3880);
    let first=load64(b+4056);
    if motion && index>first && (index-first)%load64(motion+24)==0 {
        if !avc_predict_batch(b,motion,index-load64(motion+24),index) {return 0;}
    }
    let a=col>0 && index>first;let d=index-cols>=first;
    let left=a;let top=d;let tl=col>0 && index-cols-1>=first;
    let tr=col+1<cols && index-cols+1>=first;
    let chroma=0;let cbp=0;let pred=0;let tr8=0;let allow8=0;
    store8(m+30,(t<0)+2*(kind==3 && t<=0)+4*i16);
    if intra {
        store8(m+2,1);avc_mv_intra(load64(b+200),col,row,cols);
        if t==48 {
            // CABAC's terminating interval can leave unused bits in the
            // final byte. Only CAVLC requires zero-valued alignment bits.
            let pad=avc_bits(b,(-load64(b+8))&7);
            if avc_error(b) || (!cab && pad) {return 0;}
            bytes_fill(m+4,16,24);store8(m+28,47);store8(m+29,7);store64(b+4032,0);
            if !avc_pcm_plane(b,y,s,16) || !avc_pcm_plane(b,u,s/2,8) ||
               !avc_pcm_plane(b,v,s/2,8) {return 0;}
            return !cab || avc_cab_restart(b);
        }
        if load64(b+136) {
            left=left && load8(m-32+2);top=top && load8(m-32*cols+2);
            tl=tl && load8(m-32*cols-32+2);tr=tr && load8(m-32*cols+32+2);
        }
        if i16 {
            pred=(t-24)&3;cbp=16*(((t-24)/4)%3);
            if t>=36 {cbp=cbp+15;}
        }else {
            if load64(b+3944) {tr8=avc_transform_flag(b,m,a,d,cols);}
            if !avc_modes(b,p,cols,left,top,tr8) {return 0;}
        }
        chroma=avc_chroma_mode(b,m,a,d,cols);
        if chroma>3 {return 0;}
    }else {
        let shape=avc_motion(b,kind,t,col,row,cols);
        if !shape || (!motion && !avc_inter(b,col,row,cols,rows,y,u,v)) {return 0;}
        allow8=shape==2;
    }
    if !i16 && t>=0 {
        cbp=avc_cbp(b,m,a,d,cols,intra);
        if allow8 && (cbp&15) && load64(b+3944) {tr8=avc_transform_flag(b,m,a,d,cols);}
    }
    store8(m+3,tr8);store8(m+28,cbp);
    let qp=load64(b+224);let delta=0;
    if cbp || i16 {
        delta=avc_qp_delta(b);if delta< -26 || delta>25 {return 0;}
        qp=(qp+delta+52)%52;store64(b+224,qp);
    }
    store64(b+4032,delta!=0);
    let qpc=avc_chroma_qp(qp+load64(b+120));let qpr=avc_chroma_qp(qp+load64(b+4080));
    store8(m,qp);store8(m+1,qpc);store8(m+31,(qpr<<2)|chroma);
    if avc_error(b) {return 0;}
    if !intra && !cbp {return 1;}
    if cab {
        if !avc_cab_coefficients(b,m,a,d,cols,cbp,i16,tr8) {return 0;}
    }else if !avc_coefficients(b,m,a,d,cols,cbp,i16,tr8) {return 0;}
    let flags=left|(top<<1)|(tl<<2)|(tr<<3)|(pred<<4);
    if motion {
        let count=load64(motion+32);if count>=load64(motion+24) {return 0;}
        let cmd=load64(motion+8)+3464*count;
        store64(cmd,index|(flags<<16));bytes_copy(cmd+8,b+256,3456);
        store64(motion+32,count+1);return 1;
    }
    return avc_reconstruct_mb(b,y,u,v,s,m,p,b+256,flags);
}
// Decode one complete slice and return the index of its successor.
fn avc_slice(b,nal,first,count,filter,ctx,motion) {
    store64(b+4056,first);
    let kind=avc_header(b,nal);if !kind {return 0;}
    if kind==1 {motion=0;}
    if motion {store64(motion+32,0);}
    let cols=load64(b+48);let i=first;
    if !first {
        bytes_fill(load64(b+192),0,count*32);
        bytes_fill(load64(b+200),0,count*384);
        bytes_fill(load64(b+208),2,count*16);
    }
    if load64(b+3880) {
        if !avc_cab_init(b,kind,load64(b+4040),load64(b+224)) {return 0;}
        let done=0;
        while i<count && !done {
            let a=(i%cols)!=0 && i>first;let d=i-cols>=first;
            let t=avc_cab_type(b,kind,load64(b+192)+32*i,a,d,cols);
            if avc_error(b) || !avc_mb(b,i,kind,t,motion) {return 0;}
            i=i+1;done=avc_cab_end(b);
            if avc_error(b) {return 0;}
        }
        // Only alignment bits may follow the terminating interval.
        if !done || load64(b+8)<=(load64(b+16)&-8) {return 0;}
    }else {
        while i<count && load64(b+8)<load64(b+16) {
            let skip=0;
            if kind!=1 {
                skip=avc_ue(b);
                if avc_error(b) || skip>count-i {return 0;}
                let end=i+skip;
                while i<end {
                    if !avc_mb(b,i,kind,-1,motion) {return 0;}
                    i=i+1;
                }
            }
            if !skip || (i<count && load64(b+8)<load64(b+16)) {
                let t=avc_ue(b);
                if kind==1 {t=t+23;}
                else if kind==2 && t>=5 {t=t+18;}
                if t>48 || avc_error(b) || !avc_mb(b,i,kind,t,motion) {return 0;}
                i=i+1;
            }
        }
        if i==first || avc_error(b) || load64(b+8)!=load64(b+16) {return 0;}
    }
    if motion {
        let n=1+(i-first-1)%load64(motion+24);
        if !avc_predict_batch(b,motion,i-n,i) {return 0;}
    }
    if load64(b+232)!=1 {
        if filter {
            if !ffi_call(filter,ctx,b,first,i,nal,0) {return 0;}
        }else {avc_filter_slice(b,first,i);}
    }
    return i;
}
fn avc_crop(dst,src,stride,w,h) {
    while h {
        bytes_copy(dst,src,w);dst=dst+w;src=src+stride;h=h-1;
    }
    return dst;
}
// avc3 samples may repeat the configured parameter sets before the first
// slice. A change of configuration would invalidate the decoded pictures.
fn avc_repeat_config(b,p,n,kind) {
    let q=b+16384+6;
    if kind==8 {q=q+vid_u16(q)+3;}
    return n==vid_u16(q) && bytes_common_prefix(q+2,p,n)==n;
}
fn avc_picture(b,packet,n,tmp,filter,ctx,motion) {
    let size=load64(b+144);let at=0;let nal=0;
    let count=load64(b+48)*load64(b+56);let next=0;
    while at<n {
        if n-at<size {return 0;}
        let k=0;let bytes=0;
        while k<size {bytes=(bytes<<8)|load8(packet+at);at=at+1;k=k+1;}
        if bytes<1 || bytes>n-at {return 0;}
        let h=load8(packet+at);let t=h&31;if h&128 {return 0;}
        if t==1 || t==5 {
            if bytes<2 || next>=count || (t==5 && !(h&96)) {return 0;}
            if nal && ((nal&31)!=t || !(nal&96)!=!(h&96)) {return 0;}
            if !avc_rbsp(b,tmp,packet+at+1,bytes-1) {return 0;}
            next=avc_slice(b,h,next,count,filter,ctx,motion);if !next {return 0;}
            nal=h;
        }else if t==7 || t==8 {
            if next || !avc_repeat_config(b,packet+at,bytes,t) {return 0;}
        }else if t!=6 && t!=9 && t!=10 && t!=11 && t!=12 {return 0;}
        at=at+bytes;
    }
    if next!=count {return 0;}
    return nal;
}
fn avc_decode(b,packet,n) {
    return avc_decode_into(b,packet,n,0,0,0);
}
// Optional synchronous filter(ctx,b,first,end,nal,0) runs before the
// picture enters the reference set. The destination can be mapped memory.
fn avc_decode_into(b,packet,n,out,filter,ctx) {
    return avc_decode_with(b,packet,n,out,filter,ctx,0);
}
fn avc_decode_with(b,packet,n,out,filter,ctx,motion) {
    let frame=avc_decode_coded(b,packet,n,filter,ctx,motion);
    if !frame {return 0;}
    return avc_output_into(b,frame,out);
}
// A renderer can sample the coded planes, including the conformance
// window, without first producing a cropped copy for a CPU consumer.
fn avc_decode_coded(b,packet,n,filter,ctx,motion) {
    if b<=0 || packet<=0 || n<=0 || n>67108864 {return 0;}
    if motion && (motion<0 || !load64(motion) || load64(motion+80)!=load64(b+48) ||
       load64(motion+88)!=load64(b+56) || load64(motion+96)!=load64(b+3712)) {return 0;}
    let tmp=alloc(n);if tmp<=0 {return 0;}
    let slot=load64(b+176);
    // The selected slot is free. Even CPU-only reads can replace a
    // previously mirrored reference. A GPU filter may repopulate its tag.
    store64(avc_copy_tag(b,load64(load64(b+168)+16)-1),0);
    if motion {store64(b+176,load64(motion+16));}
    let nal=avc_picture(b,packet,n,tmp,filter,ctx,motion);
    let frame=load64(b+176);store64(b+176,slot);
    syscall(11,tmp,n,0,0,0,0);if !nal {return 0;}
    let stride=load64(b+48)*16;let pixels=stride*load64(b+56)*16;
    if motion && (nal&96) {bytes_copy(slot,frame,pixels*3/2);}
    avc_finish_picture(b,nal);return frame;
}
fn avc_output_into(b,frame,out) {
    let stride=load64(b+48)*16;let pixels=stride*load64(b+56)*16;
    let x=load64(b+64);let y=load64(b+72);let w=load64(b+32);let h=load64(b+40);
    if !out {out=load64(b+184);}
    let dst=avc_crop(out,frame+y*stride+x,stride,w,h);
    let u=frame+pixels+(y/2)*(stride/2)+x/2;
    dst=avc_crop(dst,u,stride/2,w/2,h/2);
    avc_crop(dst,u+pixels/4,stride/2,w/2,h/2);
    return out;
}
