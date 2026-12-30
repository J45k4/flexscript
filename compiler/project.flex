// Project commands share the SDK's bounded manifest parser and host utilities.
// Keep the compiler standalone. This path uses no FFI or shell interpolation.
import "../scripts/lib/json.flex";

global pj_config=0;
global pj_targets=0;
global pj_out=0;
global pj_stage=0;
global pj_products=0;
global pj_compiler=0;
global pj_libs=0;
global pj_sdk=0;
global pj_test_tmp=0;
global pj_wasm_libs=0;
global pj_states=0;

fn project_usage() {
    h_print(1,"Project commands (flexscript.json):\n  flexscript build [--target NAME]\n  flexscript test [paths...] [flextest options]\n  flexscript --print-sdk\n");
    return 0;
}

fn pj_wait(pid,signals) {
    let status=h_take(8);
    let done=0;
    while !done {
        let result=syscall(61,pid,status,signals!=0,0,0,0);
        done=result==pid;
        if result==0 {
            // Block in the supervisor only. A terminal interrupt or a signal
            // sent directly to the CLI must still allow staging cleanup.
            let sig=syscall(128,signals,0,0,8,0,0);
            if sig==1 || sig==2 || sig==15 {syscall(62,pid,sig,0,0,0,0);}
            if sig<0 && sig!= -4 {signals=0;}
        } else {h_assert(done || result== -4,"cannot wait for build process");}
    }
    let code=load64(status);
    if code&127 {return 128+(code&127);}
    return (code>>8)&255;
}

// Stream diagnostics and long test runs. Only short machine-readable probes
// use h_run, whose output and elapsed time are intentionally bounded.
fn pj_stream(args,keep_stdout) {
    let exe=h_executable(h_at(args,0));
    h_add(args,0);
    let pid=syscall(57,0,0,0,0,0,0);
    h_assert(pid>=0,"cannot launch build process");
    if !pid {
        h_restore_sigpipe();
        syscall(157,1,9,0,0,0,0);
        if !keep_stdout {syscall(33,2,1,0,0,0,0);}
        syscall(59,exe,args+8,h_env,0,0,0);
        h_print(2,h_cat3("flexscript: cannot execute ",exe,"\n"));
        syscall(60,127,0,0,0,0,0);
    }
    let code=pj_wait(pid,0);
    if code {
        if !keep_stdout {h_print(2,h_cat3("flexscript: command failed: ",exe,"\n"));}
        syscall(60,code,0,0,0,0,0);
    }
    return 0;
}
fn pj_run(args) {return pj_stream(args,0);}

fn pj_text(p) {
    h_assert(p && j_kind(p)==2 && h_len(j_value(p)),"expected nonempty string in flexscript.json");
    return j_value(p);
}
fn pj_string(obj,key,fallback) {
    let p=j_get(obj,key);
    if p {return pj_text(p);}
    return fallback;
}
fn pj_object(obj,key) {
    let p=j_get(obj,key);
    if !p {return j_object();}
    h_assert(j_kind(p)==4,h_cat("expected object for ",key));
    return p;
}
fn pj_key(obj,i) {return load64(h_at(j_value(obj),i));}
fn pj_fields(obj,allowed) {
    let i=0;
    while i<j_count(obj) {
        let key=pj_key(obj,i);
        h_assert(!h_has(key," ") && h_has(allowed,h_cat3(" ",key," ")),h_cat("unknown flexscript.json field: ",key));
        i=i+1;
    }
    return 0;
}
fn pj_command(cfg) {
    h_assert(j_kind(cfg)==3 && j_count(cfg),"expected a command argument array");
    let args=h_vec();
    let i=0;
    while i<j_count(cfg) {
        h_add(args,pj_text(j_at(cfg,i)));
        i=i+1;
    }
    return args;
}

