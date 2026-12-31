// Shared frontend regressions plus independent Khronos GLSL validation.
import "lib/harness.flex";
fn sh_compile(source,target,destination) {
    let args=h_args(t_compiler,"--target",target,source,"-o",destination);
    return h_run(args);
}
fn sh_positive(source,stage) {
    let targets=h_args("glsl","wgsl","glsl-es",0,0,0);let i=0;
    let count=3;if h_equal(stage,"comp") {count=2;}
    while i<count {
        let target=h_at(targets,i);
        h_check(sh_compile(source,target,t_binary),0,"");
        let first=h_sha(t_binary);
        h_check(sh_compile(source,target,t_binary),0,"");
        t_assert(h_equal(first,h_sha(t_binary)),"shader output is not deterministic");
        let explicit=h_args(t_compiler,"--language","seta","--target",target,source);h_add(explicit,"-o");h_add(explicit,t_binary);
        h_check(h_run(explicit),0,"");t_assert(h_equal(first,h_sha(t_binary)),"explicit shader language selection changed output");
        t_assert(syscall(21,t_binary,1,0,0,0,0)!=0,"shader text must not be executable");
        if i!=1 {h_ok(h_args("glslangValidator","-S",stage,t_binary,0,0));t_checks=t_checks+1;}
        else {t_assert(h_has(h_read(t_binary),"fn main("),"missing WGSL entry");}
        i=i+1;
    }return 0;
}
fn sh_reject(source,message) {
    h_save(t_fixture,source);let targets=h_args("glsl","wgsl",0,0,0,0);let i=0;
    while i<2 {
        h_save(t_binary,"preserved output\n");let before=h_sha(t_binary);
        let p=sh_compile(t_fixture,h_at(targets,i),t_binary);
        h_check(p,1,0);t_assert(h_has(h_err(p),message),h_err(p));
        t_assert(t_location(h_err(p)),"missing shader diagnostic location");
        t_assert(h_equal(before,h_sha(t_binary)),"invalid shader overwrote output");i=i+1;
    }return 0;
}
fn sh_bad(body,message) {
    return sh_reject(h_cat3("plugin test v1 {}\nshader fragment {\noutput pixel: vec4f location(0)\nfn main() -> void {\n",body,"\n}\n}\n"),message);
}
fn sh_imports() {
    // Both imported helpers and their callers may use named structs. A
    // shared dependency is included once, even through two import paths.
    let record=h_join(t_work,"frame.flex");let surface=h_join(t_work,"surface.flex");
    h_save(record,"struct Camera { eye: vec4f }\n");
    h_save(surface,"import \"frame.flex\";\nfn lit(c: Camera) -> vec4f { return c.eye; }\n");
    let code="plugin test v1 {}\nimport \"surface.flex\";\nimport \"./frame.flex\";\nshader fragment {\noutput pixel: vec4f location(0)\nfn main() -> void { pixel = lit(Camera(vec4f(0.5))); }\n}\n";
    h_save(t_fixture,code);sh_positive(t_fixture,"frag");
    let before=h_sha(record);
    h_check(sh_compile(t_fixture,"wgsl",record),1,0);
    t_assert(h_equal(h_sha(record),before),"overwrote imported shader source");
    h_save(surface,"import \"frame.flex\";\nfn lit(c: Camera) -> vec4f { return c.unknown; }\n");
    let p=h_check(sh_compile(t_fixture,"wgsl",t_binary),1,0);
    t_assert(h_has(h_err(p),"surface.flex:2:"),h_err(p));
    h_save(surface,"fn main() -> void {}\n");sh_reject(code,"imports cannot define main");
    h_save(surface,"texture bad binding(3)\n");sh_reject(code,"may only declare structs and functions");
    sh_reject("plugin test v1 {}\nimport \"https://example.invalid/surface.flex\";\nshader fragment {}","imports must be local");
    return 0;
}
fn suite(compiler) {
    t_init(compiler);t_fixture=h_join(t_work,"test.seta");
    sh_imports();
    sh_positive("examples/seta/shaders/triangle-vertex.seta","vert");
    sh_positive("examples/seta/shaders/triangle-fragment.seta","frag");
    sh_positive("examples/seta/shaders/textured-vertex.seta","vert");
    sh_positive("examples/seta/shaders/textured-fragment.seta","frag");
    sh_positive("examples/seta/shaders/vector-compute.seta","comp");
    // Exercise typed constructors, swizzles, integer interstage interfaces,
    // matrices, builtin inputs, forward calls and both returning branches.
    sh_positive("tests/shaders/types-vertex.seta","vert");
    sh_positive("tests/shaders/types-fragment.seta","frag");
    sh_positive("tests/shaders/types-compute.seta","comp");
    sh_positive("tests/shaders/limits.seta","frag");
    sh_positive("tests/shaders/volume-fragment.seta","frag");
    sh_reject("plugin test v1 {} shader fragment { texture3d t binding(0) fn main() -> void { let v = sample(t, vec2f(0.0)) } }","shader type mismatch");
    sh_bad("let v = log(1)","requires f32");
    sh_positive("tests/shaders/surface-fragment.seta","frag");
    sh_positive("tests/shaders/world-vertex.seta","vert");
    sh_positive("tests/shaders/world-fragment.seta","frag");
    h_check(sh_compile("tests/shaders/world-fragment.seta","wgsl",t_binary),0,"");
    let world=h_read(t_binary);
    t_assert(h_has(world,"// layout Frame size 320:"),"frame layout");
    t_assert(h_has(world,"// layout Instruments size 1616: driving@0 lamps@16 vehicles@528 distant@1296 sky@1360 street_eye@1376 tracks@1472 lens@1488"),"instrument offsets");
    t_assert(h_has(world,"// layout Instances size 4096: models@0"),"instance layout");
    t_assert(h_has(world,"@binding(35)"),"last texture sampler");
    h_check(sh_compile("tests/shaders/world-fragment.seta","glsl",t_binary),0,"");
    t_assert(h_has(h_read(t_binary),"layout(binding=4) uniform samplerCube sw_r4012;"),"explicit cube unit");
    // Structs: nested host layout, struct buffers/uniforms, field assignment.
    sh_positive("tests/shaders/structs-compute.seta","comp");
    sh_positive("tests/shaders/structs-fragment.seta","frag");
    sh_positive("examples/seta/shaders/shadow-fragment.seta","frag");
    h_check(sh_compile("tests/shaders/structs-compute.seta","wgsl",t_binary),0,"");
    t_assert(h_has(h_read(t_binary),"// layout Particle size 128: position@0 light@16 scale@48 id@112"),"missing struct layout report");
    t_assert(h_has(h_read(t_binary),"@size(16) sw_m3: u32"),"missing WGSL struct padding");
    // Independently link stages whose resource declarations have different
    // indices. Bindings must name resources, not per-file declaration order.
    let vertex=h_join(t_work,"bindings.vert");let fragment=h_join(t_work,"bindings.frag");
    let link_targets=h_args("glsl","glsl-es",0,0,0,0);let link_index=0;
    while link_index<2 {
        h_check(sh_compile("tests/shaders/bindings-vertex.seta",h_at(link_targets,link_index),vertex),0,"");
        h_check(sh_compile("tests/shaders/bindings-fragment.seta",h_at(link_targets,link_index),fragment),0,"");
        h_ok(h_args("glslangValidator","-l",vertex,fragment,0,0));t_checks=t_checks+1;
        // The extra Instruments struct shifts the index of Instances in the fragment stage.
        h_check(sh_compile("tests/shaders/world-vertex.seta",h_at(link_targets,link_index),vertex),0,"");
        h_check(sh_compile("tests/shaders/world-fragment.seta",h_at(link_targets,link_index),fragment),0,"");
        h_ok(h_args("glslangValidator","-l",vertex,fragment,0,0));t_checks=t_checks+1;
        link_index=link_index+1;
    }
    h_save(t_fixture,"plugin test v1 {} shader compute(1,1,1) { fn main() -> void {} }");
    let es=h_check(sh_compile(t_fixture,"glsl-es",t_binary),1,0);
    t_assert(h_has(h_err(es),"WebGL2 does not support compute shaders"),h_err(es));
    sh_bad("pixel = vec4f(1.0, 0.0)","component count");
    sh_bad("let value: i32 = 1.0","type mismatch");
    sh_bad("let value = 2147483648","i32 literal out of range");
    sh_bad("let value = 4294967296u","u32 literal out of range");
    sh_bad("let value = 3.5e38","f32 literal out of range");
    sh_bad("let value = 999999999999999999999999999999999999999.0","f32 literal out of range");
    sh_bad("let value = bool(1)","bool and numeric conversions");
    sh_bad("let value = i32(true)","bool and numeric conversions");
    sh_bad("let value = vec2f(1.0).z","invalid shader swizzle");
    sh_bad("let value = vec2f(1.0).xr","invalid shader swizzle");
    sh_bad("let value = vec2f(1.0) value.xy = vec2f(2.0)","read-only or not assignable");
    sh_bad("let value = true ? 1.0 : 2.0","conditional expressions require if/else");
    sh_bad("let value = 1 << 32","shift count");
    sh_bad("let value = 1.0 >> 2u","shifts require integers");
    sh_bad("let value = 1u >> -1","type mismatch");
    sh_bad("let value = bitcast_u32(1)","type mismatch");
    sh_bad("let value = bitcast_f32(1.0)","type mismatch");
    sh_bad("let value = fwidth(1u)","requires f32");
    sh_bad("let value = mat2f(vec2f(1.0))","matrix requires");
    sh_bad("let value = vec3f(1.0)[3]","index out of bounds");
    sh_bad("let value = vec3f(1.0)[-1]","index out of bounds");
    sh_bad("let value = transpose(1.0)","requires a matrix");
    sh_bad("let value = array<vec2f, 2>(vec2f(0.0))","every element");
    sh_bad("let value = array<f32, 2>(0.0, 1)","type mismatch");
    sh_bad("let value = array_length(3)","requires a buffer");
    sh_bad("let value = select(1.0, 2.0, 0)","type mismatch");
    sh_bad("break","require a loop");
    sh_bad("continue","require a loop");
    sh_bad("let value = sin(1)","requires f32");
    sh_bad("let value = sin(1.0, 2.0)","argument count");
    sh_bad("let value = load64(0)","host calls are unavailable");
    sh_bad("while true {}","literal-bounded for");
    sh_bad(h_cat3(h_repeat("if true {} else ",130),"{}",""),"nesting exceeds 128");
    sh_bad(h_cat3(h_repeat("(",130),"1",h_repeat(")",130)),"nesting exceeds 128");
    sh_bad(h_cat3(h_repeat("{",130),"",h_repeat("}",130)),"nesting exceeds 128");
    sh_bad("for i in 0..2 { i = 3 }","read-only or not assignable");
    sh_bad("for i in 0..1000001 {}","bounds exceed");
    sh_bad("return\npixel = vec4f(1.0)","unreachable");
    sh_reject("plugin test v1 {} shader vertex { fn main() -> void {} }","requires builtin(position)");
    sh_reject("plugin test v1 {} shader compute(257,1,1) { fn main() -> void {} }","workgroup dimension");
    sh_reject("plugin test v1 {} shader compute(16,16,2) { fn main() -> void {} }","exceeds 256");
    sh_reject("plugin test v1 {} shader fragment { output p: f32 location(0) fn main() -> void {} }","color output must be vec4f");
    sh_reject("plugin test v1 {} shader vertex { input n: vec3f builtin(global_id) fn main() -> void {} }","invalid shader builtin");
    sh_reject("plugin test v1 {} shader fragment { texture image binding(0) uniform tint: vec4f binding(1) fn main() -> void {} }","overlapping");
    sh_reject("plugin test v1 {} shader fragment { output a: vec4f location(0) output b: vec4f location(0) fn main() -> void {} }","duplicate shader location");
    sh_reject("plugin test v1 {} shader fragment { uniform enabled: bool binding(0) fn main() -> void {} }","host-shareable");
    sh_reject("plugin test v1 {} shader fragment { struct S { on: bool } uniform s: S binding(0) fn main() -> void {} }","host-shareable");
    sh_reject("plugin test v1 {} shader fragment { texture t binding(0) fn main() -> void { let x = sample_compare(t, vec2f(0.0), 0.5) } }","requires a declared depth_texture");
    sh_reject("plugin test v1 {} shader fragment { depth_texture d binding(0) fn main() -> void { let x = sample(d, vec2f(0.0)) } }","requires a declared texture");
    sh_reject("plugin test v1 {} shader fragment { depth_texture d binding(0) fn main() -> void { let x = sample_compare(d, vec2f(0.0), 1) } }","type mismatch");
    sh_reject("plugin test v1 {} shader fragment { depth_texture d binding(0) uniform u: vec4f binding(1) fn main() -> void {} }","overlapping");
    sh_reject("plugin test v1 {} shader fragment { depth_texture d binding(63) fn main() -> void {} }","binding out of range");
    sh_reject("plugin test v1 {} shader fragment { depth_texture d binding(0) fn main() -> void { let x = d } }","invalid shader local type");
    sh_reject("plugin test v1 {} shader vertex { output p: vec4f builtin(position) depth_texture d binding(0) fn main() -> void { let x = sample_compare(d, vec2f(0.0), 0.5) } }","requires fragment stage");
    sh_reject("plugin test v1 {} shader vertex { output p: vec4f builtin(position) fn main() -> void { discard } }","requires fragment stage");
    sh_reject("plugin test v1 {} shader compute(1,1,1) { fn main() -> void { let x = dpdy(0.5) } }","require fragment stage");
    sh_reject("plugin test v1 {} shader fragment { texture t binding(2) fn bad(v: texture2d) -> void { v = t } fn main() -> void {} }","read-only");
    sh_reject("plugin test v1 {} shader fragment { uniform u: array<mat4f, 2> binding(1) fn main() -> void { let x = u[0.0] } }","index must be");
    sh_reject("plugin test v1 {} shader fragment { uniform u: array<mat4f, 2> binding(1) fn main() -> void { let x = u[2u] } }","index out of bounds");
    sh_reject("plugin test v1 {} shader fragment { uniform u: array<mat4f, 2> binding(1) fn main() -> void { u[0][0].x = 0.0 } }","read-only");
    sh_reject("plugin test v1 {} shader fragment { uniform u: array<mat4f, 2> binding(1) fn main() -> void { let x = u[0][4] } }","index out of bounds");
    sh_reject("plugin test v1 {} shader fragment { uniform u: mat2f binding(1) fn main() -> void {} }","host-shareable");
    sh_reject("plugin test v1 {} shader fragment { uniform u: array<vec2f, 3> binding(1) fn main() -> void {} }","host-shareable");
    sh_reject("plugin test v1 {} shader fragment { uniform u: array<mat4f, 1025> binding(1) fn main() -> void {} }","array size");
    sh_reject("plugin test v1 {} shader fragment { uniform u: array<vec4f, 0> binding(1) fn main() -> void {} }","array size");
    sh_reject("plugin test v1 {} shader fragment { texture t binding(2) fn main() -> void { let v = texture_size(t, 0.0) } }","type mismatch");
    sh_reject("plugin test v1 {} shader fragment { texture t binding(2) fn main() -> void { let v = sample_grad(t, vec2f(0.0), vec3f(0.0), vec2f(0.0)) } }","type mismatch");
    sh_reject("plugin test v1 {} shader fragment { texture_cube env binding(2) fn main() -> void { let v = env } }","invalid shader local type");
    sh_reject("plugin test v1 {} shader fragment { texture_cube env binding(2) fn main() -> void { let v = sample(env, vec2f(0.0)) } }","type mismatch");
    sh_reject("plugin test v1 {} shader fragment { texture_cube env binding(2) unit(64) fn main() -> void {} }","texture unit out of range");
    sh_reject("plugin test v1 {} shader fragment { texture_cube env binding(2) uniform u: f32 binding(3) fn main() -> void {} }","overlapping");
    sh_reject("plugin test v1 {} shader fragment { texture_cube env binding(2) unit(1) texture t binding(4) unit(1) fn main() -> void {} }","duplicate shader texture unit");
    sh_reject("plugin test v1 {} shader fragment { struct S { a: f32 } struct S { b: f32 } fn main() -> void {} }","reserved shader name");
    sh_reject("plugin test v1 {} shader fragment { struct S { a: f32, a: f32 } fn main() -> void {} }","duplicate shader struct field");
    sh_reject("plugin test v1 {} shader fragment { struct S {} fn main() -> void {} }","requires fields");
    sh_reject("plugin test v1 {} shader fragment { struct S { next: S } fn main() -> void {} }","unsupported shader type");
    sh_reject("plugin test v1 {} shader fragment { struct S { a: f32 } fn main() -> void { let s = S(1.0) let x = s.b } }","unknown shader struct field");
    sh_reject("plugin test v1 {} shader fragment { struct S { a: f32, b: f32 } fn main() -> void { let s = S(1.0) } }","every field in order");
    sh_reject("plugin test v1 {} shader fragment { struct S { a: f32 } fn main() -> void { let s = S(1) } }","type mismatch");
    sh_reject("plugin test v1 {} shader fragment { struct S { a: f32 } uniform s: S binding(0) fn main() -> void { s.a = 1.0 } }","read-only or not assignable");
    sh_reject("plugin test v1 {} shader fragment { struct S { a: f32 } fn main() -> void { let x = S(1.0) == S(1.0) } }","scalar operands");
    sh_reject("plugin test v1 {} shader fragment { struct S { a: f32 } input s: S location(0) fn main() -> void {} }","invalid shader location");
    sh_reject("plugin test v1 {} shader fragment { fn main() -> void {} struct S { a: f32 } }","must precede functions");
    sh_reject("plugin test v1 {} shader compute(1,1,1) { struct S { a: f32 } buffer s: S binding(0) read fn main() -> void { s[0].a = 1.0 } }","read-only or not assignable");
    sh_reject("plugin test v1 {} shader fragment { input uv: vec2f location(0) fn main() -> void { uv = vec2f(0.0) } }","read-only or not assignable");
    sh_reject("plugin test v1 {} shader compute(1,1,1) { buffer values: f32 binding(0) read fn main() -> void { values[0] = 1.0 } }","read-only or not assignable");
    sh_reject("plugin test v1 {} shader compute(1,1,1) { buffer values: f32 binding(0) read_write fn main() -> void { let x = values } }","invalid shader local type");
    sh_reject("plugin test v1 {} shader compute(1,1,1) { texture image binding(0) fn main() -> void { let x = sample(image, vec2f(0.0)) } }","requires fragment stage");
    sh_reject("plugin test v1 {} shader fragment { fn main() -> void { recur() } fn recur() -> void { main() } }","recursion");
    sh_reject("plugin test v1 {} shader fragment { fn main() -> void {} fn missing() -> f32 { if true { return 1.0 } } }","return on every path");
    sh_reject("plugin test v1 {} shader fragment { fn main(x: i32) -> void {} }","main must take no parameters");
    sh_reject("plugin test v1 {} fn main() -> i32 { return 0 }","requires a shader declaration");
    // The CPU frontend still rejects floats and produces the same native result.
    h_save(t_fixture,"plugin test v1 {} fn main() -> i32 { return 1.0 }");
    t_reject(t_fixture,t_binary,"floating point");
    h_compile(t_compiler,"examples/seta/policy.seta",t_binary);
    h_check(h_run(h_args(t_binary,0,0,0,0,0)),42,"");t_checks=t_checks+1;
    // The common output writer protects aliases for shader outputs too.
    let source="examples/seta/shaders/triangle-vertex.seta";let original=h_sha(source);
    h_check(sh_compile(source,"wgsl",source),1,0);
    t_assert(h_equal(original,h_sha(source)),"shader source overwritten");
    let alias=h_join(t_work,"alias");h_ok(h_args("ln",t_fixture,alias,0,0,0));
    h_save(t_fixture,h_read(source));original=h_sha(t_fixture);
    h_check(sh_compile(t_fixture,"glsl",alias),1,0);
    t_assert(h_equal(original,h_sha(t_fixture)),"shader hardlink overwritten");
    let args=h_args(t_compiler,"--language","flex","--target","wgsl",source);h_add(args,"-o");h_add(args,t_binary);
    let p=h_check(h_run(args),1,0);t_assert(h_has(h_err(p),"require SetaScript source"),h_err(p));
    args=h_args(t_compiler,"--word-io","buffered","--target","glsl",source);h_add(args,"-o");h_add(args,t_binary);
    p=h_check(h_run(args),1,0);t_assert(h_has(h_err(p),"requires native FIR"),h_err(p));
    args=h_args(t_compiler,"--target","glsl","--target","wgsl",source);h_add(args,"-o");h_add(args,t_binary);
    p=h_check(h_run(args),1,0);t_assert(h_has(h_err(p),"choose only one compiler target"),h_err(p));
    return t_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
