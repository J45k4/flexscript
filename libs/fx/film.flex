import "post.flex";

// Running linear-light average over one exposure. History is reset for every
// output frame so hard cuts and disocclusions cannot leave trails.
fn filmTriangle(vertex_index: u32) -> vec4f {
    return vec4f(f32((vertex_index<<1u)&2u)*2.0-1.0,f32(vertex_index&2u)*2.0-1.0,0.0,1.0);
}
fn filmIntegrate(pixel: vec4f, settings: Uniform<vec4f>, scene: Texture2D, history: Texture2D) -> vec4f {
    let uv=pixel.xy/settings.yz;
    let c=sample(scene,uv).xyz;
    if settings.w>1.0 {c=mix(sample(history,uv).xyz,c,1.0/settings.w);}
    return vec4f(c,1.0);
}
fn filmNoise(p: vec2f) -> f32 {
    let h=fract(p.xyx*vec3f(0.1031,0.1030,0.0973));
    h+=dot(h,h.yzx+33.33);
    return fract((h.x+h.y)*h.z);
}
fn filmPrint(pixel: vec4f, settings: Uniform<vec4f>, scene: Texture2D, halo: Texture2D, wide: Texture2D) -> vec4f {
    let uv=pixel.xy/settings.yz;
    let q=uv-0.5;
    let px=vec2f(1.0,0.0)/settings.yz;
    let source=sample(scene,uv).xyz;
    let scatter=sample(halo,uv).xyz;
    let veil=sample(wide,uv).xyz;
    let streak=vec3f(0.0);
    for i in 1..7 {
        let d=px*f32(i*i)*settings.y*0.00044;
        streak+=(sample(halo,uv+d).xyz+sample(halo,uv-d).xyz)/f32(i);
    }
    let c=source+scatter*0.09+veil*vec3f(0.24,0.153,0.092)+streak*0.013;
    c*=settings.w*(1.0-0.76*dot(q,q));
    let y=dot(c,vec3f(0.2126,0.7152,0.0722));
    c=mix(vec3f(y),c,0.76);
    // Warm shoulder, cool toe. Roll off highlights before display encoding.
    c*=mix(vec3f(0.84,0.98,1.08),vec3f(1.09,1.0,0.88),smoothstep(0.0,0.24,y));
    c=max(c,vec3f(0.0));
    c=clamp(c*(2.51*c+0.03)/(c*(2.43*c+0.59)+0.14),0.0,1.0);
    c=pow(c,vec3f(0.454545));
    let grain=filmNoise(pixel.xy+fract(settings.x*19.37)*321.0)-filmNoise(pixel.yx+fract(settings.x*13.97)*223.0);
    c=0.013+0.975*c+grain*(0.012+0.023*sqrt(c.y));
    return vec4f(c,1.0);
}
fn fx_film_new(d,w,h) {
    let f=gui__zero(alloc(64),64);
    let sum=render_pipeline(d,filmTriangle,filmIntegrate);
    let output=render_pipeline(d,filmTriangle,filmPrint);
    if !sum || !output {render_material_close(sum);render_material_close(output);return 0;}
    render_material_state(sum,0,0);render_material_depth(sum,0,0);
    render_material_state(output,0,0);render_material_depth(output,0,0);
    store64(f,sum);store64(f+8,output);
    store64(f+16,render_hdr_target(d,w,h));store64(f+24,render_hdr_target(d,w,h));
    store64(f+32,fx_post_default(d,w,h));
    if !load64(f+16) || !load64(f+24) || !load64(f+32) {fx_film_close(f);return 0;}
    render_float(f+44,w,1);render_float(f+48,h,1);
    return f;
}
fn fx_film_close(f) {
    if !f || !load64(f) {return 1;}
    render_material_close(load64(f));render_material_close(load64(f+8));
    render_color_target_close(load64(f+16));render_color_target_close(load64(f+24));
    fx_post_close(load64(f+32));store64(f,0);return 1;
}
fn fx_film_sample(f,scene,index) {
    if !f || !load64(f) || !scene || index<0 {return 0;}
    let m=load64(f);let dest=load64(f+16);let prev=load64(f+24);
    render_float(f+52,index+1,1);
    if !render_begin(load64(m),dest,1,1) || !render_pipeline_uniform(m,0,f+40,16) ||
        !render_pipeline_texture(m,1,render_target_texture(scene)) ||
        !render_pipeline_texture(m,3,render_target_texture(prev)) || !render_fullscreen(m,0) {return 0;}
    store64(f+16,prev);store64(f+24,dest);return 1;
}
fn fx_film_draw(f,ms,exposure,dest) {
    if !f || !load64(f) {return 0;}
    let p=load64(f+32);let scene=load64(f+24);
    if !fx_post_bloom(p,scene) {return 0;}
    let m=load64(f+8);
    render_float(f+40,ms,1000);render_float(f+52,exposure,1000);
    return render_begin(load64(m),dest,load64(p+8),load64(p+16)) &&
        render_pipeline_uniform(m,0,f+40,16) &&
        render_pipeline_texture(m,1,render_target_texture(scene)) &&
        render_pipeline_texture(m,3,render_target_texture(load64(p+48))) &&
        render_pipeline_texture(m,5,render_target_texture(load64(p+64))) && render_fullscreen(m,0);
}
