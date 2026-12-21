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
    return t_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
