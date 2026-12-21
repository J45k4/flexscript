// Relocatable shot assembly. Camera.usda owns the lens, cuts, key lights
// and hero. Local references keep the two rings and ice prototypes editable.
import "layer-cache.flex";

fn layer_key(w,index,first) {
    if !first {ae_text(w,",\n");}
    ae_text(w,"            ");ae_int(w,index);return ae_text(w,": ");
}
fn layer_visible(p,index) {
    if index<0 {return load64(p+120);}
    return index<2 || index>=6 || index-2<load64(p+104);
}
fn layer_visibility(w,frames,n,index) {
    let i=0;let previous= -1;
    ae_text(w,"        token visibility.timeSamples = {\n");
    while i<n {
        let visible=layer_visible(frames+i*ORB_LAYER_STRIDE,index);
        if visible!=previous {
            layer_key(w,i,!i);
            if visible {ae_quoted(w,"inherited");}else {ae_quoted(w,"invisible");}
            previous=visible;
        }
        i=i+1;
    }
    return ae_text(w,"\n        }\n");
}
fn layer_reference(w,frames,n,index,name,path) {
    ae_text(w,"    def Xform ");ae_quoted(w,name);ae_text(w," (\n        prepend references = @./");
    ae_text(w,path);ae_text(w,"@\n");
    if index>=2 {ae_text(w,"        instanceable = true\n");}
    ae_text(w,"    )\n    {\n");
    if index>=0 {
        if index>=2 && index<6 {layer_visibility(w,frames,n,index);}
        ae_text(w,"        uniform token[] xformOpOrder = [\"xformOp:transform\"]\n");
        ae_text(w,"        matrix4d xformOp:transform.timeSamples = {\n");
        let i=0;let seen=0;
        while i<n {
            let frame=frames+i*ORB_LAYER_STRIDE;
            if layer_visible(frame,index) {
                layer_key(w,i,!seen);ae_shot_value(w,layer_track(frame,index),0);seen=1;
            }
            i=i+1;
        }
        ae_text(w,"\n        }\n");
    }
    return ae_text(w,"    }\n");
}
// VDB indices refer to voxel centres. Apply rotation, scale and the half
// cell shift in a single matrix, using Q30 to avoid drift across the grid.
fn layer_volume_matrix(w,v) {
    let extent=load64(v+96);let n=load64(v+104);
    ae_text(w,"        matrix4d xformOp:transform = (");
    let i=0;
    while i<4 {
        if i {ae_text(w,", ");}
        ae_char(w,40);let j=0;
        while j<24 {
            let t=0;
            if i<3 {t=ax_round(load64(v+24+24*i+j)*extent,4*n);}
            else {
                let offset=load64(v+24+j)+load64(v+48+j)+load64(v+72+j);
                t=(load64(v+j)<<14)+ax_round(offset*extent,8*n);
            }
            ae_ratio(w,t,1073741824);ae_text(w,", ");j=j+8;
        }
        ae_int(w,i==3);ae_char(w,41);i=i+1;
    }
    return ae_text(w,")\n");
}
fn layer_field(w,frames,n,name) {
    ae_text(w,"        def OpenVDBAsset ");ae_quoted(w,name);ae_text(w,"\n        {\n");
    ae_text(w,"            token fieldName = ");ae_quoted(w,name);
    ae_text(w,"\n            token fieldDataType = \"float\"\n            token fieldClass = \"fogVolume\"\n");
    ae_text(w,"            asset filePath.timeSamples = {\n");
    let i=0;let first=1;
    while i<n {
        if load64(frames+ORB_LAYER_STRIDE*i+120) {
            let mark=h_mark();layer_key(w,i,first);first=0;
            ae_text(w,"@./");ae_text(w,layer_fog_name(i));ae_char(w,64);h_reset(mark);
        }
        i=i+1;
    }
    return ae_text(w,"\n            }\n        }\n");
}
fn layer_volume(w,frames,n,v) {
    if !load64(v+112) {return 1;}
    ae_text(w,"    def Volume \"Plume\"\n    {\n");
    ae_text(w,"        uniform token[] xformOpOrder = [\"xformOp:transform\"]\n");
    layer_volume_matrix(w,v);layer_visibility(w,frames,n,-1);
    ae_text(w,"        rel field:density = </Shot/Plume/density>\n");
    ae_text(w,"        rel field:heat = </Shot/Plume/heat>\n");
    ae_text(w,"        rel field:fuel = </Shot/Plume/fuel>\n");
    ae_text(w,"        rel field:extinction = </Shot/Plume/extinction>\n");
    ae_text(w,"        rel field:emission_r = </Shot/Plume/emission_r>\n");
    ae_text(w,"        rel field:emission_g = </Shot/Plume/emission_g>\n");
    ae_text(w,"        rel field:emission_b = </Shot/Plume/emission_b>\n");
    layer_field(w,frames,n,"density");layer_field(w,frames,n,"heat");layer_field(w,frames,n,"fuel");
    layer_field(w,frames,n,"extinction");layer_field(w,frames,n,"emission_r");
    layer_field(w,frames,n,"emission_g");layer_field(w,frames,n,"emission_b");
    return ae_text(w,"    }\n");
}
fn layer_rgb(w,color,denominator) {
    ae_char(w,40);ae_ratio(w,color&65535,denominator);ae_text(w,", ");
    ae_ratio(w,(color>>16)&65535,denominator);ae_text(w,", ");
    ae_ratio(w,(color>>32)&65535,denominator);return ae_char(w,41);
}
// The scene uses Q12 linear gain. USD camera exposure is measured in stops.
fn layer_stops(gain) {
    let x=ax_clamp(gain,1,1048576)<<18;let value=0;
    while x<1073741824 {x=x*2;value=value-65536;}
    while x>=2147483648 {x=x/2;value=value+65536;}
    let bit=32768;
    while bit {
        x=(x*x)>>30;
        if x>=2147483648 {value=value+bit;x=x/2;}
        bit=bit/2;
    }
    return value;
}
fn layer_lights(w,frames,n) {
    ae_text(w,"    over \"Camera\"\n    {\n        float exposure.timeSamples = {\n");
    let i=0;let light=0;
    while i<n {
        let p=frames+ORB_LAYER_STRIDE*i;layer_key(w,i,!i);
        ae_ratio(w,layer_stops(load64(p+112)),65536);
        if !light && load64(p+168) {light=p+128;}
        i=i+1;
    }
    ae_text(w,"\n        }\n    }\n");
    // The Radiance panorama has +X at its centre, instead of USD's -Z.
    ae_text(w,"    def DomeLight \"Horizon\"\n    {\n        asset inputs:texture:file = @./Horizon.hdr@\n");
    ae_text(w,"        token inputs:texture:format = \"latlong\"\n        float inputs:intensity = 1\n");
    ae_text(w,"        uniform token[] xformOpOrder = [\"xformOp:rotateY\"]\n        float xformOp:rotateY = -90\n    }\n");
    if !light {return 1;}
    ae_text(w,"    def SphereLight \"Flash\"\n    {\n");
    ae_text(w,"        bool inputs:treatAsPoint = 1\n        float inputs:radius = 0\n");
    ae_text(w,"        uniform token[] xformOpOrder = [\"xformOp:translate\"]\n");
    ae_text(w,"        double3 xformOp:translate = (");ae_list(w,light+8,3,65536,", ");ae_text(w,")\n");
    ae_text(w,"        float inputs:intensity.timeSamples = {\n");i=0;
    while i<n {
        layer_key(w,i,!i);ae_ratio(w,load64(frames+i*ORB_LAYER_STRIDE+168),4096);i=i+1;
    }
    ae_text(w,"\n        }\n        color3f inputs:color.timeSamples = {\n");i=0;
    while i<n {
        let c=load64(frames+i*ORB_LAYER_STRIDE+160);if !c {c=load64(light+32);}
        layer_key(w,i,!i);layer_rgb(w,c,4096);i=i+1;
    }
    return ae_text(w,"\n        }\n    }\n");
}
fn layer_jet_channel(w,frames,n,name,kind) {
    ae_text(w,"        ");ae_text(w,name);ae_text(w,".timeSamples = {\n");
    let i=0;
    while i<n {
        let frame=frames+i*ORB_LAYER_STRIDE;layer_key(w,i,!i);ae_char(w,91);let j=0;
        while j<load64(frame+96) {
            if j {ae_char(w,44);}
            let p=frame+208+j*72;
            if !kind {ae_char(w,50);}
            if kind==1 {
                ae_char(w,40);ae_list(w,p,3,65536,",");ae_text(w,"),(");
                let k=0;
                while k<24 {
                    if k {ae_char(w,44);}
                    ae_ratio(w,load64(p+k)+(load64(p+24+k)*load64(p+48)>>16),65536);k=k+8;
                }
                ae_char(w,41);
            }
            if kind==2 {ae_ratio(w,load64(p+56)*2,65536);ae_text(w,",0");}
            if kind==3 {layer_rgb(w,load64(p+64),4096);}
            j=j+1;
        }
        ae_char(w,93);i=i+1;
    }
    return ae_text(w,"\n        }\n");
}
fn layer_jets(w,frames,n) {
    ae_text(w,"    def BasisCurves \"Trails\"\n    {\n        uniform token type = \"linear\"\n");
    ae_text(w,"        uniform token wrap = \"nonperiodic\"\n");
    ae_text(w,"        float[] widths (interpolation = \"vertex\")\n");
    ae_text(w,"        color3f[] primvars:displayColor (interpolation = \"uniform\")\n");
    layer_jet_channel(w,frames,n,"int[] curveVertexCounts",0);
    layer_jet_channel(w,frames,n,"point3f[] points",1);
    layer_jet_channel(w,frames,n,"float[] widths",2);
    layer_jet_channel(w,frames,n,"color3f[] primvars:displayColor",3);
    return ae_text(w,"    }\n");
}
fn layer_header(w,n,fps,base) {
    ae_text(w,"#usda 1.0\n(\n    defaultPrim = \"Shot\"\n    metersPerUnit = 1\n    upAxis = \"Y\"\n");
    ae_text(w,"    startTimeCode = 0\n    endTimeCode = ");ae_int(w,n-1);
    ae_text(w,"\n    framesPerSecond = ");ae_int(w,fps);ae_text(w,"\n    timeCodesPerSecond = ");ae_int(w,fps);
    ae_text(w,"\n    renderSettingsPrimPath = \"/Render/Settings\"\n    subLayers = [@./");
    ae_text(w,base);ae_text(w,"@]\n)\n\n");
    return ae_text(w,"def Xform \"Shot\"\n{\n");
}
fn layer_stage(dir,frames,n,fps,v) {
    let pool=ax_pool();if !pool {return 0;}
    let w=ae_open(pool,h_join(dir,"Layout.usda"));if !w {return ax_release(pool);}
    layer_header(w,n,fps,"Camera.usda");
    layer_reference(w,frames,n,0,"Habitat","Habitat.usda");
    layer_reference(w,frames,n,1,"Flywheel","Flywheel.usda");
    layer_reference(w,frames,n,-1,"Refinery","Refinery.usda");
    let i=0;
    while i<4 {
        let j=0;
        while j<n && !layer_visible(frames+j*ORB_LAYER_STRIDE,2+i) {j=j+1;}
        if j<n {layer_reference(w,frames,n,2+i,h_cat("Escort_",h_int(i+1)),"Peregrine.usda");}
        i=i+1;
    }
    i=0;
    while i<184 {
        layer_reference(w,frames,n,6+i,h_cat("Ice_",h_int(i+1)),layer_ice_name(i));i=i+1;
    }
    layer_volume(w,frames,n,v);layer_lights(w,frames,n);layer_jets(w,frames,n);
    if !ae_close(w,ae_text(w,"}\n")) {return ax_release(pool);}
    // Applications with native Alembic playback can open Layout.usda
    // without first loading the large ASCII mesh cache.
    w=ae_open(pool,h_join(dir,"Stage.usda"));if !w {return ax_release(pool);}
    layer_header(w,n,fps,"Layout.usda");
    layer_reference(w,frames,n,-1,"Breach","Breach.usda");
    let ok=ae_close(w,ae_text(w,"}\n"));ax_release(pool);return ok;
}
