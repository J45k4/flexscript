// H.265 Main and Main 10, 4:2:0. All state belongs to one decoder.
// Internal picture buffers keep unsigned little-endian 16-bit samples at
// coded dimensions. Cropping and packing to 8 bits happen only on output.
import "common.flex";

// Decoder word layout, byte offsets
//   0..31  RBSP data, bit position, limit, sticky error
//  32..47  display width, height
//  48..239 SPS: coded w/h, bit depth, log2 CTB/min CB/min TB/max TB,
//          max transform depths inter/intra, AMP, SAO, temporal MVP,
//          strong smoothing, POC bits, DPB size, max reorder, SPS id,
//          RPS count, crop x/y, range, matrix, max sublayer, VPS id
// 240..263 NAL length bytes, owned configuration, size
// 264..471 PPS: id, output flag present, extra bits, hide sign, cabac init,
//          L0/L1 counts, QP, constrained intra, transform skip, delta QP
//          group log2 (0 disabled), Cb/Cr offsets, slice offsets present,
//          weighted P/B, bypass, WPP, loop across slices, deblock override,
//          deblock enabled, beta, tc, list mods, merge log2, header extension
// 480..551 picture arena, size, current DPB entry, 4x4 map, SAO records,
//          output/filter workspace, luma samples, CTB columns and rows
// 552..567 last temporal-id-0 reference POC, have previous picture
// 568..743 slice: POC, type, QP, Cb/Cr offset sums, L0/L1 counts, temporal
//          MVP, collocated list/index, zero MVD L1, max merge, weighted,
//          weight denominators Y/C, SAO Y/C, deblock, beta, tc, init type, RPS
// 752..767 quantization group: current QP, delta coded
// 768..815 VPS, SPS and PPS raw NAL address/length pairs
// 824..847 slice NAL payload length, unit type, temporal ID
// 848 deferred inter prediction during slice decoding
// 856..991 optional reference copy tags, one per DPB slot
// 992 borrowed per-size inter transform queues, only during one decode
// 1000..1015 VUI colour primaries and transfer characteristics
// 1016 optional HDR preview LUT owned by the movie reader
// 1024..1567 DPB slots (17 x 32), 1600..1855 temporary RPS lists
// 2048..4095 weighted reference lists, 4096..8191 CABAC
// 8192..25871 short term reference sets, 26624..34815 WPP substream sizes
// 34816..40959 intra workspace, then residual and inter workspaces
global HEVC_STATE_BYTES=237568;

