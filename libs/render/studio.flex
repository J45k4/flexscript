// Three-point studio PBR-lite shader preset with overlay modes (1..6) and
// optional rigid transform animation uniforms.

fn render_studio_material(d) {
    let vertex="#version 450 core\nlayout(location=0) in vec3 position;layout(location=1) in vec4 vertexColor;layout(location=2) in vec3 vertexNormal;flat out vec4 ink; uniform mat4 camera; uniform vec2 ortho; out vec3 world;out vec3 vNormal;flat out int picked;uniform ivec2 selection;uniform vec3 cameraPan;uniform int moving,lineOverlay;uniform vec3 axis,pivot;uniform vec2 cs; void main(){ink=vertexColor;picked=int(gl_VertexID>=selection.x && gl_VertexID<selection.y);world=position;vNormal=vertexNormal;if(moving==2){world=position+pivot;}else if(moving!=0){vec3 r=position-pivot;world=pivot+cs.x*r+cs.y*cross(axis,r)+(1.0-cs.x)*dot(axis,r)*axis;vNormal=cs.x*vNormal+cs.y*cross(axis,vNormal)+(1.0-cs.x)*dot(axis,vNormal)*axis;}gl_Position=camera*vec4(world-cameraPan,1.0);if(ortho.x>0.0){gl_Position.z=ortho.x*(2.0*(gl_Position.w-0.001)/(ortho.y-0.001)-1.0);gl_Position.w=ortho.x;}if(lineOverlay==2){gl_Position.z-=0.00025*gl_Position.w;}if(lineOverlay==3){gl_Position.z-=0.00002*gl_Position.w;}if(lineOverlay==6){gl_Position.z-=0.0003*gl_Position.w;}gl_PointSize=lineOverlay==5?11.0:(lineOverlay==6?17.0:5.0);}";
    let fragment="#version 450 core\nin vec3 world;in vec3 vNormal;flat in int picked;flat in vec4 ink;uniform int lineOverlay;uniform vec2 ortho;uniform vec3 camEye,camRight,camUp,camFwd;out vec4 color; void main(){if(lineOverlay==1 || lineOverlay==2){color=vec4(ink.rgb,1.0);return;}if(lineOverlay==4){color=vec4(ink.rgb,ink.a);return;}if(lineOverlay==5){float d=length(gl_PointCoord-vec2(0.5));if(d>0.5)discard;color=d>0.30?vec4(0.92,0.96,0.98,1.0):vec4(0.22,0.58,0.74,1.0);return;}if(lineOverlay==6){float d=length(gl_PointCoord-vec2(0.5));if(d>0.5||d<0.32)discard;color=vec4(ink.rgb,0.95);return;}vec3 n=dot(vNormal,vNormal)>0.01?normalize(vNormal):normalize(cross(dFdx(world),dFdy(world)));vec3 v=ortho.x>0.0?normalize(-camFwd):normalize(camEye-world);if(dot(n,v)<0.0){n=-n;}int matId=picked==1?0:(255-int(floor(ink.a*255.0+0.5)));vec3 keyDir=normalize(-0.48*camRight+0.56*camUp-0.67*camFwd);vec3 fillDir=normalize(0.78*camRight-0.18*camUp-0.60*camFwd);vec3 rimDir=normalize(0.30*camRight+0.72*camUp+0.62*camFwd);float keyDiff=max(0.0,dot(n,keyDir));float fillDiff=max(0.0,dot(n,fillDir));float rimDiff=max(0.0,dot(n,rimDir));vec3 keyHalf=normalize(keyDir+v);float kh=max(0.0,dot(n,keyHalf));vec3 fillHalf=normalize(fillDir+v);float fh=max(0.0,dot(n,fillHalf));float ndv=max(0.0,dot(n,v));float hemi=0.5+0.5*dot(n,camUp);vec3 ambient=mix(vec3(0.20,0.24,0.29),vec3(0.34,0.37,0.40),hemi);vec3 base=(picked==1?vec3(0.98,0.69,0.28):ink.rgb);float metallic=0.0;float ambS=1.0;float diffS=1.0;float broadA=0.11;float broadE=18.0;float sharpA=0.34;float sharpE=64.0;float fillA=0.12;float fresA=0.14;float fresE=3.2;float envR=0.0;if(matId==1){metallic=0.82;ambS=0.78;diffS=0.62;broadA=0.28;broadE=10.0;sharpA=0.62;sharpE=44.0;fillA=0.28;fresA=0.34;fresE=2.4;envR=0.32;}else if(matId==2){metallic=0.88;ambS=0.62;diffS=0.54;broadA=0.26;broadE=14.0;sharpA=0.78;sharpE=72.0;fillA=0.30;fresA=0.40;fresE=2.6;envR=0.36;}else if(matId==3){metallic=0.86;ambS=0.72;diffS=0.58;broadA=0.30;broadE=12.0;sharpA=0.68;sharpE=56.0;fillA=0.26;fresA=0.34;fresE=2.5;envR=0.30;}else if(matId==4){metallic=0.88;ambS=0.68;diffS=0.56;broadA=0.32;broadE=12.0;sharpA=0.74;sharpE=64.0;fillA=0.28;fresA=0.36;fresE=2.4;envR=0.32;}else if(matId==5){ambS=0.94;diffS=1.02;broadA=0.14;broadE=24.0;sharpA=0.58;sharpE=96.0;fillA=0.16;fresA=0.22;fresE=3.0;envR=0.08;}else if(matId==6){ambS=1.06;diffS=0.98;broadA=0.06;broadE=10.0;sharpA=0.05;sharpE=24.0;fillA=0.04;fresA=0.06;fresE=3.6;}else if(matId==7){ambS=0.86;diffS=0.90;broadA=0.04;broadE=8.0;sharpA=0.02;sharpE=16.0;fillA=0.02;fresA=0.14;fresE=2.2;}else if(matId==8){ambS=0.96;diffS=1.02;broadA=0.10;broadE=14.0;sharpA=0.14;sharpE=36.0;fillA=0.06;fresA=0.08;fresE=3.4;}else if(matId==9){metallic=0.08;ambS=0.84;diffS=0.80;broadA=0.18;broadE=28.0;sharpA=0.88;sharpE=128.0;fillA=0.26;fresA=0.48;fresE=2.0;envR=0.26;}vec3 specTint=mix(vec3(1.0),base,metallic);vec3 envCol=mix(vec3(0.18,0.22,0.28),vec3(0.96,0.97,1.0),smoothstep(-0.35,0.65,dot(reflect(-v,n),camUp)));vec3 diffuse=ambient*ambS+(vec3(0.68,0.67,0.64)*keyDiff+vec3(0.22,0.26,0.32)*fillDiff+vec3(0.18,0.22,0.27)*rimDiff)*diffS;vec3 spec=specTint*(vec3(0.96,0.98,1.0)*(broadA*pow(kh,broadE)+sharpA*pow(kh,sharpE))+vec3(0.84,0.92,1.0)*(fillA*pow(fh,32.0))+vec3(0.86,0.94,1.0)*(fresA*pow(1.0-ndv,fresE))+envCol*envR);color=vec4(clamp(base*diffuse+spec,0.0,1.0),1.0);}";
    return render_material(d,vertex,fragment);
}