// Products live underneath the output directory. Never follow a directory
// symlink while publishing (including a link left by an earlier build).
fn pj_relative(path) {
    let parts=h_cat3("/",path,"/");
    h_assert(h_len(path) && !h_has(parts,"//") && !h_has(parts,"/./") && !h_has(parts,"/../"),
             h_cat("expected a relative build path without dot components: ",path));
    return path;
}
fn pj_kind(path) {
    let st=h_take(144);
    if syscall(6,path,st,0,0,0,0)<0 {return 0;}
    return load64(st+24)&61440;
}
fn pj_directory(path) {
    if h_equal(path,".") || h_equal(path,"/") {return 0;}
    pj_directory(h_dir(path));
    let kind=pj_kind(path);
    h_assert(!kind || kind==16384,h_cat("not a build directory: ",path));
    if !kind {
        let rc=syscall(83,path,493,0,0,0,0);
        h_assert(!rc || (rc== -17 && pj_kind(path)==16384),h_cat("cannot create build directory: ",path));
    }
    return 0;
}
fn pj_publish(src,dest,replace) {
    let kind=pj_kind(src);
    if kind==16384 {
        pj_directory(dest);
        let files=h_entries(src);
        let i=0;
        while i<h_count(files) {
            let item=h_at(files,i);
            pj_publish(h_join(src,item),h_join(dest,item),replace);
            i=i+1;
        }
    } else {
        h_assert(kind==32768,h_cat("expected a regular build product: ",src));
        h_assert(replace || !pj_kind(dest),h_cat("duplicate output: ",dest));
        h_assert(syscall(82,src,dest,0,0,0,0)==0,h_cat("cannot publish ",dest));
    }
    return 0;
}
fn pj_product(path) {
    let file=h_join(pj_products,pj_relative(path));
    h_assert(!pj_kind(file),h_cat("duplicate output: ",path));
    pj_directory(h_dir(file));
    return file;
}

fn pj_executable() {
    let path=h_take(4096);
    let n=syscall(89,"/proc/self/exe",path,4095,0,0,0);
    h_assert(n>0 && n<4095,"cannot locate the Flexscript compiler");
    store8(path+n,0);
    return path;
}
// Use the compiler's own import search order for both project commands and
// tools that need to locate SDK resources without guessing the install prefix.
fn pj_host_libraries() {
    let path=up_env("FLEXSCRIPT_LIB");
    if !path || !h_len(path) {
        let file=source_library("test.flex");
        if !file {return 0;}
        path=h_dir(file);
    }
    let n=h_len(path);
    if win_host {win_slashes(path);}
    while n>1 && load8(path+n-1)==47 {n=n-1;}
    if win_host && win_absolute(path) {return h_slice(path,n);}
    return h_absolute(h_slice(path,n));
}
fn project_print_sdk() {
    let libs=pj_host_libraries();
    h_assert(libs && h_isdir(libs),"cannot locate SDK libraries; install the matching library bundle or set FLEXSCRIPT_LIB");
    h_print(1,h_cat(h_dir(libs),"\n"));
    return 0;
}
fn pj_setup() {
    let cfg=pj_object(pj_config,"compiler");
    pj_fields(cfg," version prepare ");
    let hook=j_get(cfg,"prepare");
    if hook {
        // A project may supply a pinned SDK. Its setup program receives the
        // persistent output directory and a private, disposable SDK directory.
        pj_sdk=h_join(pj_stage,"sdk");
        let args=pj_command(hook);
        h_add(args,pj_out);
        h_add(args,pj_sdk);
        pj_run(args);
        pj_compiler=h_join(pj_sdk,"flexscript");
        pj_libs=h_join(pj_sdk,"libs");
        h_assert(h_isdir(pj_libs) && h_exists(pj_compiler),"prepare must provide sdk/flexscript and sdk/libs");
    } else {
        pj_compiler=pj_executable();
        pj_libs=pj_host_libraries();
        if pj_libs {pj_sdk=h_dir(pj_libs);}
    }
    let version=pj_string(cfg,"version",0);
    if version {
        let actual=h_trim(h_out(h_ok(h_args(pj_compiler,"--version",0,0,0,0))));
        h_assert(h_equal(actual,h_cat("flexscript ",version)),h_cat3("expected flexscript ",version,h_cat(", found ",actual)));
    }
    h_setenv("FLEX_COMPILER",pj_compiler);
    return 0;
}

