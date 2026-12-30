// Run from the SDK root with FLEXSCRIPT set to the compiler under test.
import "test/proc.flex";

global project_dir=0;
global project_cli=0;

fn before_all() {
    ft_env_init(-1,0);
    let compiler=ft_getenv("FLEX_COMPILER");
    if !compiler {compiler=ft_getenv("FLEXSCRIPT");}
    if !compiler {compiler="flexscript";}
    project_cli=ft_path_abs(ft_find_exe(compiler));
    return 0;
}
fn before_each() {
    project_dir=ft_temp_dir("flex project ");
    ft_require(project_dir,"create isolated project");
    return 0;
}
fn after_each() {
    ft_eq(ft_rm_rf(project_dir),0,"remove isolated project");
    return 0;
}
fn pf_path(name) {return ft_path_join(project_dir,name);}
fn pf_write(name,text) {
    let path=pf_path(name);
    ft_require_eq(ft_mkdir_p(ft_path_dir(path)),0,name);
    ft_require_eq(ft_write_file(path,text,-1,384),0,name);
    return 0;
}
fn pf_run(cmd,a,b,c,d,expected) {
    let args=ft_vec_push(ft_vec_new(),project_cli);
    ft_vec_push(args,cmd);
    if a {ft_vec_push(args,a);}
    if b {ft_vec_push(args,b);}
    if c {ft_vec_push(args,c);}
    if d {ft_vec_push(args,d);}
    let result=ft_proc_run(args,project_dir,30000);
    ft_require_eq(ft_proc_status(result),expected,ft_p_cat(ft_proc_stderr(result),ft_proc_stdout(result)));
    if expected {return ft_proc_stderr(result);}
    return ft_proc_stdout(result);
}

fn test_build_targets_dependencies_and_assets() {
    pf_write("local package/value.flex","fn value() {return 23;}");
    pf_write("main file.flex","import \"local/value.flex\";\nfn main() {return value();}");
    pf_write("static/data.txt","asset");
    pf_write("kernel.flex","fn kernel(index,input,output,count) {if index<count {store64(output+index*8,load64(input+index*8)+1);}return 0;}");
    let config=ft_buf_new();
    ft_buf_str(config,"{");
    ft_buf_str(config,"\"output\":\"build files\",");
    ft_buf_str(config,"\"dependencies\":{\"local\":\"local package\"},");
    ft_buf_str(config,"\"targets\":{");
    ft_buf_str(config,"\"data\":{\"assets\":{\"static\":\"static\"}},");
    ft_buf_str(config,"\"gpu\":{\"backend\":\"rdna-gfx1201\",\"kernels\":{\"gpu/kernel.hsaco\":\"kernel.flex\"}},");
    ft_buf_str(config,"\"native\":{\"source\":\"main file.flex\",\"output\":\"app demo\",\"dependsOn\":[\"data\",\"gpu\",\"gpu\"]},");
    ft_buf_str(config,"\"wasm32\":{\"source\":\"main file.flex\",\"output\":\"web/app.wasm\",\"backend\":\"wasm32\",\"wasmMaxPages\":2}");
    ft_buf_str(config,"}");
    ft_buf_str(config,"}");
    pf_write("flexscript.json",ft_buf_data(config));
    pf_run("build",0,0,0,0,0);
    let result=ft_proc_run(ft_vec_push(ft_vec_new(),pf_path("build files/app demo")),project_dir,5000);
    ft_eq(ft_proc_status(result),23,"native program imported local package");
    ft_str_eq(ft_read_file(pf_path("build files/static/data.txt"),0),"asset","asset copied");
    let kernel=ft_read_file(pf_path("build files/gpu/kernel.hsaco"),0);
    ft_require(kernel && load8(kernel)==127 && ft_p_starts(kernel+1,"ELF"),"built real GPU code object");
    ft_ok(!ft_exists(pf_path("build files/web/app.wasm")),"unselected target skipped");
    pf_run("build","--target","wasm32",0,0,0);
    let wasm=ft_read_file(pf_path("build files/web/app.wasm"),0);
    ft_require(wasm && load8(wasm)==0 && ft_p_starts(wasm+1,"asm"),"WebAssembly module");
    return 0;
}

