import "lib/harness.flex";

fn pipeline_bad(text,expected) {
    t_program(text);
    return t_reject(t_fixture,t_binary,expected);
}
fn suite(compiler) {
    t_init(compiler);
    // Keep an ordinary CPU function and a typed helper in the imported file.
    h_save(h_join(t_work,"shared.flex"),"fn scalar(x: f32) -> f32 {return x * 2.0;}\nfn host_value(){return 7;}\n");
    let cpu="fn render_material(d,v,f){return d+load8(v)+load8(f);}fn render_compute(d,c){return d+load8(c);}";
    let stages="fn vertex(vertex_index: u32) -> vec4f {return vec4f(scalar(f32(vertex_index)));}\nfn shade() -> vec4f {return vec4f(0.5);}\nfn alternate() -> vec4f {return vec4f(0.0);}\n";
    let kernel="fn update(id: vec3u, src: ReadBuffer<f32>, dest: Buffer<f32>) {if id.x < array_length(src) && id.y == 0u {dest[id.x] = scalar(src[id.x]);}}";
    let prefix=h_cat3("import \"shared.flex\";\n",cpu,h_cat(stages,kernel));
    t_native(h_cat(prefix,"fn main(){let a=render_pipeline(host_value(),vertex,shade);let b=render_pipeline(0,vertex,alternate);let k=compute_pipeline(0,update,4,4,2);return a+b+k;}"),182,"");
    pipeline_bad(h_cat(prefix,"fn main(){return render_pipeline(0,vertex,absent);}"),"unknown typed pipeline function");
    pipeline_bad(h_cat(prefix,"fn main(){return compute_pipeline(0,update,17,16);}"),"workgroup exceeds");
    pipeline_bad(h_cat(prefix,"fn main(){return compute_pipeline(0,update,0);}"),"workgroup dimension");
    pipeline_bad(h_cat(prefix,"fn main(){return compute_pipeline(0,vertex,1);}"),"invocation ID");
    pipeline_bad(h_cat(prefix,"fn read(id: vec3u, a: ReadBuffer<u32>) {a[id.x]=0u;} fn main(){return compute_pipeline(0,read,64);}"),"read-only");
    pipeline_bad(h_cat(prefix,"fn bad() -> vec4f {return vec4f(host_value());}fn main(){return render_pipeline(0,vertex,bad);}"),"unknown shader function");
    pipeline_bad(h_cat(prefix,"struct Input {position: vec4f} fn bad(input: Input) -> vec4f {return input.position;}fn main(){return render_pipeline(0,vertex,bad);}"),"interface types differ");
    pipeline_bad(h_cat(prefix,"fn recurse(x: f32) -> f32 {return recurse(x);}fn bad() -> vec4f {return vec4f(recurse(1.0));}fn main(){return render_pipeline(0,vertex,bad);}"),"recursion");
    // Both calls reuse the same functions. Immediate materials and retained
    // engine passes have different texture slot conventions and cache keys.
    let paint=h_cat(prefix,"fn engine_program(d,v,f,w,z){return d+load8(v)+load8(f)+w+z;}\n");
    paint=h_cat(paint,"fn surface(vertex_index: u32, tint: Uniform<vec4f>) -> vec4f {return tint;}\n");
    paint=h_cat(paint,"fn finish(tex: Texture2D) -> vec4f {return texture_load(tex,vec2i(0),0);}\n");
    t_native(h_cat(paint,"fn main(){return render_pipeline(0,surface,finish)+engine_pipeline(host_value(),surface,finish);}"),147,"");
    let head=h_cat(paint,"uniform base: array<vec4f,2> binding(0); texture mask binding(0);\n");
    let shared=h_cat(head,"struct Sample {color: vec4f, depth: f32} fn coat() -> Sample {return Sample(base[0]+texture_load(mask,vec2i(0),0),exp2(log2(0.5)));}\n");
    t_native(h_cat(shared,"fn main(){return engine_pipeline(0,vertex,coat);}"),70,"");
    let record=h_cat(paint,"struct Rig { lamp: Lamp } struct Lamp { colour: vec4f } uniform rig: Rig binding(2);");
    t_native(h_cat(record,"fn lit() -> vec4f {return rig.lamp.colour;}fn main(){return engine_pipeline(0,vertex,lit);}"),70,"");
    let cycle=h_cat(paint,"struct Rig { lamp: Lamp } struct Lamp { rig: Rig } uniform rig: Rig binding(2);");
    pipeline_bad(h_cat(cycle,"fn lit() -> vec4f {let l = rig.lamp;return vec4f(0.0);}fn main(){return engine_pipeline(0,vertex,lit);}"),"recursive pipeline struct");
    pipeline_bad(h_cat(paint,"fn bad(t: Texture3D) -> vec4f {return vec4f(0.0);}fn main(){return engine_pipeline(0,vertex,bad);}"),"engine images must be Texture2D");
    pipeline_bad(h_cat(paint,"texture tex binding(8);fn bad() -> vec4f {return sample(tex,vec2f(0.0));}fn main(){return engine_pipeline(0,vertex,bad);}"),"engine texture binding");
    pipeline_bad(h_cat(paint,"uniform tint: vec4f binding(9);fn bad() -> vec4f {return tint;}fn main(){return engine_pipeline(0,vertex,bad);}"),"engine uniform binding");
    pipeline_bad(h_cat(head,"fn bad(tint: Uniform<vec4f>) -> vec4f {return tint*base[0];}fn main(){return engine_pipeline(0,vertex,bad);}"),"overlapping shader resource bindings");
    pipeline_bad(h_cat(paint,"struct Bad {rgb: vec4f, depth: f32}fn bad() -> Bad {return Bad(vec4f(0.0),0.0);}fn main(){return engine_pipeline(0,vertex,bad);}"),"fragment result requires color");
    return t_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