fn render_studio_bind_camera(m,camera_mat,eye_mm,basis,pan_nm,distance_mm,radius_mm,ortho,sel_first,sel_last) {
    if !m || !load64(m+8) || !camera_mat || !eye_mm || !basis {return 0;}
    if !render_matrix(m,0,"camera",camera_mat) {return 0;}
    let d=load64(m);
    let buf=alloc(72);
    let ortho_v=buf;let shift=buf+8;let eye_v=buf+20;
    let r_v=buf+32;let u_v=buf+44;let f_v=buf+56;
    let oz=0;if ortho {oz=distance_mm;}
    render_float(ortho_v,oz,1000);
    render_float(ortho_v+4,distance_mm+radius_mm*3+10,1000);
    render_gl(d,"glUniform2fv",render_uniform(m,0,"ortho"),1,ortho_v,0,0,0);
    let k=0;
    while k<3 {
        let p=0;if pan_nm {p=load64(pan_nm+k*8);}
        render_float(shift+k*4,p,1000000000);
        render_float(eye_v+k*4,load64(eye_mm+k*8)*1000000+p,1000000000);
        render_float(r_v+k*4,load64(basis+k*8),1000000);
        render_float(u_v+k*4,load64(basis+24+k*8),1000000);
        render_float(f_v+k*4,load64(basis+48+k*8),1000000);
        k=k+1;
    }
    render_gl(d,"glUniform3fv",render_uniform(m,0,"cameraPan"),1,shift,0,0,0);
    render_gl(d,"glUniform3fv",render_uniform(m,0,"camEye"),1,eye_v,0,0,0);
    render_gl(d,"glUniform3fv",render_uniform(m,0,"camRight"),1,r_v,0,0,0);
    render_gl(d,"glUniform3fv",render_uniform(m,0,"camUp"),1,u_v,0,0,0);
    render_gl(d,"glUniform3fv",render_uniform(m,0,"camFwd"),1,f_v,0,0,0);
    render_gl(d,"glUniform2i",render_uniform(m,0,"selection"),sel_first,sel_last,0,0,0);
    syscall(11,buf,72,0,0,0,0);
    return 1;
}

fn render_studio_draw_overlay(d,m,mesh,overlay_mode,primitive,first,count) {
    if !count {return 1;}
    if !m || !mesh || !render_live(d) {return 0;}
    let overlay=render_uniform(m,0,"lineOverlay");
    render_gl(d,"glUniform1i",render_uniform(m,0,"moving"),0,0,0,0,0);
    render_gl(d,"glUniform1i",overlay,overlay_mode,0,0,0,0);
    let ok=render_draw(d,load64(mesh+8),primitive,first,count);
    render_gl(d,"glUniform1i",overlay,0,0,0,0,0);
    return ok;
}
