// Default sun cascade profiles, all distances in millimetres.
// Quality: 0 off, 1 low, 2 high. Profile: 0 desktop, 1 XR/standalone headset.
fn sp_default_quality(xr) {if xr {return 1;}return 2;}
// Texels per cascade side. Cascades sit side by side in one depth atlas.
fn sp_resolution(quality,xr) {if quality==2 {if xr {return 1536;}return 2048;}return 1024;}
fn sp_cascades(xr) {if xr {return 1;}return 3;}
// Far edge of each cascade's view slice in mm (the first starts at the near
// plane). The last edge is also where shadows have faded out completely.
fn sp_split(xr,index) {if xr {return 24000;}if index==0 {return 25000;}if index==1 {return 120000;}return 600000;}
// Comparison taps per lookup: 1 = hardware 2x2 PCF, 4 = rotated 4x4 footprint.
fn sp_taps(quality) {if quality==2 {return 4;}return 1;}
// Casters up to this far toward the sun (mm) beyond a cascade still render.
fn sp_caster_reach() {return 1500000;}
// Normal offset and constant compare bias, thousandths of a texel; slope
// scaled raster bias (polygon offset factor / depthBiasSlopeScale) in thousandths.
fn sp_normal_offset() {return 1500;}
fn sp_depth_bias() {return 600;}
fn sp_slope_bias() {return 2000;}
// No shadow pass while the sun is below this elevation at the viewer
// (sine, millionths; the shader's own fade reaches zero here) or above this
// altitude (mm), where every receiver lies beyond the last cascade.
fn sp_min_elevation() {return 20000;}
fn sp_max_altitude() {return 20000000;}