// Local import namespaces are linked only into a private SDK copy, never
// into the installed libraries. WebAssembly overlays get their own copy.
fn pj_sdk_link(base,name) {
    let path=h_join(pj_sdk,name);
    if h_isdir(path) {
        h_assert(syscall(88,path,h_join(base,name),0,0,0,0)==0,h_cat("cannot link SDK directory: ",name));
    }
    return 0;
}
fn pj_libraries(wasm) {
    let deps=pj_object(pj_config,"dependencies");
    if !wasm && !j_count(deps) {return pj_libs;}
    if wasm && pj_wasm_libs {return pj_wasm_libs;}
    let base=h_join(pj_stage,"imports");
    if wasm {base=h_join(pj_stage,"wasm");}
    let libs=h_join(base,"libs");
    if h_exists(libs) {return libs;}
    h_mkdir(libs);
    if pj_sdk {
        pj_run(h_args("cp","-aL","--",h_join(pj_libs,"."),libs,0));
        let lib=h_join(pj_sdk,"lib");
        if h_isdir(lib) {pj_run(h_args("cp","-aL","--",lib,base,0));}
        // Some SDK modules import compiler hooks and host utilities by
        // relative path. Preserve the same layout for staged libraries.
        pj_sdk_link(base,"compiler");
        pj_sdk_link(base,"scripts");
        let overlay=h_join(pj_sdk,"platform/wasm");
        if wasm && h_isdir(overlay) {pj_run(h_args("cp","-aL","--",h_join(overlay,"."),base,0));}
    }
    let i=0;
    while i<j_count(deps) {
        let name=pj_relative(pj_key(deps,i));
        let dir=h_absolute(pj_string(deps,name,0));
        h_assert(load8(name)!=46 && !h_has(name,"/") && h_isdir(dir),h_cat("invalid local dependency: ",name));
        h_assert(syscall(88,dir,h_join(libs,name),0,0,0,0)==0,h_cat("dependency conflicts with SDK: ",name));
        i=i+1;
    }
    if wasm {pj_wasm_libs=libs;}
    return libs;
}

fn pj_compile(cfg,source,output) {
    let backend=pj_string(cfg,"backend","native");
    let libs=pj_libraries(h_equal(backend,"wasm32"));
    h_setenv("FLEXSCRIPT_LIB",libs);
    if h_starts(source,"@lib/") {
        h_assert(libs,"@lib/ sources require an SDK");
        source=h_join(libs,pj_relative(source+5));
    }
    let dest=pj_product(output);
    let link=j_get(cfg,"link");
    let compiled=dest;
    if link {compiled=h_join(pj_stage,"link-input.cpp");}
    let args=h_args(pj_compiler,0,0,0,0,0);
    let pipeline=pj_string(cfg,"pipeline",0);
    if !h_equal(backend,"native") {
        h_assert(!pipeline,"pipeline requires the native backend");
        h_add(args,"--target");h_add(args,backend);
    } else {
        if !pipeline {pipeline=h_getenv("FLEXSCRIPT_NATIVE_PIPELINE");}
        if h_len(pipeline) {h_add(args,"--native-pipeline");h_add(args,pipeline);}
    }
    let pages=j_get(cfg,"wasmMaxPages");
    if pages {
        h_assert(h_equal(backend,"wasm32") && j_kind(pages)==1,"wasmMaxPages requires a wasm32 target and an integer");
        h_add(args,"--wasm-max-pages");h_add(args,h_int(j_value(pages)));
    }
    h_add(args,source);
    h_add(args,"-o");
    h_add(args,compiled);
    pj_run(args);
    if link {
        args=pj_command(link);
        h_add(args,compiled);
        h_add(args,dest);
        h_add(args,h_join(pj_out,output));
        pj_run(args);
    }
    let after=j_get(cfg,"after");
    if after {
        args=pj_command(after);
        h_add(args,dest);
        pj_run(args);
    }
    h_assert(pj_kind(dest)==32768,h_cat("missing build product: ",output));
    return 0;
}

