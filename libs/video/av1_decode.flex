// Native AV1 Main 8-bit 4:2:0. See av1-decoding.md for supported tools.
// Pass the av1C payload to video_av1_decoder_open, then one MP4 sample
// per call. video_av1_decode returns a borrowed packed Y, U, V picture.
// Zero indicates malformed, unsupported, or missing-reference input.
import "av1_tables.flex";
import "av1_dec_state.flex";
import "av1_dec_bits.flex";
import "av1_dec_config.flex";
import "av1_dec_header.flex";
import "av1_dec_range.flex";
import "av1_dec_segment.flex";
import "av1_dec_transform.flex";
import "av1_dec_residual.flex";
import "av1_dec_intra.flex";
import "av1_dec_palette.flex";
import "av1_dec_direction.flex";
import "av1_dec_inter.flex";
import "av1_dec_temporal.flex";
import "av1_dec_motion.flex";
import "av1_dec_blend.flex";
import "av1_dec_compound.flex";
import "av1_dec_warp.flex";
import "av1_dec_block.flex";
import "av1_dec_filter.flex";
import "av1_dec_cdef.flex";
import "av1_dec_restore.flex";

fn video_av1_decoder_close(d) {
    if d>0 {
        if load64(d+144) {syscall(11,load64(d+144),load64(d+152),0,0,0,0);}
        if load64(d+216) {syscall(11,load64(d+216),load64(d+224),0,0,0,0);}
        if load64(d+376) {syscall(11,load64(d+376),8*av1d_extra_size(d),0,0,0,0);}
        if load64(d+3848) {syscall(11,load64(d+3848),av1d_maps_size(d),0,0,0,0);}
        syscall(11,d,AV1D_STATE_BYTES,0,0,0,0);
    }
    return 0;
}
fn video_av1_decoder_open(config,n,w,h) {
    if config<=0 || n<6 || n>1048576 || w<=0 || h<=0 || w>16384 || h>16384 ||
       ((w|h)&1) || w*h>16777216 {return 0;}
    let d=alloc(AV1D_STATE_BYTES);if d<=0 {return 0;}
    let p=alloc(n);if p<=0 {return video_av1_decoder_close(d);}
    bytes_copy(p,config,n);store64(d+128,w);store64(d+136,h);store64(d+144,p);store64(d+152,n);
    if !av1d_record(d,p,n) {return video_av1_decoder_close(d);}
    let sb=av1d_sb(d);let stride=(w+sb-1)&(-sb);let height=(h+sb-1)&(-sb);
    let size=stride*height;
    // The common case needs eight references and one unpublished
    // picture. The caller's output never aliases a reference.
    let bytes=10*(size*3/2)+size;
    store64(d+176,(w+7)&(-8));store64(d+184,(h+7)&(-8));
    if load8(d+265) {
        store64(d+344,av1d_cols(d)*av1d_rows(d)/8);
        bytes=bytes+10*load64(d+344);
    }
    if load8(d+270) {
        store64(d+360,8*av1d_lr_count(w,6)*av1d_lr_count(h,6));
        bytes=bytes+3*load64(d+360);
    }
    bytes=bytes+size/4;
    if bytes>536870912 {return video_av1_decoder_close(d);}
    let arena=alloc(bytes);if arena<=0 {return video_av1_decoder_close(d);}
    store64(d+336,arena+16*size);
    store64(d+352,load64(d+336)+10*load64(d+344));
    store64(d+368,arena+bytes-size/4);
    store64(d+192,stride);store64(d+200,height);store64(d+208,size);
    store64(d+216,arena);store64(d+224,bytes);
    store64(d+240,arena+9*(size*3/2));store64(d+232,load64(d+240)+size);
    store64(d+328,-1);
    av1d_scans(d);av1d_motion_init(d);
    if !load8(d+275) {av1d_warp_init(d);}
    return d;
}

