import "../lib/platform/host.flex";

// Properties of the running compiler. Source paths and available commands
// belong to the host, even when the output runs under a different OS.
global compiler_host=0;

fn host_initialize(argc,argv) {
    compiler_host=platform_os();
    if compiler_host==PLATFORM_WINDOWS {
        vm_jit_enabled=0;
        if argc>=2 {
            let cmd=load64(argv+8);
            if up_text(cmd,"upgrade") || up_text(cmd,"build") || up_text(cmd,"test") {
                print(2,"This command requires a Linux host. To build on Windows use flexscript.exe source.flex -o app.exe\n");
                return 0;
            }
        }
    }
    return 1;
}
fn host_drive_path(path) {
    if compiler_host!=PLATFORM_WINDOWS {return 0;}
    let c=load8(path)|32;
    return c>=97 && c<=122 && load8(path+1)==58 && (load8(path+2)==47 || load8(path+2)==92);
}
fn host_normalize(path) {
    if compiler_host!=PLATFORM_WINDOWS {return path;}
    let i=0;
    while load8(path+i) {
        if load8(path+i)==92 {store8(path+i,47);}
        i=i+1;
    }
    return path;
}
fn host_usage() {
    if compiler_host==PLATFORM_WINDOWS {
        print(1,"Windows commands: flexscript.exe source.flex -o app.exe | run --interpret source.flex | --print-sdk\n");
    }else {project_usage();}
    return 0;
}