fn pj_target(name) {
    let cfg=j_get(pj_targets,name);
    h_assert(cfg && j_kind(cfg)==4,h_cat("unknown build target: ",name));
    let state=j_get(pj_states,name);
    if state {
        h_assert(j_value(state)==2,h_cat("dependency cycle at target: ",name));
        return 0;
    }
    j_set(pj_states,name,j_int(1));
    pj_fields(cfg," dependsOn source output backend pipeline wasmMaxPages kernels assets link after ");
    let deps=j_get(cfg,"dependsOn");
    let i=0;
    if deps {
        h_assert(j_kind(deps)==3,"dependsOn must be an array of target names");
        while i<j_count(deps) {
            pj_target(pj_text(j_at(deps,i)));
            i=i+1;
        }
    }
    let source=pj_string(cfg,"source",0);
    let output=pj_string(cfg,"output",0);
    let kernels=pj_object(cfg,"kernels");
    let assets=pj_object(cfg,"assets");
    h_assert((source && output) || (!source && !output),"source and output must be specified together");
    h_assert(source || j_count(kernels) || j_count(assets) || (deps && j_count(deps)),h_cat("empty target: ",name));
    if source {pj_compile(cfg,source,output);}
    i=0;
    while i<j_count(kernels) {
        let file=pj_key(kernels,i);
        pj_compile(cfg,pj_string(kernels,file,0),file);
        i=i+1;
    }
    i=0;
    while i<j_count(assets) {
        let file=pj_key(assets,i);
        let src=pj_string(assets,file,0);
        let dest=h_join(pj_products,pj_relative(file));
        let copy=h_join(pj_stage,"asset");
        pj_run(h_args("cp","-a","--",src,copy,0));
        pj_directory(h_dir(dest));
        pj_publish(copy,dest,0);
        if h_isdir(copy) {h_remove(copy);}
        i=i+1;
    }
    j_set(pj_states,name,j_int(2));
    return 0;
}

