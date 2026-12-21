// Convert a native world-space PolyMesh cache to a single time-sampled
// OpenUSD mesh. A live asset supplies the material palette. Each channel is
// streamed separately, so only one geometry sample needs to fit in memory.
import "abc-read.flex";
import "stage.flex";

fn ae_clip_same(a,b) {
    if a==b {return 1;}
    let n=load64(a-24)-16;
    if load64(b-24)!=n+16 {return 0;}
    let i=0;
    while i+8<=n {if load64(a+i)!=load64(b+i) {return 0;}i=i+8;}
    while i<n {if load8(a+i)!=load8(b+i) {return 0;}i=i+1;}
    return 1;
}
// Expanded positions are in vertex order. Alembic stores face-varying
// attributes in the opposite winding. The reader has checked all lengths,
// face references and material partitions before this second pass.
fn ae_clip_array(w,sample,kind,tmp) {
    let n=(load64(sample-24)-16)/4;let width=3;
    if kind==2 {n=n*3;}
    if kind==4 {width=2;}
    if !kind || kind==3 || kind==4 {n=n/width;}
    let i=0;
    while i<n {
        if i {ae_char(w,44);}
        if !(i%16) {ae_text(w,"\n                ");}
        if kind==1 {ae_char(w,51);}
        else if kind==2 {ae_int(w,i);}
        else if kind==5 {ae_int(w,ax_word32(sample+4*i));}
        else {
            let j=i;if kind {j=3*(i/3)+2-i%3;}
            if !abr_vec(tmp,sample+4*width*j,8*width,137438953471) {return 0;}
            ae_char(w,40);ae_list(w,tmp,width,65536,",");ae_char(w,41);
        }
        if load64(w+40) {return 0;}i=i+1;
    }
    return ae_char(w,93);
}
fn ae_clip_track(w,r,stream,name,kind,buf) {
    let count=asset_abc_frames(r);let tmp=buf+8*count;let i=0;
    while i<count {
        let p=abr_sample(r,stream,i,0,75497472);if !p {return 0;}
        store64(buf+8*i,p);i=i+1;
    }
    if kind==3 || kind==4 {
        ae_text(w,"        ");ae_text(w,name);ae_text(w," (interpolation = \"faceVarying\")\n");
    }
    ae_text(w,"        ");ae_text(w,name);ae_text(w,".timeSamples = {\n");i=0;
    while i<count {
        let p=buf+8*i;let sample=load64(p);
        // Keep both ends of a hold. Dropping its last value would let
        // linear interpolation drift toward the next animated sample.
        if !i || !ae_clip_same(load64(p-8),sample) ||
            (i+1<count && !ae_clip_same(sample,load64(p+8))) {
            if i {ae_text(w,",\n");}
            ae_text(w,"            ");ae_int(w,i);ae_text(w,": [");
            if !ae_clip_array(w,sample,kind,tmp) {return 0;}
        }
        i=i+1;
    }
    return ae_text(w,"\n        }\n");
}
fn ae_clip_write(w,r,palette,buf) {
    let count=asset_abc_frames(r);let fps=asset_abc_fps(r);let i=0;
    while i<count {
        let sample=asset_abc_snapshot(r,i);if !sample {return 0;}
        asset_free(sample);i=i+1;
    }
    ae_text(w,"#usda 1.0\n(\n    defaultPrim = \"World\"\n    metersPerUnit = 1\n    upAxis = \"Y\"\n");
    ae_text(w,"    startTimeCode = 0\n    endTimeCode = ");ae_int(w,count-1);
    ae_text(w,"\n    framesPerSecond = ");ae_int(w,fps);ae_text(w,"\n    timeCodesPerSecond = ");ae_int(w,fps);
    ae_text(w,"\n)\n\ndef Xform \"World\"\n{\n    def Scope \"Looks\"\n    {\n");
    let table=load64(r+96);i=0;
    while i<load64(r+88) {
        let id=load64(table+16*i);
        if !ae_usd_material(w,asset_material(palette,id),id) {return 0;}i=i+1;
    }
    ae_text(w,"    }\n    def Mesh \"Geometry\"\n    {\n        uniform token subdivisionScheme = \"none\"\n");
    if !ae_clip_track(w,r,load64(r+40),"point3f[] points",0,buf) ||
        !ae_clip_track(w,r,load64(r+56),"int[] faceVertexCounts",1,buf) ||
        !ae_clip_track(w,r,load64(r+56),"int[] faceVertexIndices",2,buf) ||
        !ae_clip_track(w,r,load64(r+72),"normal3f[] normals",3,buf) {return 0;}
    if load64(r+64) && !ae_clip_track(w,r,load64(r+64),"texCoord2f[] primvars:st",4,buf) {return 0;}
    ae_text(w,"        uniform token subsetFamily:materialBind:familyType = \"partition\"\n");i=0;
    while i<load64(r+88) {
        let id=load64(table+16*i);
        ae_text(w,"        def GeomSubset \"Faces_");ae_int(w,id);
        ae_text(w,"\" (\n            prepend apiSchemas = [\"MaterialBindingAPI\"]\n        )\n        {\n");
        ae_text(w,"            uniform token elementType = \"face\"\n            uniform token familyName = \"materialBind\"\n");
        if !ae_clip_track(w,r,load64(table+16*i+8),"int[] indices",5,buf) {return 0;}
        ae_text(w,"            rel material:binding = </World/Looks/Material_");ae_int(w,id);ae_text(w,">\n        }\n");
        i=i+1;
    }
    return ae_text(w,"    }\n}\n");
}
fn asset_write_motion_usda(r,palette,path) {
    if !asset_abc_frames(r) || asset_material_count(palette)<load64(r+80) {return 0;}
    let pool=ax_pool();if !pool {return 0;}
    let buf=ax_take(pool,8*asset_abc_frames(r)+24);if !buf {return ax_release(pool);}
    let w=ae_open(pool,path);let ok=w && ae_close(w,ae_clip_write(w,r,palette,buf));
    ax_release(pool);return ok;
}
