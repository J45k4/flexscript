// Device equivalents of the decoder's aligned sample and motion accesses.
import "../../../lib/gpu.flex";
import "../hevc_filter_math.flex";

fn bytes_load32(p) {return gpu_load_u32(p);}
fn hevc_get16(p) {return gpu_load_u16(p);}
fn hevc_put16(p,v) {store8(p,v);store8(p+1,v>>8);return v;}
fn hevc_clip(v,lo,hi) {if v<lo {return lo;}if v>hi {return hi;}return v;}
fn hevc_sar(v,n) {return v>>n;}