// Match the actual suite file, including absolute paths and ./ spellings.
fn pj_selected(plan,paths) {
    h_assert(j_kind(paths)==3,"test requirements must list suite paths");
    let want=h_take(144);
    let got=h_take(144);
    let i=0;
    while i<j_count(paths) {
        let path=pj_text(j_at(paths,i));
        h_assert(syscall(4,path,want,0,0,0,0)==0,h_cat("missing test suite: ",path));
        let k=0;
        while k<j_count(plan) {
            if syscall(4,pj_text(j_at(plan,k)),got,0,0,0,0)==0 && load64(want)==load64(got) && load64(want+8)==load64(got+8) {return 1;}
            k=k+1;
        }
        i=i+1;
    }
    return 0;
}
fn pj_test_args(cfg,runner,argc,argv,plan) {
    let args=h_args(runner,"--compiler",pj_compiler,"--default-root",pj_string(cfg,"root","tests"),0);
    if plan {h_add(args,"--plan-file");h_add(args,plan);}
    if j_get(cfg,"timeout") {
        h_assert(j_kind(j_get(cfg,"timeout"))==1,"expected an integer test timeout");
        let timeout=j_n(cfg,"timeout");
        h_assert(timeout>0 && timeout<=2147483647,"invalid test timeout");
        h_add(args,"--timeout");h_add(args,h_int(timeout));
    }
    let i=2;
    while i<argc {
        h_add(args,load64(argv+i*8));
        i=i+1;
    }
    return args;
}
fn pj_default_target(name) {
    let override=h_getenv("FLEXSCRIPT_BUILD_TARGET");
    if h_len(override) {return override;}
    return name;
}
fn pj_test(argc,argv) {
    let cfg=pj_object(pj_config,"test");
    pj_fields(cfg," root timeout target requires ");
    let libs=pj_libraries(0);
    h_setenv("FLEXSCRIPT_LIB",libs);
    h_assert(pj_sdk && h_exists(h_join(pj_sdk,"tools/flextest.flex")),"test needs the Flexscript SDK with tools/flextest.flex");
    let runner=h_join(pj_stage,"flextest");
    pj_run(h_args(pj_compiler,"--native-pipeline","direct",h_join(pj_sdk,"tools/flextest.flex"),"-o",runner));
    let file=h_join(pj_stage,"plan.json");
    pj_stream(pj_test_args(cfg,runner,argc,argv,file),1);
    // --list and --help have already printed their results.
    if !h_exists(file) {return 0;}
    let plan=j_parse(h_read(file));
    if j_count(plan) {
        let target=pj_string(cfg,"target",0);
        if target {pj_target(pj_default_target(target));}
        let needs=pj_object(cfg,"requires");
        let i=0;
        while i<j_count(needs) {
            let name=pj_key(needs,i);
            if pj_selected(plan,j_get(needs,name)) {pj_target(name);}
            i=i+1;
        }
    }
    pj_publish(pj_products,pj_out,1);
    // Restore the host SDK after a possible WebAssembly prerequisite.
    h_setenv("FLEXSCRIPT_LIB",libs);
    h_setenv("FLEXTEST",runner);
    if pj_test_tmp {h_setenv("TMPDIR",pj_test_tmp);}
    return pj_stream(pj_test_args(cfg,runner,argc,argv,0),1);
}
fn pj_worker(argc,argv,target) {
    pj_products=h_join(pj_stage,"products");
    h_mkdir(pj_products);
    pj_states=j_object();
    pj_setup();
    if !target {return pj_test(argc,argv);}
    pj_target(target);
    return pj_publish(pj_products,pj_out,1);
}
fn pj_temp(base,prefix) {
    let bytes=h_take(8);
    h_assert(syscall(318,bytes,8,0,0,0,0)==8,"getrandom failed");
    let path=h_join(base,h_cat(prefix,h_hex(bytes,8)));
    h_assert(syscall(83,path,448,0,0,0,0)==0,h_cat("cannot create temporary directory: ",path));
    return path;
}
fn project_main(argc,argv) {
    h_environment(argc,argv);
    let target=0;
    let keep=0;
    if h_equal(load64(argv+8),"build") {
        if argc==2 {target=pj_default_target("native");}
        else if argc==4 && h_equal(load64(argv+16),"--target") {target=load64(argv+24);}
        else if argc==3 && h_starts(load64(argv+16),"--target=") {target=load64(argv+16)+9;}
        else if argc==3 && (h_equal(load64(argv+16),"--help") || h_equal(load64(argv+16),"-h")) {return project_usage();}
        else {project_usage();return 2;}
    } else {
        let i=2;
        while i<argc {
            if h_equal(load64(argv+i*8),"--keep-temp") {keep=1;}
            i=i+1;
        }
    }
    h_assert(pj_kind("flexscript.json")==32768,"run from a project directory containing flexscript.json");
    let text=h_read("flexscript.json");
    h_assert(h_len(text)==h_file_size,"embedded zero byte in flexscript.json");
    pj_config=j_parse(text);
    h_assert(j_kind(pj_config)==4,"flexscript.json must contain an object");
    pj_fields(pj_config," output compiler dependencies targets test ");
    pj_targets=pj_object(pj_config,"targets");
    if target {h_assert(j_get(pj_targets,target),h_cat("unknown build target: ",target));}
    pj_out=h_absolute(pj_relative(pj_string(pj_config,"output","build")));
    pj_directory(pj_out);
    // The supervisor owns the temporary trees, including when a tool fails.
    // Wait for SIGHUP, SIGINT, SIGTERM and SIGCHLD with rt_sigtimedwait.
    let signals=h_take(8);store64(signals,0x14003);
    let original=h_take(8);
    h_assert(syscall(14,0,signals,original,8,0,0)==0,"cannot block project signals");
    if !target && !keep {
        let tmp=h_getenv("TMPDIR");
        if !h_len(tmp) {tmp="/tmp";}
        pj_test_tmp=pj_temp(tmp,"fx-");
    }
    pj_stage=pj_temp(pj_out,".build-");
    let pid=syscall(57,0,0,0,0,0,0);
    if !pid {
        syscall(157,1,9,0,0,0,0);
        syscall(14,2,original,0,8,0,0);
        return pj_worker(argc,argv,target);
    }
    let status=1;
    if pid>0 {status=pj_wait(pid,signals);}
    h_remove(pj_stage);
    if pj_test_tmp {h_remove(pj_test_tmp);}
    syscall(14,2,original,0,8,0,0);
    h_assert(pid>0,"cannot start project build");
    return status;
}