fn test_filtered_plan_and_explicit_paths() {
    pf_write("main.flex","fn main() {return 0;}");
    pf_write("checks/offline.flex","fn test_offline() {ft_eq(7,7,\"offline\");return 0;}");
    pf_write("checks/online.flex","fn test_online() {ft_eq(3,3,\"online\");return 0;}");
    pf_write("vendor/tests/unrelated.flex","fn test_other() {return 0;}");
    let config=ft_buf_new();
    ft_buf_str(config,"{");
    ft_buf_str(config,"\"targets\":{");
    ft_buf_str(config,"\"native\":{\"source\":\"main.flex\",\"output\":\"app\"},");
    ft_buf_str(config,"\"web\":{\"source\":\"main.flex\",\"backend\":\"wasm32\",\"output\":\"app.wasm\"}");
    ft_buf_str(config,"},");
    ft_buf_str(config,"\"test\":{\"root\":\"checks\",\"target\":\"native\",\"requires\":{\"web\":[\"checks/online.flex\"]}}");
    ft_buf_str(config,"}");
    pf_write("flexscript.json",ft_buf_data(config));
    let list=pf_run("test","--list","-f","test_",0,0);
    ft_str_has(list,"test_offline","includes first local suite");
    ft_str_has(list,"test_online","includes second local suite");
    ft_ok(!ft_p_has(list,"test_other"),"does not walk unrelated SDKs");
    ft_ok(!ft_exists(pf_path("build/app")),"listing skips builds");
    let selected=pf_run("test","--filter","offline","--json",0,0);
    ft_str_has(selected,"\"passed\":1","filtered report");
    ft_ok(ft_isreg(pf_path("build/app")) && !ft_exists(pf_path("build/app.wasm")),"filtered prerequisites");
    pf_run("test","--mode","native","./checks/online.flex","-v",0);
    ft_ok(ft_isreg(pf_path("build/app.wasm")),"explicit web suite builds dependencies");
    let explicit=pf_run("test","-v","--list","vendor/tests/unrelated.flex",0,0);
    ft_str_has(explicit,"test_other","explicit path overrides default root");
    return 0;
}

fn test_prepared_sdk_and_link_commands() {
    ft_require_eq(syscall(88,project_cli,pf_path("selected"),0,0,0,0),0,"select compiler");
    pf_write("prepare sdk.sh","set -eu\n[ \"$1\" = 'literal $HOME' ]\n[ \"$2\" = \"$PWD/build\" ]\nmkdir -p \"$3/libs\"\nln -s \"$PWD/selected\" \"$3/flexscript\"\necho 'fn selected_value(){return 42;}' > \"$3/libs/custom.flex\"\n");
    pf_write("main.flex","import \"custom.flex\";\nfn main(){return selected_value();}");
    pf_write("link.sh","set -eu\n[ \"$3\" = \"$PWD/build/app\" ]\ncp \"$1\" \"$2\"\n");
    pf_write("flexscript.json","{\"compiler\":{\"prepare\":[\"sh\",\"prepare sdk.sh\",\"literal $HOME\"]},\"targets\":{\"native\":{\"source\":\"main.flex\",\"output\":\"app\",\"link\":[\"sh\",\"link.sh\"],\"after\":[\"test\",\"-x\"]}}}");
    pf_run("build",0,0,0,0,0);
    let result=ft_proc_run(ft_vec_push(ft_vec_new(),pf_path("build/app")),project_dir,5000);
    ft_eq(ft_proc_status(result),42,"linked executable used the prepared SDK");
    ft_eq(ft_vec_len(ft_dir_entries(pf_path("build"))),1,"prepared SDK and intermediates removed");
    return 0;
}

fn test_target_validation_and_failure_cleanup() {
    pf_write("build/app","previous version");
    pf_write("main.flex","fn main() {return 0;}");
    pf_write("flexscript.json","{\"targets\":{\"native\":{\"dependsOn\":[\"other\"]},\"other\":{\"dependsOn\":[\"native\"]}}}");
    ft_str_has(pf_run("build",0,0,0,0,1),"cycle","cycles are diagnosed");
    ft_str_has(pf_run("build","--target=missing",0,0,0,1),"unknown build target","unknown target");
    pf_write("flexscript.json","{\"targets\":{\"native\":{\"source\":\"main.flex\",\"output\":\"../escape\"}}}");
    ft_str_has(pf_run("build",0,0,0,0,1),"relative build path","output traversal");
    pf_write("flexscript.json","{\"compiler\":{\"version\":\"99.0.0\"},\"targets\":{\"native\":{\"source\":\"main.flex\",\"output\":\"app\"}}}");
    ft_str_has(pf_run("build",0,0,0,0,1),"expected flexscript 99.0.0","compiler version check");
    pf_write("assets/app","asset must not replace binary");
    pf_write("flexscript.json","{\"targets\":{\"native\":{\"source\":\"main.flex\",\"output\":\"bin/app\",\"assets\":{\"bin\":\"assets\"}}}}");
    ft_str_has(pf_run("build",0,0,0,0,1),"duplicate output","asset directory overlaps a compiler output");
    pf_write("flexscript.json","{\"targets\":{\"native\":{\"source\":\"main.flex\",\"output\":\"app\",\"backend\":\"wasm32\",\"wasmMaxPages\":\"1\"}}}");
    ft_str_has(pf_run("build",0,0,0,0,1),"integer","invalid page limit type");
    pf_write("flexscript.json","{\"targets\":{\"native\":{\"source\":\"main.flex\",\"output\":\"app\",\"after\":[\"false\"]}}}");
    pf_run("build",0,0,0,0,1);
    pf_write("flexscript.json","{\"targets\":{\"native\":{\"source\":\"main.flex\",\"output\":\"app\",\"after\":[\"sh\",\"-c\",\"kill -TERM $$\"]}}}");
    pf_run("build",0,0,0,0,143);
    ft_str_eq(ft_read_file(pf_path("build/app"),0),"previous version","failed build preserves prior output");
    ft_eq(ft_vec_len(ft_dir_entries(pf_path("build"))),1,"no staging directory left behind");
    return 0;
}
