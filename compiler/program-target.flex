import "host.flex";

// Whole-program targets. Only named combinations are selectable. A target
// picks the instruction emitter, image writer, foreign ABI and OS services
// independently of the compiler host. Device kernels have their own drivers.
global CPU_X64=1;
global CPU_ARM64=2;
global CPU_CXX=3;
global IMAGE_ELF=1;
global IMAGE_PE=2;
global IMAGE_FLAT=3;
global IMAGE_OBJECT=4;
global IMAGE_CXX=5;
global ABI_SYSV=1;
global ABI_WIN64=2;
global ABI_AAPCS64=3;
global ABI_CXX=4;
global OS_FREESTANDING=3;
global OS_ANDROID=4;
global program_cpu=0;
global program_image=0;
global program_abi=0;
global program_os=0;

fn program_configure(cpu,image,abi,os) {
    program_cpu=cpu;program_image=image;program_abi=abi;program_os=os;
    // These are also parser modes. A compile-time child temporarily clears
    // them to compile its own code for the portable VM.
    baremetal_target=image==IMAGE_FLAT;
    arm64_target=cpu==CPU_ARM64;a64_object=image==IMAGE_OBJECT;
    if arm64_target {vm_mode=1;vm_restricted=1;}
    if image==IMAGE_CXX {native_pipeline_ir=1;}
    return 1;
}
fn program_select(name) {
    if up_text(name,"linux-x86_64") {return program_configure(CPU_X64,IMAGE_ELF,ABI_SYSV,PLATFORM_LINUX);}
    if up_text(name,"windows-x86_64") {return program_configure(CPU_X64,IMAGE_PE,ABI_WIN64,PLATFORM_WINDOWS);}
    if up_text(name,"baremetal-x86_64") {return program_configure(CPU_X64,IMAGE_FLAT,ABI_SYSV,OS_FREESTANDING);}
    if up_text(name,"linux-arm64") || up_text(name,"aarch64") {return program_configure(CPU_ARM64,IMAGE_ELF,ABI_AAPCS64,PLATFORM_LINUX);}
    if up_text(name,"android-arm64") {return program_configure(CPU_ARM64,IMAGE_OBJECT,ABI_AAPCS64,OS_ANDROID);}
    if up_text(name,"linux-cxx") {return program_configure(CPU_CXX,IMAGE_CXX,ABI_CXX,PLATFORM_LINUX);}
    if up_text(name,"macos-cxx") {return program_configure(CPU_CXX,IMAGE_CXX,ABI_CXX,PLATFORM_MACOS);}
    return 0;
}
fn program_default() {
    if compiler_host==PLATFORM_WINDOWS {return program_select("windows-x86_64");}
    return program_select("linux-x86_64");
}
fn program_cxx() {return program_image==IMAGE_CXX;}
fn program_desktop_x64() {return program_cpu==CPU_X64 && program_image!=IMAGE_FLAT;}
fn program_source_ir() {
    return native_pipeline_ir && !vm_mode && (program_desktop_x64() || program_cxx());
}
fn program_validate(safety_seen) {
    if program_os==PLATFORM_WINDOWS {
        if nm_checked {fail("checked native safety is unavailable for Windows");}
    }else if safety_seen && (program_os!=PLATFORM_LINUX || program_image!=IMAGE_ELF) {
        fail("native safety requires native Linux x86-64 or ARM64 Flexscript source output");
    }
    return 0;
}
fn program_validate_source(safety_seen) {
    if program_os==PLATFORM_WINDOWS && frontend_language {fail("windows-x86_64 requires Flexscript source");}
    if safety_seen && (frontend_language || word_io_buffered) {
        fail("native safety requires native Linux x86-64 or ARM64 Flexscript source output");
    }
    return 0;
}
// Source programs share the parser. Only x64 has a direct byte emitter.
// ARM64 consumes the portable stream, C++ consumes the resolved source IR.
fn program_finish() {
    if program_cpu==CPU_ARM64 {return arm64_finish();}
    if program_cpu==CPU_CXX {return lc_finish();}
    if program_cpu!=CPU_X64 {fail("missing program CPU backend");}
    if native_ir_target {return native_ir_finish();}
    if frontend_language {return ir_native();}
    return native_link();
}
// A host C++ compiler owns its calling convention. Kernel code and
// freestanding images cannot call into the desktop thread runtime.
fn program_lowering(op) {
    if op==128 || op==129 {return program_os==PLATFORM_LINUX && (program_cpu==CPU_X64 || program_cxx());}
    if op==138 {return program_os==PLATFORM_WINDOWS;}
    if op==139 {return program_abi==ABI_WIN64;}
    return 1;
}