fn av1d_live(d) {
    let used=0;let i=0;
    while i<8 {used=used|(1<<av1d_ref(d,i));i=i+1;}
    return used;
}
fn av1d_begin(d,original) {
    // At most eight slots are live on entry, eight in the working
    // map, and one under construction, regardless of the hidden count.
    let used=original|av1d_live(d);
    let slot=1;while used&(1<<slot) {slot=slot+1;}
    if slot>9 && !load64(d+376) {
        let n=8*av1d_extra_size(d);
        if n+load64(d+224)+(load64(d+3848)!=0)*av1d_maps_size(d)>536870912 {return 0;}
        let extra=alloc(n);if extra<=0 {return 0;}
        store64(d+376,extra);
    }
    store64(d+320,slot);store64(d+248,av1d_pic(d,slot));
    bytes_fill(load64(d+240),0,load64(d+208));
    if load8(d+529) {av1d_project_field(d);}
    return av1d_maps_begin(d,slot) && av1d_models(d,slot);
}
fn av1d_tile(d,id,p,n) {
    let columns=load64(d+608);let col=id%columns;let row=id/columns;
    let x0=load64(d+1024+col*8);let x1=load64(d+1032+col*8);
    let y0=load64(d+1552+row*8);let y1=load64(d+1560+row*8);
    store64(d+656,x0);store64(d+664,y0);store64(d+672,x1);store64(d+680,y1);
    if !av1d_range_init(d,p,n) {return 0;}
    bytes_copy(av1d_cdf(d),load64(d+688),AV1D_MODEL_END);
    store64(d+752,load64(d+560));bytes_fill(d+4012,0,4);
    av1d_quant_scales(d,load64(d+560));
    if load8(d+984) {av1d_lr_reset(d);}
    let sb=av1d_sb(d);let c=0;
    while c<3 {
        bytes_fill(av1d_above_ctx(d,c,x0>>(c!=0)),0,(x1-x0+sb)>>(2+(c!=0)));
        c=c+1;
    }
    let y=y0;
    while y<y1 {
        c=0;while c<3 {
            bytes_fill(av1d_left_ctx(d,c,y>>(c!=0)),0,sb>>(2+(c!=0)));c=c+1;
        }
        let x=x0;
        while x<x1 {
            if load8(d+984) && !av1d_lr_read(d,x,y) {return 0;}
            if !av1d_partition(d,x,y,sb) {return 0;}
            x=x+sb;
        }
        y=y+sb;
    }
    if !av1d_range_end(d) {return 0;}
    if !load8(d+520) && id==load64(d+640) {
        bytes_copy(load64(d+696),av1d_cdf(d),AV1D_MODEL_END);
        av1d_reset_counts(load64(d+696));
    }
    return 1;
}
// A hardware decoder consumes the same bounded tile spans as av1d_tile.
// Each span borrows its bytes from the current input sample.
fn av1d_group(d,frame,backend) {
    let tiles=load64(d+608)*load64(d+616);let first=0;let last=tiles-1;
    if tiles>1 && av1d_bit(d) {
        if frame {return 0;}
        first=av1d_bits(d,load64(d+624));last=av1d_bits(d,load64(d+624));
    }
    if first!=load64(d+648) || first>last || last>=tiles || !av1d_aligned(d) {return 0;}
    let p=load64(d)+(load64(d+8)>>3);let end=load64(d)+load64(d+40);
    let id=first;let bytes=load64(d+632);
    while id<=last {
        let n=end-p;
        if id<last {
            if n<=bytes {return 0;}
            let i=0;n=0;
            while i<bytes {n=n|(load8(p+i)<<(8*i));i=i+1;}
            n=n+1;p=p+bytes;if n>end-p {return 0;}
        }
        if n<=0 {return 0;}
        if backend {
            let span=backend+16+16*id;store64(span,p);store64(span+8,n);
        }else if !av1d_tile(d,id,p,n) {return 0;}
        p=p+n;id=id+1;
    }
    store64(d+648,id);return 1;
}
fn av1d_pack(d) {
    let out=load64(d+232);let dst=out;let c=0;
    while c<3 {
        let w=av1d_width(d)>>(c!=0);let h=av1d_height(d)>>(c!=0);
        let stride=av1d_stride(d,c);let src=av1d_dst(d,c,0,0);
        if w==stride {bytes_copy(dst,src,w*h);dst=dst+w*h;}
        else {
            let y=0;
            while y<h {bytes_copy(dst,src,w);dst=dst+w;src=src+stride;y=y+1;}
        }
        c=c+1;
    }
    return out;
}
fn av1d_refresh(d,slot,mask) {
    let i=0;
    while i<8 {
        if mask&(1<<i) {
            store64(d+384+8*i,slot);store64(d+448+8*i,load8(d+519));
        }
        i=i+1;
    }
    return 1;
}
// Make a reconstructed picture and its header snapshots visible to
// later frames. A device maintains its own CDFs and motion fields.
fn av1d_finish(d,backend) {
    if !backend {av1d_deblock(d);av1d_cdef(d);}
    store64(d+304,load64(d+312)+1);
    let mask=load8(d+527);let slot=load64(d+320);
    if !backend && mask && load8(d+520) {bytes_copy(load64(d+696),load64(d+688),AV1D_MODEL_END);}
    if mask {
        let info=av1d_saved_info(d,slot);
        store8(info,load8(d+512));store8(info+1,0);store8(info+2,load8(d+534));
        store64(info+8,load64(d+312));
        if !backend && load8(d+265) {av1d_save_field(d,slot);}
        bytes_copy(av1d_saved_global(d,slot),av1d_global(d,0),AV1D_GLOBAL_BYTES);
        bytes_copy(av1d_filter_snapshot(d,slot),d+920,10);
        av1d_save_segments(d,slot);
    }
    if !backend && load8(d+984) {av1d_restore(d);}
    return av1d_refresh(d,slot,mask);
}
// Optional device backend holds a submit callback, context and 512 pairs
// of tile pointers and lengths. It returns a physical slot in 1..9 for
// each coded frame. Only the displayed slot leaves this temporal unit.
fn av1d_unit(d,p,n,original,backend) {
    let end=p+n;let started=0;let pending=0;let shown=0;let sequence=0;let delimiter=0;
    while p<end {
        p=av1d_obu(d,p,end,0);if !p {return 0;}
        let kind=load64(d+32);let len=load64(d+40);
        if kind==1 {
            if sequence || started || len!=load64(d+168) ||
               bytes_common_prefix(load64(d),load64(d+160),len)!=len {return 0;}
            sequence=1;
        }else if kind==2 {
            if delimiter || sequence || started || len {return 0;}
            delimiter=1;
        }else if kind==3 || kind==6 {
            if pending || shown || !av1d_header(d) {return 0;}
            started=1;
            if kind==3 && !av1d_trailing(d) {return 0;}
            if load8(d+535) {shown=1;}
            else {
                if !backend && !av1d_begin(d,original) {return 0;}
                pending=1;
                if kind==6 && (!av1d_aligned(d) || !av1d_group(d,1,backend)) {return 0;}
            }
        }else if kind==4 {
            if !pending || !av1d_group(d,0,backend) {return 0;}
        }else if !av1d_opaque(d,kind) {return 0;}
        if pending && load64(d+648)==load64(d+608)*load64(d+616) {
            if backend {
                let slot=ffi_call(load64(backend),load64(backend+8),d,backend+16,0,0,0);
                if slot<1 || slot>9 {return 0;}
                store64(d+320,slot);
            }
            pending=0;shown=load8(d+533);av1d_finish(d,backend);
        }
    }
    if !shown {return 0;}
    let slot=load8(d+535);
    if slot {
        if !backend {store64(d+248,av1d_pic(d,slot));}
        // A hidden key may be shown exactly once, even when several
        // indexes name it. Only consume that right after full validation.
        if !load8(d+512) {
            store64(d+304,av1d_frame_id(d,slot)+1);
            store8(av1d_saved_info(d,slot)+2,0);av1d_refresh(d,slot,255);
        }
    }
    if backend {if slot {return slot;}return load64(d+320);}
    return av1d_pack(d);
}
fn video_av1_decode(d,p,n) {
    if d<=0 || p<=0 || n<=0 || n>67108864 {return 0;}
    let previous=load64(d+304);bytes_copy(d+768,d+384,128);
    let out=av1d_unit(d,p,n,av1d_live(d),0);
    if !out {bytes_copy(d+384,d+768,128);store64(d+304,previous);}
    return out;
}
