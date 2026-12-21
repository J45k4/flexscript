// A relocatable OpenUSD layer for one animated model, a physical camera
// and fixed distant lights. The model stays in its own, reusable USD file.
import "output.flex";
import "../cinema/camera.flex";
import "../../lib/f64-math.flex";

// Header, up to 16 lights (152 bytes each), then 288 bytes per sample:
// object and camera matrices, focal/sensor height, focus, f-number, cut.
global AE_SHOT_HEADER=2496;
global AE_SHOT_STRIDE=288;
fn asset_shot_create(capacity,fps,width,height,shutter) {
    if capacity<1 || capacity>65535 || fps<1 || fps>1000 ||
        width<1 || width>65536 || height<1 || height>65536 ||
        shutter<0 || shutter>360000 {return 0;}
    let s=alloc(AE_SHOT_HEADER+AE_SHOT_STRIDE*capacity);if s<=0 {return 0;}
    ax_xyz(s,capacity,fps,width);store64(s+24,height);store64(s+32,shutter);return s;
}
fn asset_shot_drop(s) {
    if !s {return 0;}return ax_drop(s,AE_SHOT_HEADER+AE_SHOT_STRIDE*load64(s));
}
// Model matrices use the same Q16 column layout as asset_transform. In
// USD the same memory order describes a row-vector transform. A camera
// looks along local -Z, so negate the renderer's forward axis.
fn ae_shot_camera(m,cam) {
    let i=0;
    while i<24 {
        store64(m+i,load64(cam+24+i));store64(m+32+i,load64(cam+48+i));
        store64(m+64+i,-load64(cam+72+i));store64(m+96+i,load64(cam+i));i=i+8;
    }
    store64(m+24,0);store64(m+56,0);store64(m+88,0);store64(m+120,65536);return m;
}
fn asset_shot_frame(s,m,cam,fstop,cut) {
    if !s || !m || !cam || load64(s+40)>=load64(s) || fstop<0 || fstop>256*65536 ||
        load64(m+24) || load64(m+56) || load64(m+88) || load64(m+120)!=65536 ||
        load64(cam+96)<=0 || load64(cam+104)<=0 {return 0;}
    let i=0;
    while i<128 {
        if !ax_coord(load64(m+i)) || (i<120 && !ax_coord(load64(cam+i))) {return 0;}
        i=i+8;
    }
    let p=s+AE_SHOT_HEADER+load64(s+40)*AE_SHOT_STRIDE;
    ax_copy(p,m,128);ae_shot_camera(p+128,cam);
    ax_xyz(p+256,load64(cam+96),load64(cam+104),fstop);store64(p+280,cut);
    store64(s+40,load64(s+40)+1);return 1;
}
// Accept the value returned by scene_sun. Radius is sin(half angle) in
// Q16. USD uses the full angular diameter in degrees.
fn asset_shot_sun(s,light) {
    if !s || !light || load64(light) || load64(s+48)>=16 || load64(light+40)<0 {return 0;}
    let radius=load64(light+48);if radius<0 || radius>65536 {return 0;}
    let p=s+64+load64(s+48)*152;
    let cam=cine_camera();if !cam {return 0;}
    let ok=cine_look(cam,0,0,0,-load64(light+8),-load64(light+16),-load64(light+24),0,24000,65536,0);
    if ok {ae_shot_camera(p,cam);}cine_camera_free(cam);if !ok {return 0;}
    let theta=f64_atan2(f64_from_i64(radius),f64_sqrt(f64_from_i64(4294967296-radius*radius)));
    let diameter=f64_to_i64_nearest(f64_div(f64_mul(theta,f64_from_i64(360000000)),0x400921fb54442d18));
    ax_xyz(p+128,load64(light+32),load64(light+40),diameter);
    store64(s+48,load64(s+48)+1);return 1;
}
fn ae_shot_value(w,p,offset) {
    let v=p+offset;
    if offset==256 {return ae_ratio(w,load64(v)*24,6553600);}
    if offset>256 {return ae_ratio(w,load64(v),65536);}
    ae_char(w,40);let row=0;
    while row<128 {
        if row {ae_text(w,", ");}
        ae_char(w,40);ae_list(w,v+row,4,65536,", ");ae_char(w,41);row=row+32;
    }
    return ae_char(w,41);
}
fn ae_shot_track(w,s,name,offset) {
    ae_text(w,"        ");ae_text(w,name);ae_text(w,".timeSamples = {\n");
    let i=0;let p=s+AE_SHOT_HEADER;
    while i<load64(s+40) {
        if i {ae_text(w,",\n");}
        // Hold both sides of a hard camera cut. Linear USD interpolation
        // otherwise flies between rigs during the two adjacent shutters.
        if i && offset && load64(p+280)!=load64(p+280-AE_SHOT_STRIDE) {
            ae_text(w,"            ");ae_ratio(w,i*1000000-500001,1000000);ae_text(w,": ");
            ae_shot_value(w,p-AE_SHOT_STRIDE,offset);ae_text(w,",\n            ");
            ae_ratio(w,i*2-1,2);ae_text(w,": ");ae_shot_value(w,p,offset);ae_text(w,",\n");
        }
        ae_text(w,"            ");ae_int(w,i);ae_text(w,": ");
        if !ae_shot_value(w,p,offset) {return 0;}p=p+AE_SHOT_STRIDE;i=i+1;
    }
    return ae_text(w,"\n        }\n");
}
fn ae_shot_layer(w,s,model) {
    let order="        uniform token[] xformOpOrder = [\"xformOp:transform\"]\n";
    ae_text(w,"#usda 1.0\n(\n    defaultPrim = \"Shot\"\n    metersPerUnit = 1\n    upAxis = \"Y\"\n");
    ae_text(w,"    startTimeCode = 0\n    endTimeCode = ");ae_int(w,load64(s+40)-1);
    ae_text(w,"\n    framesPerSecond = ");ae_int(w,load64(s+8));
    ae_text(w,"\n    timeCodesPerSecond = ");ae_int(w,load64(s+8));
    ae_text(w,"\n    renderSettingsPrimPath = \"/Render/Settings\"\n)\n\n");
    ae_text(w,"def Xform \"Shot\"\n{\n    def Xform \"Actor\" (\n        prepend references = @./");
    ae_text(w,model);ae_text(w,"@\n    )\n    {\n");ae_text(w,order);
    ae_shot_track(w,s,"matrix4d xformOp:transform",0);
    ae_text(w,"    }\n    def Camera \"Camera\"\n    {\n");ae_text(w,order);
    // A metre stage stores apertures and focal lengths in tenths of a
    // metre. Preserve the 24 mm vertical gate for every output aspect.
    ae_text(w,"        float verticalAperture = 0.24\n        float horizontalAperture = ");
    ae_ratio(w,24*load64(s+16),100*load64(s+24));
    ae_text(w,"\n        float2 clippingRange = (0.001, 100000)\n        double shutter:open = ");
    ae_ratio(w,-load64(s+32),720000);ae_text(w,"\n        double shutter:close = ");
    ae_ratio(w,load64(s+32),720000);ae_char(w,10);
    ae_shot_track(w,s,"matrix4d xformOp:transform",128);
    ae_shot_track(w,s,"float focalLength",256);
    ae_shot_track(w,s,"float focusDistance",264);ae_shot_track(w,s,"float fStop",272);
    ae_text(w,"    }\n");let i=0;
    while i<load64(s+48) {
        let l=s+64+i*152;let rgb=load64(l+128);
        ae_text(w,"    def DistantLight \"Sun_");ae_int(w,i+1);ae_text(w,"\"\n    {\n");ae_text(w,order);
        ae_text(w,"        matrix4d xformOp:transform = ");ae_shot_value(w,l,0);
        ae_text(w,"\n        color3f inputs:color = (");ae_ratio(w,rgb&65535,4096);ae_text(w,", ");
        ae_ratio(w,(rgb>>16)&65535,4096);ae_text(w,", ");ae_ratio(w,(rgb>>32)&65535,4096);
        ae_text(w,")\n        bool inputs:normalize = 1\n        float inputs:intensity = ");
        ae_ratio(w,load64(l+136),4096);
        ae_text(w,"\n        float inputs:angle = ");ae_ratio(w,load64(l+144),1000000);
        ae_text(w,"\n    }\n");i=i+1;
    }
    ae_text(w,"}\n\ndef Scope \"Render\"\n{\n    def RenderSettings \"Settings\"\n    {\n");
    ae_text(w,"        rel camera = </Shot/Camera>\n        uniform int2 resolution = (");
    ae_int(w,load64(s+16));ae_text(w,", ");ae_int(w,load64(s+24));return ae_text(w,")\n    }\n}\n");
}
// Reference only a distinct sibling with a simple filename. Never embed
// an absolute workstation path or a caller-provided USD expression.
fn asset_shot_reference(path,model) {
    if !ax_len(path) || !ax_len(model) || ax_same(path,model) {return 0;}
    let i=ax_len(path);while i && load8(path+i-1)!=47 {i=i-1;}
    let j=0;while j<i {if load8(path+j)!=load8(model+j) {return 0;}j=j+1;}
    let name=model+i;
    while load8(model+j) {
        let c=load8(model+j);let letter=(c|32)>=97 && (c|32)<=122;
        if !letter && !ax_digit(c) && c!=45 && c!=46 && c!=95 {return 0;}j=j+1;
    }
    if !ax_ext(name,".usda") && !ax_ext(name,".usd") && !ax_ext(name,".usdc") {return 0;}
    return name;
}
fn asset_write_shot_usda(s,path,model) {
    if !s || !load64(s+40) {return 0;}
    let name=asset_shot_reference(path,model);if !name {return 0;}
    let pool=ax_pool();if !pool {return 0;}
    let w=ae_open(pool,path);let ok=w && ae_close(w,ae_shot_layer(w,s,name));
    ax_release(pool);return ok;
}
