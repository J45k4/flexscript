import "lib/build.flex";
import "lib/harness.flex";
global te_bun=0;
global te_frontend=0;
global te_language=0;
global te_memory=0;
global te_platform=0;
fn te_compile(source,target,out) {
    let args=h_args(t_compiler,0,0,0,0,0);
    if te_frontend {h_add(args,"--frontend");h_add(args,te_frontend);}if te_language {h_add(args,"--language");h_add(args,te_language);}
    if te_platform && !h_equal(target,"ir") {h_add(args,"--platform");h_add(args,te_platform);}
    if target {h_add(args,"--target");h_add(args,target);}
    h_add(args,source);h_add(args,"-o");h_add(args,out);h_ok(args);return 0;
}
fn te_wasm(module,expected) {
    let request=j_object();j_set(request,"module",j_string(module));let path=h_join(t_work,"wasm.json");j_save(path,request);
    let result=j_parse(h_out(h_ok(h_args(te_bun,"scripts/wasm-runner.js",path,0,0,0))));
    let message="frontend WebAssembly validation or execution failed";if j_get(result,"error") {message=j_s(result,"error");}
    t_assert(j_n(result,"valid") && !j_get(result,"error"),message);
    t_assert(h_equal(j_s(result,"result"),h_int(expected)),"frontend WebAssembly result");return 0;
}
fn te_routes(source,expected) {
    let args=h_args(t_compiler,"run","--interpret","--restricted",0,0);
    if te_frontend {h_add(args,"--frontend");h_add(args,te_frontend);}if te_language {h_add(args,"--language");h_add(args,te_language);}if te_memory {h_add(args,te_memory);}
    if te_platform {h_add(args,"--platform");h_add(args,te_platform);}h_add(args,source);
    h_check(h_run(args),expected,"");t_checks=t_checks+1;
    args=h_args(t_compiler,"run","--jit","--stats",0,0);
    if te_frontend {h_add(args,"--frontend");h_add(args,te_frontend);}if te_language {h_add(args,"--language");h_add(args,te_language);}if te_memory {h_add(args,te_memory);}
    if te_platform {h_add(args,h_cat("--platform=",te_platform));}h_add(args,source);
    let jit=h_run(args);h_check(jit,expected,"");
    t_assert(!h_has(h_err(jit),"JIT compilations: 0;"),"extension IR uses the existing JIT");
    te_compile(source,0,t_binary);h_check(h_run(h_args(t_binary,0,0,0,0,0)),expected,"");t_checks=t_checks+1;
    let module=h_join(t_work,"app.wasm");te_compile(source,"wasm32",module);te_wasm(module,expected);
    return 0;
}
fn te_program(text,expected) {h_save(t_fixture,text);te_routes(t_fixture,expected);return 0;}
fn te_bad(source,message) {
    let before=h_sha(t_binary);let args=h_args(t_compiler,0,0,0,0,0);
    if te_frontend {h_add(args,"--frontend");h_add(args,te_frontend);}else if te_language {h_add(args,"--language");h_add(args,te_language);}
    else {h_add(args,"--language");h_add(args,"seta");}
    h_add(args,source);h_add(args,"-o");h_add(args,t_binary);let p=h_run(args);h_check(p,1,0);
    t_assert(h_has(h_err(p),message),h_err(p));t_assert(t_location(h_err(p)),"frontend diagnostic location");
    t_assert(h_equal(before,h_sha(t_binary)),"frontend rejection changed output");return 0;
}
fn te_reject(text,message) {h_save(t_fixture,h_cat("plugin test v1 {}\n",text));te_bad(t_fixture,message);return 0;}
fn te_ir_bad(original,offset,value) {
    let size=load64(original+8);let previous=load64(original+offset);store64(original+offset,value);
    let path=h_join(t_work,"bad.fir");h_save_bytes(path,original,size,420);store64(original+offset,previous);let before=h_sha(t_binary);
    let p=h_run(h_args(t_compiler,"--language","ir",path,"-o",t_binary));h_check(p,1,0);
    t_assert(h_has(h_err(p),"invalid frontend IR"),h_err(p));t_assert(h_equal(before,h_sha(t_binary)),"malformed IR changed output");return 0;
}
// Read a bounded large IR directly, without the text helper's64MiB cap or
// geometric buffer reallocations for a maximum-state binary artifact.
fn te_ir_read(path) {
    let fd=syscall(2,path,0x80000,0,0,0,0);h_assert(fd>=0,"cannot read large IR");
    let stat=alloc(144);h_assert(syscall(5,fd,stat,0,0,0,0)==0,"cannot stat large IR");
    let size=load64(stat+48);h_assert(size>=64 && size<=268435456,"large IR read bound");
    let blob=alloc(size);h_assert(blob>=0,"cannot allocate large IR");let used=0;
    while used<size {let n=syscall(0,fd,blob+used,size-used,0,0,0);if n!=-4 {h_assert(n>0,"short large IR read");used=used+n;}}
    h_close(fd);return blob;
}
fn te_extension(body) {
    let path=h_join(t_work,"parser.flex");let sdk=h_real("compiler/extension-sdk.flex");
    h_save(path,h_cat3("import \"",sdk,h_cat3("\";fn frontend_compile(text,size,version,path){ir_init(text,size,path,version);",body,"}")));
    return path;
}
fn te_input(args,bytes,count) {
    let process=h_spawn(args,0,0);store64(process+56,bytes);store64(process+64,count);return h_wait(process);
}
fn te_state_io() {
    te_frontend=0;t_program("plugin test v1 {} state {count:i32=40 ready:bool=false} fn bump()->i32{state.count+=1 return state.count}fn main()->i32{state.ready=true let input=read_word() write_word(input) write_word(bump()) write_word(bump()) return state.ready ? 0 : 1}");
    let input=alloc(8);store64(input,0x1234567800000000);let expected=alloc(24);store64(expected,load64(input));store64(expected+8,41);store64(expected+16,42);
    let hex=h_hex(expected,24);let modes=h_args("--interpret","--jit",0,0,0,0);let i=0;
    while i<2 {
        let args=h_args(t_compiler,"run",h_at(modes,i),"--restricted","--allow-stdin",t_fixture);
        let p=te_input(args,input,8);h_check(p,0,0);t_assert(h_equal(h_hex(h_out(p),h_size(load64(p+16))),hex),"FIR2 VM state and word I/O");i=i+1;
    }
    let denied=h_run(h_args(t_compiler,"run","--restricted",t_fixture,0,0));h_check(denied,70,0);t_assert(h_has(h_err(denied),"capability denied"),"word input obeys VM stdin capability");
    te_compile(t_fixture,0,t_binary);let p=te_input(h_args(t_binary,0,0,0,0,0),input,8);h_check(p,0,0);
    t_assert(h_equal(h_hex(h_out(p),h_size(load64(p+16))),hex),"FIR2 native state and complete-word I/O");
    let module=h_join(t_work,"state.wasm");te_compile(t_fixture,"wasm32",module);let request=j_object();j_set(request,"module",j_string(module));j_set(request,"binary",j_bool(1));
    let words=j_array();j_push(words,j_string(h_int(load64(input))));j_set(request,"wordInput",words);let path=h_join(t_work,"words.json");j_save(path,request);
    let result=j_parse(h_out(h_ok(h_args(te_bun,"scripts/wasm-runner.js",path,0,0,0))));
    t_assert(j_n(result,"valid") && !j_get(result,"error"),"FIR2 Wasm executes");t_assert(h_equal(j_s(result,"stdoutHex"),hex),"FIR2 native/VM/Wasm byte parity");
    let artifact=h_join(t_work,"state.fir");te_compile(t_fixture,"ir",artifact);let original=h_read(artifact);
    t_assert(load64(original)==0x32524946 && load64(original+56)==2,"FIR2 serializes engine state");
    let replay=h_join(t_work,"state-copy.fir");let args=h_args(t_compiler,"--language","ir","--target","ir",artifact);h_add(args,"-o");h_add(args,replay);h_ok(args);
    t_assert(h_equal(h_sha(artifact),h_sha(replay)),"state relocation does not mutate serialized IR");
    te_ir_bad(original,56,2049);te_ir_bad(original,56,-1);te_ir_bad(original,48,-1);
    let code=load64(original+24);te_ir_bad(original,code+40,2048);
    te_reject("state {flag:bool=1} fn main()->i32{return 0}","boolean state initializer");
    te_reject("state {x:i32=1 x:i32=2} fn main()->i32{return 0}","duplicate engine state");
    te_reject("state {x:i32=1} fn main()->i32{state.x=false return 0}","type mismatch");
    te_reject("fn main()->i32{return state.missing}","unknown engine state");
    te_reject("fn main()->i32{return write_word(true)}","type mismatch");return 0;
}
fn te_array_trap(body) {
    t_program(h_cat3("plugin test v1 {} state {a:i32[3]=[1,2,3] guard:i32=99} fn bad(i:i32)->i32{",body,"} fn main()->i32{return bad(read_word())}"));
    return te_index_traps();
}
fn te_index_traps() {
    te_compile(t_fixture,0,t_binary);let module=h_join(t_work,"trap.wasm");te_compile(t_fixture,"wasm32",module);
    let indices=h_args("-1","3","4294967296","9223372036854775807",0,0);let i=0;
    while i<h_count(indices) {
        let input=alloc(8);let index=-1;if i==1 {index=3;}else if i==2 {index=4294967296;}else if i==3 {index=9223372036854775807;}store64(input,index);
        let args=h_args(t_compiler,"run","--interpret","--restricted","--allow-stdin",t_fixture);
        let p=te_input(args,input,8);h_check(p,70,0);t_assert(h_has(h_err(p),"memory"),"interpreter checked array trap");
        args=h_args(t_compiler,"run","--jit","--stats","--restricted","--allow-stdin");h_add(args,t_fixture);
        p=te_input(args,input,8);h_check(p,70,0);t_assert(!h_has(h_err(p),"JIT compilations: 0;"),"bounds tested in real JIT code");
        p=te_input(h_args(t_binary,0,0,0,0,0),input,8);t_assert(h_status(p)==-4,"native bounds trap is SIGILL, not a memory fault");
        let request=j_object();j_set(request,"module",j_string(module));let words=j_array();j_push(words,j_string(h_at(indices,i)));j_set(request,"wordInput",words);
        let path=h_join(t_work,"array-trap.json");j_save(path,request);
        let result=j_parse(h_out(h_ok(h_args(te_bun,"scripts/wasm-runner.js",path,0,0,0))));t_assert(j_n(result,"trap"),"Wasm checked array trap");i=i+1;
    }return 0;
}
fn te_arrays() {
    te_frontend=0;
    te_program("plugin test v1 {} state {a:i32[10000]=0 b:i32[3]=[4,5,6] flags:bool[2]=[true,false] calls:i32=0} fn idx()->i32{state.calls+=1 return 9999} fn add(i:i32)->i32{state.a[i]+=state.b[1] return state.a[i]} fn main()->i32{for i in 0..8 {add(9999)} state.a[idx()]+=5 state.flags[1]=true return state.flags[0] and state.flags[1] and state.calls==1 ? state.a[9999]-3 : 0}",42);
    let artifact=h_join(t_work,"array.fir");te_compile(t_fixture,"ir",artifact);let original=h_read(artifact);
    t_assert(load64(original)==0x33524946 && load64(original+56)==10006,"FIR3 initialized large tables");
    let code_size=load64(original+32);t_assert(code_size<8192,"indexed code size is independent of array capacity");
    let copy=h_join(t_work,"array-copy.fir");let args=h_args(t_compiler,"--language","ir","--target","ir",artifact);h_add(args,"-o");h_add(args,copy);h_ok(args);
    t_assert(h_equal(h_sha(artifact),h_sha(copy)),"FIR3 saved IR remains unrelocated");
    let code=load64(original+24);let pc=0;let access=-1;
    while pc<code_size {if load64(original+code+pc)==21 {access=code+pc;}pc=pc+16;}
    t_assert(access>=0,"FIR3 direct indexed opcode");
    te_ir_bad(original,access+8,0);te_ir_bad(original,access+8,(10007<<32));te_ir_bad(original,access+8,(3<<32)|10005);
    te_ir_bad(original,56,262145);te_ir_bad(original,0,0x32524946);
    te_language="ir";te_routes(artifact,42);te_language=0;
    te_frontend="examples/extensions/seta.flex";te_compile(t_fixture,"ir",copy);
    t_assert(h_equal(h_sha(artifact),h_sha(copy)),"FIR3 external and bundled frontends agree");te_frontend=0;
    let modes=h_args("--interpret","--jit",0,0,0,0);let m=0;let bad=h_join(t_work,"bad.fir");
    while m<2 {h_check(h_run(h_args(t_compiler,"run",h_at(modes,m),"--language","ir",bad)),1,0);m=m+1;}
    args=h_args(t_compiler,"--target","wasm32","--language","ir",bad);h_add(args,"-o");h_add(args,copy);h_check(h_run(args),1,0);
    // Each Wasm module owns its tables. Exports retain state across calls.
    t_program("plugin test v1 {} state {a:i32[3]=[4,5,6]} fn bump()->i32{state.a[1]+=1 return state.a[1]} fn main()->i32{return bump()}");
    let module=h_join(t_work,"isolation.wasm");te_compile(t_fixture,"wasm32",module);let request=j_object();j_set(request,"module",j_string(module));
    let calls=j_array();let i=0;while i<3 {let call=j_object();j_set(call,"name",j_string("bump"));j_set(call,"instance",j_int(i==2));j_push(calls,call);i=i+1;}j_set(request,"calls",calls);
    let path=h_join(t_work,"isolation.json");j_save(path,request);let result=j_parse(h_out(h_ok(h_args(te_bun,"scripts/wasm-runner.js",path,0,0,0))));
    let values=j_get(result,"values");t_assert(h_equal(j_value(j_at(values,0)),"6") && h_equal(j_value(j_at(values,1)),"7") && h_equal(j_value(j_at(values,2)),"6"),"Wasm initialized table state is isolated");
    te_reject("state {a:i32[0]=0} fn main()->i32{return 0}","array span");
    te_reject("state {a:i32[16777217]=0} fn main()->i32{return 0}","array span");
    te_reject("state {a:i32[2]=[1]} fn main()->i32{return 0}","unexpected SetaScript token");
    te_reject("state {a:i32[2]=[1,2,3]} fn main()->i32{return 0}","unexpected SetaScript token");
    te_reject("state {a:bool[2]=[true,1]} fn main()->i32{return 0}","boolean state initializer");
    te_reject("state {a:i32[2]=0} fn main()->i32{return state.a[false]}","type mismatch");
    te_reject("state {a:i32[2]=0} fn main()->i32{state.a[0]=true return 0}","type mismatch");
    te_reject("state {a:i32[2]=0} fn main()->i32{return state.a}","unexpected SetaScript token");
    te_array_trap("return state.a[i]");te_array_trap("state.a[i]=44 return 0");return 0;
}
// FIR4 keeps the old profiles bounded while permitting complete world tables.
fn te_world_tables() {
    te_frontend=0;
    te_program("plugin test v1 {} state {a:i32[1048575]=0 guard:i32=99} fn main()->i32{state.a[1048574]=42 return state.guard==99 ? state.a[1048574] : 1}",42);
    let artifact=h_join(t_work,"world.fir");te_compile(t_fixture,"ir",artifact);let original=h_read(artifact);
    t_assert(load64(original)==0x34524946 && load64(original+56)==1048576,"FIR4 one-million-word state");
    t_assert(load64(original+8)>4194304 && load64(original+32)<8192,"FIR4 large data has bounded code");
    te_ir_bad(original,0,0x33524946);te_ir_bad(original,56,1048577);te_ir_bad(original,56,-1);
    let code=load64(original+24);let pc=0;let access=-1;
    while pc<load64(original+32) {if load64(original+code+pc)==21 {access=code+pc;}pc=pc+16;}
    t_assert(access>=0,"FIR4 direct indexed opcode");
    te_ir_bad(original,access+8,0);te_ir_bad(original,access+8,(1048577<<32));te_ir_bad(original,access+8,(3<<32)|1048575);
    te_language="ir";te_routes(artifact,42);te_language=0;
    let copy=h_join(t_work,"world-copy.fir");
    // Direct IR copying uses the IR language selector explicitly.
    te_language="ir";te_compile(artifact,"ir",copy);te_language=0;
    t_assert(h_equal(h_sha(artifact),h_sha(copy)),"FIR4 serialization remains unrelocated");
    te_frontend="examples/extensions/seta.flex";te_compile(t_fixture,"ir",copy);te_frontend=0;
    t_assert(h_equal(h_sha(artifact),h_sha(copy)),"FIR4 bundled and isolated external frontend agree");
    let args=h_args(t_compiler,"run","--interpret","--restricted","--memory=4m",t_fixture);
    let p=h_run(args);h_check(p,1,0);t_assert(h_has(h_err(p),"IR state exceeds VM memory"),"FIR4 respects explicit guest memory budget");
    te_reject("state {a:i32[16777216]=0 b:i32=1} fn main()->i32{return 0}","too many IR state words");
    return 0;
}
fn te_complete_scene_tables() {
    te_frontend=0;te_memory="--memory=32m";
    te_program("plugin test v1 {} state {a:i32[2097148]=0 b:i32[3]=[4,5,6] guard:i32=99} fn main()->i32{state.a[2097147]=state.b[1]*8+2 return state.guard==99 ? state.a[2097147] : 1}",42);
    let artifact=h_join(t_work,"scene.fir");te_compile(t_fixture,"ir",artifact);let original=h_read(artifact);
    t_assert(load64(original)==0x35524946 && load64(original+56)==2097152,"FIR5 two-million-word state");
    t_assert(load64(original+8)>16777216 && load64(original+32)<8192,"FIR5 large data remains constant-size indexed code");
    te_ir_bad(original,0,0x34524946);te_ir_bad(original,0,0x33524946);te_ir_bad(original,56,2097153);te_ir_bad(original,56,-1);
    let code=load64(original+24);let pc=0;let access=-1;
    while pc<load64(original+32) {if load64(original+code+pc)==21 {access=code+pc;}pc=pc+16;}
    t_assert(access>=0,"FIR5 checked indexed opcode");
    te_ir_bad(original,access+8,0);te_ir_bad(original,access+8,(2097153<<32));te_ir_bad(original,access+8,(3<<32)|2097151);
    te_language="ir";te_routes(artifact,42);te_language=0;
    let copy=h_join(t_work,"scene-copy.fir");te_language="ir";te_compile(artifact,"ir",copy);te_language=0;
    t_assert(h_equal(h_sha(artifact),h_sha(copy)),"FIR5 serialized replay remains unrelocated");
    te_frontend="examples/extensions/seta.flex";te_compile(t_fixture,"ir",copy);te_frontend=0;
    t_assert(h_equal(h_sha(artifact),h_sha(copy)),"FIR5 bundled and restricted external frontend agree");
    let p=h_run(h_args(t_compiler,"run","--interpret","--restricted",t_fixture,0));h_check(p,1,0);
    t_assert(h_has(h_err(p),"IR state exceeds VM memory"),"FIR5 preserves default16MiB application budget");
    te_memory=0;
    te_reject("state {a:i32[16777217]=0} fn main()->i32{return 0}","invalid state array span");
    let source=h_cat(h_repeat(" ",16777216),"plugin test v1 {} fn main()->i32{return 42}");
    t_program(source);te_compile(t_fixture,0,t_binary);h_check(h_run(h_args(t_binary,0,0,0,0,0)),42,"");t_checks=t_checks+1;
    te_frontend="examples/extensions/seta.flex";te_compile(t_fixture,0,t_binary);te_frontend=0;h_check(h_run(h_args(t_binary,0,0,0,0,0)),42,"");t_checks=t_checks+1;
    te_frontend="examples/extensions/seta.flex";t_program(h_repeat(" ",33554432));te_bad(t_fixture,"frontend source must be smaller than 32 MiB");te_frontend=0;
    return 0;
}
// FIR6 extends instruction capacity without relaxing any old artifact profile.
fn te_large_code() {
    te_frontend=0;
    let functions="";let calls="";let f=0;while f<14 {functions=h_cat(functions,h_cat3("fn f",h_int(f),h_cat3("()->i32{let n=0 ",h_repeat("n+=1 ",1000),"return n}")));calls=h_cat(calls,h_cat3("n+=f",h_int(f),"() "));f=f+1;}
    te_program(h_cat3("plugin test v1 {} state {a:i32[3]=[4,5,6]} ",functions,h_cat3("fn main()->i32{let n=0 ",calls,"state.a[1]=n-13958 return state.a[1]}")),42);
    let artifact=h_join(t_work,"large-code.fir");te_compile(t_fixture,"ir",artifact);let original=h_read(artifact);
    t_assert(load64(original)==0x36524946 && load64(original+32)>1048576 && load64(original+32)<4194304,"FIR6 bundled source crosses the old instruction limit");
    t_assert(load64(original+56)==3,"FIR6 retains initialized indexed state");
    te_language="ir";te_routes(artifact,42);te_language=0;
    let copy=h_join(t_work,"large-code-copy.fir");te_language="ir";te_compile(artifact,"ir",copy);te_language=0;
    t_assert(h_equal(h_sha(artifact),h_sha(copy)),"FIR6 serialized replay remains unrelocated");
    te_frontend="examples/extensions/seta.flex";te_compile(t_fixture,"ir",copy);te_frontend=0;
    t_assert(h_equal(h_sha(artifact),h_sha(copy)),"FIR6 bundled and restricted external frontend agree");
    let profile=0;while profile<5 {te_ir_bad(original,0,0x31524946+profile*16777216);profile=profile+1;}
    te_ir_bad(original,32,16777232);te_ir_bad(original,56,16777217);
    let code=load64(original+24);te_ir_bad(original,code+32,17);
    te_ir_bad(original,code+32,10);let branch=h_read(artifact);store64(branch+code+32,10);te_ir_bad(branch,code+40,load64(original+32));
    te_memory="--memory=32m";
    te_program("plugin test v1 {} state {a:i32[2097153]=0} fn main()->i32{state.a[2097152]=42 return state.a[2097152]}",42);
    let state_artifact=h_join(t_work,"large-state.fir");te_compile(t_fixture,"ir",state_artifact);let state_blob=h_read(state_artifact);
    t_assert(load64(state_blob)==0x36524946 && load64(state_blob+32)<1048576 && load64(state_blob+56)==2097153,"FIR6 selects larger state independently of larger code");
    te_ir_bad(state_blob,0,0x35524946);te_memory=0;
    // The SDK admits exactly16MiB and rejects the very next instruction before
    // a write. Append state after code to ensure profile6 cannot become5 again.
    te_frontend=te_extension("ir_begin(\"answer\",6,0);ir_emit(1,16777215);ir_emit(21,16777216<<32);ir_emit(9,0);ir_end(0);ir_begin(\"main\",4,0);while ir_code_size<16777184 {ir_emit(1,0);}ir_emit(8,0);ir_emit(9,0);ir_end(0);let i=0;while i<16777216 {let value=0;if i==16777215 {value=42;}ir_state_word(value);i=i+1;}return ir_finish();");
    // Generate the maximum SDK artifact natively: an external frontend may
    // legitimately exhaust its unchanged60s/fuel quota before filling64MiB.
    let generator=te_frontend;te_frontend=0;
    h_save(generator,h_cat(h_read(generator),"\nfn main(argc,argv){let blob=frontend_compile(\"\",0,1,\"sdk-boundary\");let fd=syscall(2,load64(argv+8),577,420,0,0,0);if fd<0{return 1;}let size=load64(blob+8);while size>0{let n=syscall(1,fd,blob,size,0,0,0);if n<=0{return 1;}blob=blob+n;size=size-n;}syscall(3,fd,0,0,0,0,0);return 0;}"));
    let generator_binary=h_join(t_work,"sdk-generator");te_compile(generator,0,generator_binary);
    let maximum=h_join(t_work,"maximum-code.fir");h_ok(h_args(generator_binary,maximum,0,0,0,0));
    original=te_ir_read(maximum);
    t_assert(load64(original)==0x36524946 && load64(original+32)==16777216 && load64(original+56)==16777216 && load64(original+8)<268435456,"FIR6 exact code and state boundaries fit the bounded artifact budget");
    te_memory="--memory=256m";te_language="ir";te_routes(maximum,42);te_language=0;te_memory=0;
    let p=h_run(h_args(t_compiler,"run","--interpret","--restricted","--language=ir",maximum));h_check(p,1,0);
    t_assert(h_has(h_err(p),"IR state exceeds VM memory"),"FIR6 preserves the default16MiB application budget");
    // Keep a small valid output as the rejection sentinel instead of hashing
    // the64MiB application repeatedly through the text/file helper.
    te_compile("examples/seta/policy.seta",0,t_binary);
    te_ir_bad(original,32,16777232);te_ir_bad(original,56,16777217);te_ir_bad(original,8,268435457);
    let access=load64(original+24)+48;
    te_ir_bad(original,access+8,0);te_ir_bad(original,access+8,(16777217<<32));te_ir_bad(original,access+8,(3<<32)|16777215);
    te_frontend=te_extension("ir_begin(\"main\",4,0);while ir_code_size<16777216 {ir_emit(1,0);}ir_emit(1,0);return ir_finish();");
    te_bad("examples/extensions/answer.postfix","frontend IR exceeds 16 MiB");te_frontend=0;
    return te_large_world_state();
}
// Setaworld-sized state (about nine million words) exceeds the former
// 8,388,608-word cap and runs on every route; the image scales with use.
fn te_large_world_state() {
    te_frontend=0;te_memory="--memory=80m";
    te_program("plugin test v1 {} state {a:i32[9000000]=0 b:i32[3]=[4,5,6] guard:i32=99} fn main()->i32{state.a[8999999]=state.b[1]*8+2 return state.guard==99 ? state.a[8999999] : 1}",42);
    te_compile(t_fixture,0,t_binary);let stat=alloc(144);t_assert(syscall(4,t_binary,stat,0,0,0,0)==0 && load64(stat+48)>72000000 && load64(stat+48)<80000000,"native image follows the declared state, not the cap");
    let artifact=h_join(t_work,"world-state.fir");te_compile(t_fixture,"ir",artifact);let original=te_ir_read(artifact);
    t_assert(load64(original)==0x36524946 && load64(original+56)==9000004,"FIR6 nine-million-word state");
    te_language="ir";te_routes(artifact,42);te_language=0;
    let p=h_run(h_args(t_compiler,"run","--interpret","--restricted","--memory=64m",t_fixture));h_check(p,1,0);
    t_assert(h_has(h_err(p),"IR state exceeds VM memory"),"large state still respects the application memory budget");
    te_memory=0;return 0;
}
fn te_function_graphs() {
    te_frontend=0;
    let funcs="";let k=0;while k<1022 {funcs=h_cat3(funcs,"fn f",h_cat3(h_int(k),"()->i32{return 42} ",""));k=k+1;}
    funcs=h_cat(funcs,"fn f1022(value:i32)->i32{return value} ");
    let wide="fn main()->i32{let sum=0 ";k=0;while k<1022 {wide=h_cat3(wide,"sum+=f",h_cat3(h_int(k),"() ",""));k=k+1;}
    wide=h_cat(wide,"return sum==42924 ? f1022(42) : 0}");
    te_program(h_cat3("plugin test v1 {} ",funcs,wide),42);
    let artifact=h_join(t_work,"wide.fir");te_compile(t_fixture,"ir",artifact);
    let original=h_read(artifact);t_assert(load64(original+16)==1024,"1024-function Seta graph is serialized");
    te_language="ir";te_routes(artifact,42);te_language=0;
    let copy=h_join(t_work,"wide-external.fir");te_frontend="examples/extensions/seta.flex";
    te_routes(t_fixture,42);te_compile(t_fixture,"ir",copy);te_frontend=0;
    t_assert(h_equal(h_sha(artifact),h_sha(copy)),"maximum-width bundled/external IR equality");
    let chain="plugin test v1 {} ";k=0;while k<1023 {let body="return 42";if k<1022 {body=h_cat3("return f",h_int(k+1),"()");}chain=h_cat3(chain,"fn f",h_cat3(h_int(k),"()->i32{",h_cat(body,"} ")));k=k+1;}
    te_program(h_cat(chain,"fn main()->i32{return f0()}"),42);
    artifact=h_join(t_work,"chain.fir");te_compile(t_fixture,"ir",artifact);
    te_language="ir";te_routes(artifact,42);te_language=0;
    te_frontend="examples/extensions/seta.flex";te_routes(t_fixture,42);te_compile(t_fixture,"ir",copy);te_frontend=0;
    t_assert(h_equal(h_sha(artifact),h_sha(copy)),"maximum-depth bundled/external IR equality");
    let direct=h_cat(h_replace(funcs,"fn f1022(value:i32)->i32{return value}","fn f1022(value:i32)->i32{return f1022(value)}"),"fn main()->i32{return f1022(42)}");
    te_reject(direct,"recursion");
    let mutual=h_cat(h_replace(funcs,"fn f1022(value:i32)->i32{return value}","fn f1022(value:i32)->i32{return main()}"),"fn main()->i32{return f1022(42)}");
    te_reject(mutual,"recursion");
    let last=h_cat(funcs,"fn main()->i32{return main()}");te_reject(last,"recursion");
    let wrong=h_cat(funcs,"fn main()->i32{return f1022(true)}");te_reject(wrong,"type mismatch");
    te_frontend="examples/extensions/seta.flex";te_reject(direct,"recursion");te_reject(mutual,"recursion");te_reject(last,"recursion");te_reject(wrong,"type mismatch");te_frontend=0;
    return 0;
}
// SetaScript `extern fn` bodies come from trusted --platform Flexscript modules
// on native, interpreter, JIT, Wasm and saved-FIR routes.
fn te_platform_bad(source,platform,message) {
    let before=h_sha(t_binary);let args=h_args(t_compiler,0,0,0,0,0);
    if platform {h_add(args,"--platform");h_add(args,platform);}h_add(args,source);h_add(args,"-o");h_add(args,t_binary);
    let p=h_run(args);h_check(p,1,0);t_assert(h_has(h_err(p),message),h_err(p));
    t_assert(h_equal(before,h_sha(t_binary)),"rejected platform link changed output");return 0;
}
fn te_platform_link() {
    te_frontend=0;let platform=h_join(t_work,"platform.flex");let helper=h_join(t_work,"platform-helper.flex");
    // Imports, globals, alloc/load/store and calls back into SetaScript.
    h_save(helper,"global calls=0;\nfn helper_scale(x){calls=calls+1;let p=alloc(16);store64(p,x);store64(p+8,calls);return load64(p)*10+load64(p+8);}\n");
    h_save(platform,h_cat3("import \"",helper,"\";\nfn mix(a,b){return helper_scale(a)+b+twice(calls);}\nfn odd(a){return (a&1)*7;}\nfn wide(){return 9223372036854775807;}\n"));
    // mix(3,4)=37; odd() returns 7 and is normalized to true; 5+10137-10096=46.
    let program="plugin test v1 {}\nstate {count:i32=5}\nextern fn mix(a:i32,b:i32)->i32;\nextern fn odd(a:i32)->bool\nextern fn wide()->i32\nfn twice(x:i32)->i32{return x*2}\nfn main()->i32{let total=mix(3,4) if odd(7) {total+=100} if odd(8) {total+=1000} if odd(7)==true {total+=10000} if wide()+1>=0 {return 1} state.count+=total return state.count-10096}\n";
    h_save(t_fixture,program);te_platform=platform;te_routes(t_fixture,46);
    let artifact=h_join(t_work,"platform.fir");te_compile(t_fixture,"ir",artifact);
    let original=h_read(artifact);t_assert(load64(original+64+64*2+40)==1 && !load64(original+64+64*3+40),"FIR header marks platform imports");
    te_language="ir";te_routes(artifact,46);te_language=0;
    let external=h_join(t_work,"platform-external.fir");te_frontend="examples/extensions/seta.flex";te_routes(t_fixture,46);te_compile(t_fixture,"ir",external);te_frontend=0;
    t_assert(h_equal(h_sha(artifact),h_sha(external)),"bundled/external platform-import IR identity");
    te_platform=0;
    // An import stub must stay canonical; other header words remain reserved.
    te_ir_bad(original,64+64*2+40,2);te_ir_bad(original,64+64*3+40,1);
    // The SetaScript restrictions stay; the trusted module supplies the rest.
    te_platform_bad(t_fixture,0,"extern functions require a --platform module");
    let p=h_run(h_args(t_compiler,"--language","ir",artifact,"-o",t_binary));h_check(p,1,0);t_assert(h_has(h_err(p),"extern functions require a --platform module"),h_err(p));
    let partial=h_join(t_work,"partial.flex");h_save(partial,"fn mix(a,b){return a+b;}\nfn odd(a){return 0;}\n");
    te_platform_bad(t_fixture,partial,"extern function wide has no --platform definition");
    h_save(partial,"fn mix(a){return a;}\nfn odd(a){return 0;}\nfn wide(){return 0;}\n");
    te_platform_bad(t_fixture,partial,"extern function mix has a different parameter count");
    h_save(partial,"fn mix(a,b){return a+b;}\nfn odd(a){return 0;}\nfn wide(){return 0;}\nfn twice(x){return x;}\n");
    te_platform_bad(t_fixture,partial,"duplicate function");
    let args=h_args(t_compiler,"--platform",partial,"--target","wasm32",t_fixture);h_add(args,"-o");h_add(args,t_binary);
    p=h_run(args);h_check(p,1,0);t_assert(h_has(h_err(p),"duplicate function"),h_err(p));
    let flex=h_join(t_work,"plain.flex");h_save(flex,"fn main(){return 0;}\n");
    te_platform_bad(flex,partial,"--platform requires SetaScript, FIR or frontend input");
    args=h_args(t_compiler,"--platform",platform,"--target","ir",t_fixture);h_add(args,"-o");h_add(args,t_binary);
    p=h_run(args);h_check(p,1,0);t_assert(h_has(h_err(p),"--platform supports native, VM, Wasm and ESP32 output"),h_err(p));
    te_reject("extern fn main()->i32;","main cannot be extern");
    te_reject("extern fn f()->i32 {return 1} fn main()->i32{return 0}","expected SetaScript fn, actor or message");
    te_reject("fn main()->i32{return syscall(60,0,0,0,0,0,0)}","host calls are not supported");
    // Trusted code still runs under the VM capability policy it is linked into.
    h_save(partial,"fn mix(a,b){return syscall(39,0,0,0,0,0,0);}\nfn odd(a){return 0;}\nfn wide(){return 0;}\n");
    h_save(t_fixture,program);p=h_run(h_args(t_compiler,"run","--restricted","--platform",partial,t_fixture));h_check(p,70,0);t_assert(h_has(h_err(p),"capability denied"),h_err(p));
    // Platform functions extend the shared table past FIR's 4,096-function
    // bound: 4,000 SetaScript functions plus 2,001 platform functions.
    let funcs="";let k=0;while k<4000 {funcs=h_cat3(funcs,"fn s",h_cat3(h_int(k),"()->i32{return 1} ",""));k=k+1;}
    let natives="";k=0;while k<2000 {natives=h_cat3(natives,"fn p",h_cat3(h_int(k),"(x){return x+1;}\n",""));k=k+1;}
    h_save(platform,h_cat(natives,"fn last(x){return p1999(x)+s3999();}\n"));
    h_save(t_fixture,h_cat3("plugin test v1 {} extern fn last(x:i32)->i32 ",funcs,"fn main()->i32{return last(39)+s0()}"));
    te_platform=platform;te_routes(t_fixture,42);te_platform=0;
    return 0;
}
// Bundled SetaScript source can carry generated model tables beyond32MiB,
// while the64MiB transport boundary still rejects without replacing output.
fn te_large_source() {
    let path=h_join(t_work,"large-source.seta");let count=33554432+1024;
    let padding=alloc(count+1);let i=0;while i<count {store8(padding+i,32);i=i+1;}store8(padding+count,0);
    h_save(path,h_cat("plugin test v1 {}\nfn main()->i32 {return 42}\n",padding));
    te_routes(path,42);
    let large=alloc(67108864);i=0;while i<67108864 {store8(large+i,32);i=i+1;}
    h_save_bytes(path,large,67108864,420);
    te_bad(path,"SetaScript source must be smaller than 64 MiB");return 0;
}
// SetaScript imports: relative, named (FLEXSCRIPT_LIB), nested, diamond and
// cyclic graphs compile once each, in deterministic dependency-first order.
fn te_import_bad(path,message,location) {
    let before=h_sha(t_binary);let p=h_run(h_args(t_compiler,"--language","seta",path,"-o",t_binary));h_check(p,1,0);
    t_assert(h_has(h_err(p),message) && h_has(h_err(p),location),h_err(p));
    t_assert(h_equal(before,h_sha(t_binary)),"rejected SetaScript import changed output");return 0;
}
fn te_imports() {
    te_frontend=0;let root=h_join(t_work,"imports");let lib=h_join(root,"lib");let named=h_join(t_work,"seta-libs");
    h_mkdir(lib);h_mkdir(h_join(named,"shapes"));let original=h_getenv("FLEXSCRIPT_LIB");
    let main=h_join(root,"main.seta");
    h_save(main,"plugin test v1 {}\nimport \"lib/a.seta\"\nimport \"lib/b.seta\";\nimport \"shapes/area\"\nstate {base:i32=2}\nfn main()->i32{return a()+b()+area(state.base)+5}\n");
    h_save(h_join(lib,"a.seta"),"import \"common.seta\"\nimport \"b.seta\"\nimport \"../main.seta\"\nfn a()->i32{return common()+10}\n");
    h_save(h_join(lib,"b.seta"),"import \"./common.seta\"\nfn b()->i32{return common()*2}\n");
    h_save(h_join(lib,"common.seta"),"state {counter:i32=5}\nfn common()->i32{return state.counter}\n");
    h_save(h_join(named,"shapes/area.seta"),"fn area(x:i32)->i32{return x*6}\n");
    h_setenv("FLEXSCRIPT_LIB",named);te_routes(main,42);
    // Dependency-first include order equals one hand-concatenated file.
    let joined=h_join(t_work,"joined.seta");
    h_save(joined,"plugin test v1 {}\nstate {counter:i32=5 base:i32=2}\nfn common()->i32{return state.counter}\nfn b()->i32{return common()*2}\nfn a()->i32{return common()+10}\nfn area(x:i32)->i32{return x*6}\nfn main()->i32{return a()+b()+area(state.base)+5}\n");
    let imported=h_join(t_work,"imported.fir");let concatenated=h_join(t_work,"joined.fir");
    te_compile(main,"ir",imported);te_compile(joined,"ir",concatenated);
    t_assert(h_equal(h_sha(imported),h_sha(concatenated)),"SetaScript import graph IR equals its concatenation");
    // Local files win over a library of the same name.
    h_mkdir(h_join(named,"lib"));h_save(h_join(named,"lib/a.seta"),"fn a()->i32{return 0}\n");te_compile(main,"ir",imported);
    t_assert(h_equal(h_sha(imported),h_sha(concatenated)),"relative SetaScript import wins over a library");
    h_setenv("FLEXSCRIPT_LIB",h_join(t_work,"empty-libs"));
    te_import_bad(main,"cannot find SetaScript import \"shapes/area\"","main.seta:4:8: error");
    h_setenv("FLEXSCRIPT_LIB",named);
    h_save(h_join(lib,"missing.seta"),"plugin test v1 {}\nimport \"absent/file.seta\"\nfn main()->i32{return 0}\n");
    te_import_bad(h_join(lib,"missing.seta"),"cannot find SetaScript import \"absent/file.seta\"","missing.seta:2:8: error");
    h_save(h_join(lib,"broken.seta"),"fn helper()->i32{return 1}\nfn broken()->i32{\n    while true {}\n    return 0\n}\n");
    h_save(h_join(root,"uses-broken.seta"),"plugin test v1 {}\nimport \"lib/broken.seta\"\nfn main()->i32{return broken()}\n");
    te_import_bad(h_join(root,"uses-broken.seta"),"unbounded while loops","lib/broken.seta:3:5: error");
    h_save(h_join(lib,"header.seta"),"plugin other v1 {}\nfn other()->i32{return 1}\n");
    h_save(h_join(root,"uses-header.seta"),"plugin test v1 {}\nimport \"lib/header.seta\"\nfn main()->i32{return other()}\n");
    te_import_bad(h_join(root,"uses-header.seta"),"cannot declare a plugin header","lib/header.seta:1:1: error");
    h_save(h_join(root,"late.seta"),"plugin test v1 {}\nfn main()->i32{return 0}\nimport \"lib/b.seta\"\n");
    te_import_bad(h_join(root,"late.seta"),"imports must precede state and functions","late.seta:3:1: error");
    h_save(h_join(root,"duplicate.seta"),"plugin test v1 {}\nimport \"lib/common.seta\"\nfn common()->i32{return 1}\nfn main()->i32{return common()}\n");
    te_import_bad(h_join(root,"duplicate.seta"),"duplicate SetaScript function","duplicate.seta:3:4: error");
    h_save(h_join(root,"unquoted.seta"),"plugin test v1 {}\nimport lib\nfn main()->i32{return 0}\n");
    te_import_bad(h_join(root,"unquoted.seta"),"expected quoted SetaScript import path","unquoted.seta:2:8: error");
    // An invalid imported main is reported at its own definition.
    h_save(h_join(lib,"bad-main.seta"),"\n\nfn main(x:i32)->i32{return x}\n");h_save(h_join(lib,"bool-main.seta"),"\n\nfn main()->bool{return true}\n");
    h_save(h_join(root,"uses-bad-main.seta"),"plugin test v1 {}\nimport \"lib/bad-main.seta\"\n");h_save(h_join(root,"uses-bool-main.seta"),"plugin test v1 {}\nimport \"lib/bool-main.seta\"\n");
    te_import_bad(h_join(root,"uses-bad-main.seta"),"main must take no parameters and return i32",h_cat(lib,"/bad-main.seta:3:4: error"));
    te_import_bad(h_join(root,"uses-bool-main.seta"),"main must take no parameters and return i32",h_cat(lib,"/bool-main.seta:3:4: error"));
    // The restricted external frontend has no file access and says so.
    te_frontend="examples/extensions/seta.flex";te_bad(main,"imports require the bundled compiler frontend");te_frontend=0;
    // The 16,384-function bound covers every imported file.
    let many_buffer=h_buffer();let k=0;while k<16384 {h_text(many_buffer,h_cat3("fn g",h_int(k),"()->i32{return 1} "));k=k+1;}let many=h_data(many_buffer);
    h_save(h_join(lib,"many.seta"),many);h_save(h_join(root,"many.seta"),"plugin test v1 {}\nimport \"lib/many.seta\"\nfn main()->i32{return 0}\n");
    te_import_bad(h_join(root,"many.seta"),"too many SetaScript functions","many.seta:3:4: error");
    // The 64 MiB SetaScript source bound is shared by the entry and its imports.
    let count=34603008;let padding=alloc(count+1);let i=0;while i<count {store8(padding+i,32);i=i+1;}store8(padding+count,0);
    h_save(h_join(lib,"pad1.seta"),h_cat("fn p1()->i32{return 1}\n",padding));h_save(h_join(lib,"pad2.seta"),h_cat("fn p2()->i32{return 2}\n",padding));
    h_save(h_join(root,"large.seta"),"plugin test v1 {}\nimport \"lib/pad1.seta\"\nimport \"lib/pad2.seta\"\nfn main()->i32{return p1()+p2()}\n");
    te_import_bad(h_join(root,"large.seta"),"SetaScript source must be smaller than 64 MiB","large.seta:3:8: error");
    h_save(h_join(lib,"pad2.seta"),"fn p2()->i32{return 41}\n");te_routes(h_join(root,"large.seta"),42);
    te_routes("examples/seta/imports/game.seta",42);
    h_setenv("FLEXSCRIPT_LIB",original);return 0;
}
fn te_actors() {
    let source="examples/seta/actors.seta";let artifact=h_join(t_work,"actors.fir");
    let external=h_join(t_work,"external-actors.fir");
    te_routes(source,42);te_compile(source,"ir",artifact);
    te_language="ir";te_routes(artifact,42);te_language=0;
    te_frontend="examples/extensions/seta.flex";te_compile(source,"ir",external);
    t_assert(h_equal(h_sha(artifact),h_sha(external)),"external and bundled actor IR identity");
    te_routes(source,42);te_frontend=0;
    // Both kinds of declarations can refer forward, including across imports.
    let entry=h_join(t_work,"actor-main.seta");let lib=h_join(t_work,"actor-lib.seta");
    h_save(lib,"actor Relay {\n  on start(to) { send to.add(21) send to.add(21) }\n}\n");
    h_save(entry,"plugin test v1 {}\nimport \"actor-lib.seta\"\nmessage start(target:Handle<Score>)\nactor Score { state { pub value=0 } on add(n:i32){value+=n} message add(amount:i32) }\nfn main()->i32{send Relay.start(Score) deliver(Relay) deliver(Score) return Score.value}");
    te_routes(entry,42);
    h_save(lib,"actor Relay {\n  on start(a,b) {}\n}\n");
    te_import_bad(entry,"handler argument count","actor-lib.seta:2:6: error");
    h_save(lib,"actor Relay {\n  on start(to) {\n    while true {}\n  }\n}\n");
    te_import_bad(entry,"unbounded while loops","actor-lib.seta:3:5: error");
    // Interleaved tags, a wraparound while delivering and explicit lifetimes.
    let lifetime=h_buffer();
    h_text(lifetime,"plugin test v1 {} state {saved:i32=0}\n");
    h_text(lifetime,"actor Meter[3] inbox 4 {\n");
    h_text(lifetime,"  state {pub n=1}\n");
    h_text(lifetime,"  on spawned {n+=id}\n");
    h_text(lifetime,"  on despawning {state.saved+=n}\n");
    h_text(lifetime,"  message add(value:i32)\n");
    h_text(lifetime,"  on add(k){n+=k}\n");
    h_text(lifetime,"  message clear\n");
    h_text(lifetime,"  on clear {reset(self) send self.add(5)}\n");
    h_text(lifetime,"}\n");
    h_text(lifetime,"fn main()->i32{\n");
    h_text(lifetime,"  let m=Meter[1] spawn(m)\n");
    h_text(lifetime,"  if m.n!=2 {return 1}\n");
    h_text(lifetime,"  send m.add(1) send m.clear() send m.add(2) send m.add(3)\n");
    h_text(lifetime,"  if deliver(m)!=2 or pending(m)!=1 or m.n!=1 {return 2}\n");
    h_text(lifetime,"  if deliver(m)!=1 or m.n!=6 {return 3}\n");
    h_text(lifetime,"  send m.add(6) despawn(m)\n");
    h_text(lifetime,"  if pending(m)!=0 or m.n!=1 {return 4}\n");
    h_text(lifetime,"  return state.saved*7\n");
    h_text(lifetime,"}\n");
    te_program(h_data(lifetime),42);
    // Evaluate the target and named arguments once, in source order. Names in
    // the handler differ from those in the declaration, including a handle.
    let named=h_buffer();
    h_text(named,"plugin test v1 {} state {calls:i32=0}\n");
    h_text(named,"fn next()->i32{state.calls+=1 return state.calls}\n");
    h_text(named,"message set(a:i32,b:i32,other:Handle<Bucket>)\n");
    h_text(named,"actor Bucket[2] inbox 1 {\n");
    h_text(named,"  state {pub value:i32} state {enabled:bool=true}\n");
    h_text(named,"  on set(x,y,peer) {if enabled and peer!=self {value=x*10+y enabled=false}}\n");
    h_text(named,"  message offset(number:i32) -> i32\n");
    h_text(named,"  on offset(n) {return self.value+n}\n");
    h_text(named,"}\n");
    h_text(named,"fn main()->i32{\n");
    h_text(named,"  send Bucket[next()].set(b:next(),other:Bucket[0],a:next())\n");
    h_text(named,"  if state.calls!=3 or deliver(Bucket[1])!=1 {return 1}\n");
    h_text(named,"  return ask Bucket[1].offset(10)\n");
    h_text(named,"}\n");
    te_program(h_data(named),42);
    // Tags with different payload widths share a ring. Check FIFO order,
    // self-sends, free slots after wraparound and explicit self.field writes.
    let ring=h_buffer();
    h_text(ring,"plugin test v1 {} actor Ring[2] inbox 3 {state {pub n:i32}\n");
    h_text(ring,"message digit(n:i32,again:bool) on digit(n,again){self.n*=10 self.n+=n if again {send self.digit(n,false)}}\n");
    h_text(ring,"message twice on twice {n*=2} message clear()->i32 on clear{n=0 return 0}}\n");
    h_text(ring,"fn main()->i32{let r=Ring[1] repeat(50){\n");
    h_text(ring,"send r.digit(2,true) send r.twice() send r.digit(3,true)\n");
    h_text(ring,"if deliver(r)!=3 or r.n!=43 or pending(r)!=2 {return 1}\n");
    h_text(ring,"if not send r.twice() or send r.twice() {return 2}\n");
    h_text(ring,"if deliver(r)!=3 or r.n!=8646 or pending(r)!=0 {return 3}\n");
    h_text(ring,"ask r.clear() send r.twice() deliver(r)} return 42+Ring[0].n}\n");
    te_program(h_data(ring),42);
    let platform=h_join(t_work,"actor-host.flex");
    h_save(platform,"fn seat(){return 1;} fn points(i){return i*42;}");
    te_platform=platform;
    te_program("plugin test v1 {} extern fn seat()->Handle<Score> extern fn points(i:i32)->i32 actor Score[2]{message get()->i32 on get{return points(id)}} fn main()->i32{let s=seat() return ask s.get()}",42);
    te_platform=0;
    te_program("plugin test v1 {} actor Foo {} fn main()->i32{let actor=20 let message=22 let on=0 return actor+message+on+pending(Foo)+deliver(Foo)}",42);
    // Every constructed handle is checked, even if its handler has no state.
    t_program("plugin test v1 {} actor A[3]{message ping on ping{}} fn at(i:i32)->Handle<A>{return A[i]} fn main()->i32{let a=at(read_word()) send a.ping() return 0}");
    te_index_traps();
    te_reject("actor A{} actor A{}","duplicate SetaScript actor");
    te_reject("actor A[0]{}","invalid SetaScript actor count");
    te_reject("actor A inbox 0 {}","invalid SetaScript inbox capacity");
    te_reject("actor A[50000] inbox 50000 {message ping on ping{}}","inbox exceeds IR state limit");
    te_reject("actor A{state{x=1} state{x=0}}","duplicate actor state field");
    te_reject("actor A{state{x}}","requires a type or initializer");
    te_reject("actor A{state{x:bool=2}}","boolean state initializer");
    te_reject("actor A{state{id=0}}","read-only");
    te_reject("actor A{message m(x:i32,x:bool)}","duplicate message parameter");
    te_reject("message m() message m(x:i32)","duplicate SetaScript message");
    te_reject("actor A{message m message m}","duplicate SetaScript message");
    te_reject("actor A{on m{}}","unknown SetaScript message");
    te_reject("actor A{message m on m{} on m{}}","duplicate SetaScript handler");
    te_reject("message m(x:bool) actor A{on m(n:i32){}}","handler parameter type mismatch");
    te_reject("message m(x:bool) actor A{on m{}}","handler argument count");
    te_reject("message m(x:Handle<Unknown>)","unknown SetaScript actor");
    te_reject("actor A{on spawned(k){}}","lifecycle handlers take no arguments");
    te_reject("actor A{on spawned{self=1}}","read-only");
    te_reject("actor A{on spawned{let id=2}}","read-only");
    te_reject("actor A{on spawned{}} fn main()->i32{send A.spawned() return 0}","use spawn or despawn");
    te_reject("actor A{state{x=1}} fn main()->i32{return A.x}","private actor state");
    te_reject("actor A{state{pub x=1}} fn main()->i32{A.x=3 return 0}","write actor state");
    te_reject("actor A[2]{} fn main()->i32{return pending(A)}","requires an index");
    te_reject("actor A{} actor B{} fn main()->i32{let a:Handle<A>=B return 0}","type mismatch");
    te_reject("actor A{} fn main()->i32{send A.m() return 0}","no handler");
    te_reject("actor A{message m(x:i32) on m(n){}} fn main()->i32{send A.m() return 0}","argument count");
    te_reject("actor A{message m(x:i32) on m(n){}} fn main()->i32{send A.m(true) return 0}","type mismatch");
    te_reject("actor A{message m(x:i32) on m(n){}} fn main()->i32{send A.m(n:1) return 0}","unknown named argument");
    te_reject("actor A{message m(x:i32,y:i32) on m(a,b){}} fn main()->i32{send A.m(x:1,x:2) return 0}","duplicate named argument");
    te_reject("actor A{message m(x:i32,y:i32) on m(a,b){}} fn main()->i32{send A.m(1,y:2) return 0}","cannot mix named");
    te_reject("actor A{message m on m{return 1}}","cannot return a value");
    te_reject("actor A{message m()->bool on m{}}","handler must return on every path");
    te_reject("actor A{message m()->bool on m{return 0}}","type mismatch");
    te_reject("actor A{message m on m{}} fn main()->i32{return ask A.m()}","requires send");
    te_reject("actor A{message m()->bool on m{return true}} fn main()->i32{send A.m() return 0}","requires ask");
    te_reject("actor A{message m()->i32 on m{return ask self.m()}} fn main()->i32{return 0}","recursion");
    te_reject("actor A{message m on m{deliver(self)}} fn main()->i32{return 0}","recursion");
    return 0;
}
fn suite(compiler) {
    // Let the frontend's 60-second guest deadline report its own failure.
    h_timeout=120000;
    t_init(compiler);te_bun=h_executable("bun");te_frontend=0;t_fixture=h_join(t_work,"test.seta");
    te_routes("examples/seta/policy.seta",42);
    te_program("plugin test v1 {} fn f(a:i32,b:i32,c:i32)->i32{return a*100+b*10+c} fn main()->i32{return f(0,4,2)}",42);
    te_program("plugin test v1 {} fn main()->i32 {let x=0 for i in -2..3 {for j in 0..4 {x+=i*i+j}} return x-28}",42);
    te_program("plugin test v1 {} fn main()->i32 {let x=7 {let x:bool=true if x {return 42} else {return 1}}}",42);
    te_program("plugin test v1 {} fn leaf(x:bool)->i32{if x {return 42}else if not x {return 0}else{return 1}}fn main()->i32{return leaf(true)}",42);
    te_program("plugin test v1 {} fn main()->i32{let n=0 repeat(6){n+=7} return n}",42);
    te_program("plugin test v1 {} fn main()->i32{let n=42 for i in 0..0 {n=0} return n}",42);
    te_program("plugin test v1 {} fn main()->i32{let n=84 n/=2 n*=3 n-=84 return n}",42);
    te_program("plugin test v1 {} fn main()->i32{return ((-17/5 == -3) and (-17%5 == -2) and (3<<65 == 6) and (-8>>65 == -4) and ((((7&3)^2)|1) == 1)) ? 42 : 0}",42);
    te_program("plugin test v1 {} fn main()->i32{return (false and 1/0==0) or (true or 1/0==0) ? 42 : 0}",42);
    te_platform_link();
    let artifact=h_join(t_work,"policy.fir");te_compile("examples/seta/policy.seta","ir",artifact);
    let original=h_read(artifact);t_assert(load64(original)==0x31524946,"FIR1 artifact magic");
    t_assert(syscall(21,artifact,1,0,0,0,0)!=0,"IR artifact is not executable");
    // A saved frontend result is independently consumable by every backend.
    h_check(h_run(h_args(t_compiler,"run","--language=ir",artifact,0,0)),42,"");t_checks=t_checks+1;
    h_ok(h_args(t_compiler,"--language","ir",artifact,"-o",t_binary));h_check(h_run(h_args(t_binary,0,0,0,0,0)),42,"");t_checks=t_checks+1;
    let module=h_join(t_work,"ir.wasm");let args=h_args(t_compiler,"--target","wasm32","--language","ir",artifact);h_add(args,"-o");h_add(args,module);h_ok(args);te_wasm(module,42);
    // The bundled and externally loaded copies of the Seta frontend emit the same bytes.
    te_frontend="examples/extensions/seta.flex";te_compile("examples/seta/policy.seta","ir",h_join(t_work,"external.fir"));
    t_assert(h_equal(h_sha(artifact),h_sha(h_join(t_work,"external.fir"))),"external and bundled frontend IR identity");
    te_routes("examples/seta/policy.seta",42);
    te_frontend="examples/extensions/postfix.flex";te_routes("examples/extensions/answer.postfix",42);
    te_program("10 4 - 7 *",42);te_frontend=0;
    te_reject("fn main()->i32{return true}","type mismatch");
    te_reject("fn main()->i32{if 1 {return 42}else{return 0}}","type mismatch");
    te_reject("fn main()->i32{let x:bool=1 return 42}","type mismatch");
    te_reject("fn f(x:bool)->i32{return 42}fn main()->i32{return f(1)}","type mismatch");
    te_reject("fn f(x:i32)->i32{return x}fn main()->i32{return f()}","argument count");
    te_reject("fn main()->i32{return main()}","recursion");
    te_reject("fn a()->i32{return b()}fn b()->i32{return a()}fn main()->i32{return 42}","recursion");
    te_reject("fn main()->i32{while true {} return 42}","unbounded while");
    te_reject("fn main()->i32{let n=5 for i in 0..n {} return 42}","bounds must be integer literals");
    te_reject("fn main()->i32{for i in 0..5 {i=4}return 42}","index is read-only");
    te_reject("fn main()->i32{repeat(1000001){}return 42}","bounds exceed");
    te_reject("fn main()->f32{return 42}","expected i32, bool or Handle<Actor>");
    te_reject("fn main()->i32{return 4.2}","floating point");
    te_reject("fn main()->i32{return syscall(60,0,0,0,0,0,0)}","host calls are not supported");
    te_reject("fn main()->i32{let x=1 let x=2 return x}","duplicate SetaScript local");
    te_reject("fn main()->i32{{let x=42}return x}","unknown SetaScript local");
    te_reject("fn main()->i32{if true {return 42}}","return on every path");
    te_actors();
    te_reject("fn main()->i32{return true ? 42 : false}","type mismatch");
    te_reject("fn main()->i32{return (1 and 2) ? 42 : 0}","type mismatch");
    te_reject("fn main()->i32{return 9223372036854775808}","out of range");
    // Full-width word arithmetic matches the pre-existing SetaScript runtime.
    te_program("plugin test v1 {} fn main()->i32{let n=9223372036854775807+1 return n<0 ? 42 : 0}",42);
    // Malformed artifacts never reach native lowering, the VM or Wasm emission.
    te_ir_bad(original,0,0);te_ir_bad(original,8,63);te_ir_bad(original,16,16385);
    te_ir_bad(original,24,64);te_ir_bad(original,32,-1);te_ir_bad(original,40,0);
    te_ir_bad(original,48,-1);te_ir_bad(original,56,1);te_ir_bad(original,64,-1);
    te_ir_bad(original,72,256);te_ir_bad(original,80,16);te_ir_bad(original,88,4097);
    te_ir_bad(original,96,-1);te_ir_bad(original,104,1);
    let code_at=load64(original+24);te_ir_bad(original,code_at,17);
    te_ir_bad(original,code_at+8,4097);te_ir_bad(original,code_at+16,3);
    te_ir_bad(original,code_at+32,17);te_ir_bad(original,code_at+32,18);te_ir_bad(original,code_at+32,5);
    te_ir_bad(original,code_at+32,7);te_ir_bad(original,code_at+32,10);
    te_ir_bad(original,code_at+32,8);te_ir_bad(original,code_at+40,4097);
    // A jump may only target its own function, with an identical stack height.
    te_ir_bad(original,code_at+32,11);
    te_frontend=te_extension("ir_begin(\"main\",4,0);let skip=ir_emit(11,0);ir_emit(2,0);ir_patch(skip,ir_code_size);ir_emit(1,1);ir_emit(7,43);ir_emit(9,0);ir_end(0);return ir_finish();");
    te_bad("examples/extensions/answer.postfix","invalid frontend IR");
    // Extension execution is restricted even when the resulting app is permissive.
    te_frontend=te_extension("return -1;");te_bad("examples/extensions/answer.postfix","invalid IR pointer");
    te_frontend=te_extension("return alloc(8);");te_bad("examples/extensions/answer.postfix","invalid IR pointer");
    te_frontend=te_extension("ffi_open(\"libc.so.6\");return 0;");te_bad("examples/extensions/answer.postfix","frontend execution failed");
    te_frontend=te_extension("syscall(2,path,0,0,0,0,0);return 0;");te_bad("examples/extensions/answer.postfix","frontend execution failed");
    te_frontend=te_extension("while 1 {} return 0;");te_bad("examples/extensions/answer.postfix","frontend execution failed");
    te_frontend=te_extension("ir_error(\"intentional frontend diagnostic\",2);return 0;");te_bad("examples/extensions/answer.postfix","intentional frontend diagnostic");
    // Also protect extension imports against output hard-link aliases.
    let sdk_copy=h_join(t_work,"sdk-copy.flex");h_save(sdk_copy,h_read("compiler/extension-sdk.flex"));
    te_frontend=h_join(t_work,"alias-parser.flex");h_save(te_frontend,h_cat3("import \"",sdk_copy,"\";fn frontend_compile(text,size,version,path){ir_init(text,size,path,version);ir_begin(\"main\",4,0);ir_emit(1,42);ir_emit(9,0);ir_end(0);return ir_finish();}"));
    let alias=h_join(t_work,"sdk-alias.flex");h_ok(h_args("ln",sdk_copy,alias,0,0,0));let hash=h_sha(alias);
    let p=h_run(h_args(t_compiler,"--frontend",te_frontend,"examples/extensions/answer.postfix","-o",alias));h_check(p,1,0);
    t_assert(h_has(h_err(p),"frontend source file") && h_equal(hash,h_sha(alias)),"output must preserve extension inputs");
    te_frontend=0;te_state_io();te_arrays();te_world_tables();te_complete_scene_tables();
    te_function_graphs();te_large_code();te_large_source();te_imports();
    return t_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
