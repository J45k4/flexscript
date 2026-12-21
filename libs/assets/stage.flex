// Plain text interchange with OpenUSD and MaterialX. Each output is a valid
// standalone document. Geometry and scalar PBR factors are baked, texture
// graphs and time samples are outside these two writers' supported subset.
import "output.flex";

fn ae_usd_material(w,m,id) {
    if !ae_material_ok(m) {return 0;}
    ae_text(w,"        def Material \"Material_");ae_int(w,id);
    ae_text(w,"\"\n        {\n            token outputs:surface.connect = </World/Looks/Material_");ae_int(w,id);
    ae_text(w,"/Preview.outputs:surface>\n            def Shader \"Preview\"\n            {\n");
    ae_text(w,"                uniform token info:id = \"UsdPreviewSurface\"\n");
    ae_text(w,"                color3f inputs:diffuseColor = (");ae_list(w,m,3,4096,", ");
    ae_text(w,")\n                float inputs:metallic = ");ae_ratio(w,load64(m+24),4096);
    ae_text(w,"\n                float inputs:roughness = ");ae_ratio(w,load64(m+32),4096);
    ae_text(w,"\n                color3f inputs:emissiveColor = (");ae_rgb(w,m,4096,", ");
    ae_text(w,")\n                float inputs:opacity = ");ae_ratio(w,load64(m+48),4096);
    if load64(m+80)==1 {
        ae_text(w,"\n                float inputs:opacityThreshold = ");ae_ratio(w,load64(m+88),4096);
    }
    return ae_text(w,"\n                token outputs:surface\n            }\n        }\n");
}
fn ae_usd_array(a,w,kind) {
    let n=asset_count(a);if kind!=1 {n=n*3;}
    let i=0;while i<n {
        if i {ae_char(w,44);}if !(i%8) {ae_text(w,"\n            ");}
        if kind==1 {ae_char(w,51);}else if kind==2 {ae_int(w,i);}else {
            ae_char(w,40);let triangle=i/3;let corner=i%3;
            if !kind {ae_list(w,asset_triangle(a,triangle)+corner*24,3,65536,",");}
            if kind==3 {ae_list(w,asset_normal(a,triangle,corner),3,65536,",");}
            if kind==4 {ae_list(w,asset_uv(a,triangle,corner),2,65536,",");}
            if kind==5 {ae_list(w,asset_uvs_set(a,1)+i*16,2,65536,",");}
            ae_char(w,41);
        }
        if load64(w+40) {return 0;}i=i+1;
    }
    return ae_text(w,"\n        ]");
}
fn ae_usd_subsets(a,w,pool) {
    let starts=ax_take(pool,8*asset_material_count(a));let next=ax_take(pool,8*asset_count(a));
    if !starts || !next {return 0;}
    let i=asset_count(a);while i>0 {
        let id=load64(asset_triangle(a,i-1)+72);if !asset_material(a,id) {return 0;}
        let head=starts+8*(id-1);store64(next+8*(i-1),load64(head));store64(head,i);i=i-1;
    }
    ae_text(w,"\n        uniform token subsetFamily:materialBind:familyType = \"partition\"\n");
    i=1;while i<=asset_material_count(a) {
        let first=load64(starts+8*(i-1));let face=first;
        if first {
            ae_text(w,"        def GeomSubset \"Faces_");ae_int(w,i);
            ae_text(w,"\" (\n            prepend apiSchemas = [\"MaterialBindingAPI\"]\n        )\n        {\n");
            ae_text(w,"            uniform token elementType = \"face\"\n            uniform token familyName = \"materialBind\"\n");
            ae_text(w,"            int[] indices = [");
            while face {if face!=first {ae_char(w,44);}ae_int(w,face-1);face=load64(next+8*(face-1));}
            ae_text(w,"]\n            rel material:binding = </World/Looks/Material_");ae_int(w,i);ae_text(w,">\n        }\n");
        }
        i=i+1;
    }
    return !load64(w+40);
}
fn ae_usd(a,w,pool) {
    ae_text(w,"#usda 1.0\n(\n    defaultPrim = \"World\"\n    metersPerUnit = 1\n    upAxis = \"Y\"\n)\n\n");
    ae_text(w,"def Xform \"World\"\n{\n    def Scope \"Looks\"\n    {\n");
    let i=1;while i<=asset_material_count(a) {
        if !ae_usd_material(w,asset_material(a,i),i) {return 0;}i=i+1;
    }
    ae_text(w,"    }\n    def Mesh \"Geometry\"\n    {\n        uniform token subdivisionScheme = \"none\"\n");
    ae_text(w,"        point3f[] points = [");if !ae_usd_array(a,w,0) {return 0;}
    ae_text(w,"\n        int[] faceVertexCounts = [");if !ae_usd_array(a,w,1) {return 0;}
    ae_text(w,"\n        int[] faceVertexIndices = [");if !ae_usd_array(a,w,2) {return 0;}
    ae_text(w,"\n        normal3f[] normals = [");if !ae_usd_array(a,w,3) {return 0;}
    ae_text(w," (interpolation = \"faceVarying\")\n        texCoord2f[] primvars:st = [");
    if !ae_usd_array(a,w,4) {return 0;}ae_text(w," (interpolation = \"faceVarying\")\n");
    if asset_uvs_set(a,1) {
        ae_text(w,"        texCoord2f[] primvars:st1 = [");
        if !ae_usd_array(a,w,5) {return 0;}ae_text(w," (interpolation = \"faceVarying\")\n");
    }
    if !ae_usd_subsets(a,w,pool) {return 0;}return ae_text(w,"    }\n}\n");
}
fn asset_write_usda(a,path) {
    if !asset_count(a) {return 0;}let pool=ax_pool();if !pool {return 0;}
    let w=ae_open(pool,path);let ok=w && ae_close(w,ae_usd(a,w,pool));ax_release(pool);return ok;
}
fn ae_mx_input(w,name,type) {
    ae_text(w,"    <input name=\"");ae_text(w,name);ae_text(w,"\" type=\"");ae_text(w,type);return ae_text(w,"\" value=\"");
}
fn ae_mx_float(w,name,value) {
    ae_mx_input(w,name,"float");ae_ratio(w,value,4096);return ae_text(w,"\" />\n");
}
fn ae_mx(a,w) {
    ae_text(w,"<?xml version=\"1.0\"?>\n<materialx version=\"1.39\">\n");
    let i=1;while i<=asset_material_count(a) {
        let m=asset_material(a,i);if !ae_material_ok(m) {return 0;}
        ae_text(w,"  <standard_surface name=\"Surface_");ae_int(w,i);ae_text(w,"\" type=\"surfaceshader\">\n");
        ae_mx_float(w,"base",4096);ae_mx_input(w,"base_color","color3");ae_list(w,m,3,4096,", ");ae_text(w,"\" />\n");
        ae_mx_float(w,"metalness",load64(m+24));ae_mx_float(w,"specular_roughness",load64(m+32));
        ae_mx_float(w,"emission",4096*(ae_emission(m)>0));ae_mx_input(w,"emission_color","color3");
        ae_rgb(w,m,4096,", ");ae_text(w,"\" />\n");
        ae_mx_input(w,"opacity","color3");let k=0;
        while k<3 {if k {ae_text(w,", ");}ae_ratio(w,load64(m+48),4096);k=k+1;}
        ae_text(w,"\" />\n  </standard_surface>\n  <surfacematerial name=\"Material_");ae_int(w,i);
        ae_text(w,"\" type=\"material\">\n    <input name=\"surfaceshader\" type=\"surfaceshader\" nodename=\"Surface_");
        ae_int(w,i);ae_text(w,"\" />\n  </surfacematerial>\n");i=i+1;
    }
    return ae_text(w,"</materialx>\n");
}
fn asset_write_materialx(a,path) {
    if !asset_material_count(a) {return 0;}let pool=ax_pool();if !pool {return 0;}
    let w=ae_open(pool,path);let ok=w && ae_close(w,ae_mx(a,w));ax_release(pool);return ok;
}