fn hevc_get16(p) {return load8(p)|(load8(p+1)<<8);}
fn hevc_put16(p,v) {store8(p,v);store8(p+1,v>>8);return v;}
fn hevc_clip(v,lo,hi) {if v<lo {return lo;}if v>hi {return hi;}return v;}
fn hevc_sar(v,n) {return v>>n;}
fn hevc_fail(b) {store64(b+24,1);return 0;}
fn hevc_error(b) {return load64(b+24);}
fn hevc_width(b) {return load64(b+48);}
fn hevc_height(b) {return load64(b+56);}
fn hevc_depth(b) {return load64(b+64);}
fn hevc_ctb_log(b) {return load64(b+72);}
fn hevc_max_reorder(b) {return load64(b+168);}
fn hevc_full_range(b) {return load64(b+208);}
fn hevc_matrix(b) {return load64(b+216);}
fn hevc_is_hdr10(b) {
    return hevc_depth(b)==10 && !hevc_full_range(b) && hevc_matrix(b)==9 &&
           load64(b+1000)==9 && load64(b+1008)==16;
}
fn hevc_hide_sign(b) {return load64(b+288);}
fn hevc_skip_enabled(b) {return load64(b+336);}
fn hevc_pps_offset(b,c) {return load64(b+344+8*c);}
fn hevc_merge_log(b) {return load64(b+456);}
fn hevc_poc(b) {return load64(b+568);}
fn hevc_slice_type(b) {return load64(b+576);}
fn hevc_refs(b,list) {return load64(b+608+8*list);}
fn hevc_temporal(b) {return load64(b+624);}
fn hevc_col_list(b) {return load64(b+632);}
fn hevc_col_index(b) {return load64(b+640);}
fn hevc_l1_zero(b) {return load64(b+648);}
fn hevc_max_merge(b) {return load64(b+656);}
fn hevc_weighted(b) {return load64(b+664);}
fn hevc_denom(b,c) {return load64(b+672+8*(c!=0));}
fn hevc_sao_luma(b) {return load64(b+688);}
fn hevc_sao_chroma(b) {return load64(b+696);}
fn hevc_deblock(b) {return load64(b+704);}
fn hevc_beta(b) {return load64(b+712);}
fn hevc_tc(b) {return load64(b+720);}
fn hevc_cabac_mem(b) {return b+4096;}
fn hevc_res_scratch(b) {return b+40960;}
fn hevc_inter_scratch(b) {return b+106496;}
fn hevc_deferred(b) {return load64(b+848);}
fn hevc_transforms(b) {return load64(b+992);}
fn hevc_copy_tag(b,slot) {return b+856+((slot-b-1024)>>2);}
fn hevc_filter_scratch(b) {return load64(b+520);}
fn hevc_sao_mem(b,x,y) {
    let k=hevc_ctb_log(b);
    return load64(b+512)+256*((y>>k)*load64(b+536)+(x>>k));
}
fn hevc_chroma_qp(qp) {
    // H.265 table 8-10.
    if qp<30 {return qp;}
    if qp>43 {return qp-6;}
    if qp<34 {return qp-1;}
    return 33+((qp-34)>>1);
}
fn hevc_stride(b,c) {return hevc_width(b)>>(c!=0);}
fn hevc_sample(b,pic,c,x,y) {
    let samples=load64(b+528);
    if c {pic=pic+2*samples+(c-1)*(samples/2);}
    return pic+2*(y*hevc_stride(b,c)+x);
}
fn hevc_dst(b,c,x,y) {return hevc_sample(b,load64(load64(b+496)),c,x,y);}
// Each reference holds a pointer to a DPB entry followed by three pairs
// of explicit weights and scaled offsets. Indices are local to the slice.
fn hevc_ref(b,list,idx) {return b+2048+64*(list*16+idx);}
fn hevc_weight(b,list,idx,c) {return load64(hevc_ref(b,list,idx)+8+16*c);}
fn hevc_offset(b,list,idx,c) {return load64(hevc_ref(b,list,idx)+16+16*c);}
fn hevc_ref_poc(b,list,idx) {return load64(load64(hevc_ref(b,list,idx))+8);}
fn hevc_ref_dst(b,list,idx,c,x,y) {
    return hevc_sample(b,load64(load64(hevc_ref(b,list,idx))),c,x,y);
}
// A motion record stores POC (signed 32, 0x7fffffff absent), mvx and
// mvy (signed 16) for each list. Keep it with the reference for TMVP.
fn hevc_motion(b,pic,x,y) {
    if x<0 || y<0 || x>=hevc_width(b) || y>=hevc_height(b) {return 0;}
    return pic+3*load64(b+528)+(y>>2)*hevc_width(b)*4+(x>>2)*16;
}
fn hevc_mv(b,x,y) {return hevc_motion(b,load64(load64(b+496)),x,y);}
fn hevc_ref_mv(b,list,idx,x,y) {
    return hevc_motion(b,load64(load64(hevc_ref(b,list,idx))),x,y);
}
// Per 4x4: coding depth, skip, flags, QpY+12, intra mode, availability,
// ref_idx_l0+1 and ref_idx_l1+1 (zero for unused lists).
// Inter blocks reuse the mode byte at a transform root for pending
// log2(size)-1 fields, Y in bits 0..2, Cb in 3..4, Cr in 5..6.
// Availability 1 = decoded. During deferred inter prediction, 2 marks a
// decoded inter block already reconstructed for an intra neighbour.
// Flags 1/2 = left/top PU edge, 4/8 = left/top TU edge,
// 16 = intra, 32 = nonzero luma TU, 64 = transquant bypass.
fn hevc_meta(b,x,y) {
    if x<0 || y<0 || x>=hevc_width(b) || y>=hevc_height(b) {return 0;}
    return load64(b+504)+(y>>2)*hevc_width(b)*2+(x>>2)*8;
}
