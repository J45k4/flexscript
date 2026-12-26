// AV1 Main profile decoder. Sizes and coordinates are in pixels unless
// otherwise stated. The only shared data are the immutable AV1 tables.
import "common.flex";

// Decoder state, byte offsets
//    0..31    bit reader, bit position, limit, sticky error
//   32..47    OBU type, payload length
//   48..127   tile range decoder
//  128..175   visible size, av1C copy and length, sequence payload and length
//  176..207   dimensions rounded to 8, superblock-aligned size
//  208..255   padded luma samples, arena and bytes, packed output, MI map, dst
//  256..287   sequence flags, see av1d_sequence
//  288..303   sequence dimension bit widths
//  304..319   last coded frame ID + 1 (zero before first key), current ID
//  320..335   candidate DPB slot, default CDF index
//  336..351   optional temporal motion fields and bytes per field
//  352..367   optional loop restoration grid and capacity per plane
//  368..375   second motion vectors for compound blocks
//  376..383   optional overflow slots for multi-frame temporal units
//  384..511   DPB slots (1..17, 0 = empty) and order hints by reference index
//  512..543   frame flags, see av1d_header
//  544..559   reference map and sign bias indexed by LAST..ALTREF (1..7)
//  560..607   base qindex, Y DC, U DC/AC and V DC/AC deltas
//  608..647   tile columns, rows, id bits, size bytes, CDF update tile
//  648..687   next tile, tile boundaries x0, y0, x1, y1
//  688..767   initial, final CDF, quantizer scales and decoding controls
//  768..895   reference map and order hints at sample entry
//  896..911   permanent zero (no neighbour)
//  912..1007  deblocking, CDEF and loop restoration parameters
// 1024..2079  tile column and row starts (65 words each)
// 2080..3199  current block, motion search, warp and restoration predictors
// 3200..3839  global motion models and shear parameters, indexed by reference
// 3840..4015  segmentation and per-superblock loop filter deltas
// 4016..4023  device DPB identity (comparison only, zero for CPU pictures)
// 4024..4031  segmentation feature masks, one per segment
// 4096..8191  coefficient magnitudes with zero border
// 8192..40959 signed dequantized coefficients / residuals
// 40960..65535 inverse transform and prediction scratch
// 65536..131071 coefficient contexts, one byte per 4 samples per axis
// 131072..262143 scans, transform tables, interpolation taps, CDEF, palettes
// 262144..1343487 active, default and reference CDFs (including shared tables)
// 1343488..1490943 palettes above and to the left, per 4 luma samples
// 1490944..1769471 two 128x128 compound predictions and a luma blending mask
global AV1D_CDF_BYTES=98304;
global AV1D_GLOBAL_BYTES=640;
global AV1D_STATE_BYTES=1769472;

fn av1d_error(d) {return load64(d+24);}
fn av1d_fail(d) {store64(d+24,1);return 0;}
fn av1d_max(a,b) {if a>b {return a;}return b;}
fn av1d_clip(v,lo,hi) {if v<lo {return lo;}if v>hi {return hi;}return v;}
fn av1d_sat(v) {return av1d_clip(v,0,255);}
fn av1d_width(d) {return load64(d+128);}
fn av1d_height(d) {return load64(d+136);}
fn av1d_cols(d) {return load64(d+176);}
fn av1d_rows(d) {return load64(d+184);}
fn av1d_stride(d,c) {return load64(d+192)>>(c!=0);}
fn av1d_sb(d) {return load8(d+257);}
fn video_av1_full_range(d) {return load8(d+272);}
fn video_av1_matrix(d) {return load8(d+273);}
fn video_av1_primaries(d) {return load8(d+277);}
fn video_av1_transfer(d) {return load8(d+278);}
// KEY and INTRA_ONLY are intra. INTER and SWITCH use inter prediction.
fn av1d_intra(d) {return !(load8(d+512)&1);}
fn av1d_lossless(d) {return load8(d+521);}
fn av1d_intrabc(d) {return load8(d+539);}
fn av1d_no_filters(d) {return av1d_lossless(d) || av1d_intrabc(d);}
fn av1d_x0(d) {return load64(d+656);}
fn av1d_y0(d) {return load64(d+664);}
fn av1d_x1(d) {return load64(d+672);}
fn av1d_y1(d) {return load64(d+680);}
fn av1d_cdf(d) {return d+262144;}
// Slots 1..9 are sufficient for a single-frame sample. Extra slots
// keep every input reference intact while hidden frames refresh the map.
fn av1d_extra_size(d) {return AV1D_CDF_BYTES+load64(d+344)+load64(d+208)*3/2;}
fn av1d_model(d,slot) {
    if slot>9 {return load64(d+376)+(slot-10)*av1d_extra_size(d);}
    return av1d_cdf(d)+(slot+1)*AV1D_CDF_BYTES;
}
fn av1d_global(d,ref) {return d+3200+80*ref;}
fn av1d_saved_global(d,slot) {return av1d_model(d,slot)+AV1D_CDF_BYTES-AV1D_GLOBAL_BYTES;}
fn av1d_saved_info(d,slot) {return av1d_saved_global(d,slot)-32;}
fn av1d_frame_id(d,slot) {return load64(av1d_saved_info(d,slot)+8);}
fn av1d_ref(d,i) {return load64(d+384+i*8);}
fn av1d_slot(d,n) {return av1d_ref(d,load8(d+544+n));}
fn av1d_pic(d,slot) {
    if slot>9 {return av1d_model(d,slot)+AV1D_CDF_BYTES+load64(d+344);}
    return load64(d+216)+(slot-1)*(load64(d+208)*3/2);
}
fn av1d_sample(d,p,c,x,y) {
    if c {let len=load64(d+208);p=p+len+(c-1)*(len>>2);}
    return p+y*av1d_stride(d,c)+x;
}
fn av1d_dst(d,c,x,y) {return av1d_sample(d,load64(d+248),c,x,y);}

// Sixteen bytes per 4x4 luma region. Block width and height, skip, luma
// mode, reference (0 = intra), inter mode, transform width, height, type,
// interpolation filters and motion vector. The map is padded to full SBs.
fn av1d_mi(d,x,y) {return load64(d+240)+(y>>2)*load64(d+192)*4+(x>>2)*16;}
fn av1d_above(d,x,y) {if y<=av1d_y0(d) {return d+896;}return av1d_mi(d,x,y-1);}
fn av1d_left(d,x,y) {if x<=av1d_x0(d) {return d+896;}return av1d_mi(d,x-1,y);}
fn av1d_above_ctx(d,c,x) {return d+65536+8192*c+(x>>2);}
fn av1d_left_ctx(d,c,y) {return d+90112+8192*c+(y>>2);}
