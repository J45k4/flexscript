// Whole-program x86-64 driver. The instruction emitter, relocation
// records and link passes are shared across desktop targets.
import "../program-runtime.flex";
import "x86-code.flex";
import "x86-abi.flex";
import "elf-x86_64.flex";
import "linux-x86_64.flex";
import "windows-x86_64.flex";
import "../native-guard.flex";
import "../native-safety.flex";

fn x64_initialize() {
    if program_image==IMAGE_FLAT {return baremetal_initialize();}
    nx_begin();
    if program_image==IMAGE_PE {pe_imports();}
    if program_os==PLATFORM_WINDOWS {win_x64_start();}
    else if program_os==PLATFORM_LINUX {linux_x64_start();}
    else {fail("missing x86-64 process entry");}
    return x64_abi_start();
}
fn x64_service(kind) {
    if program_os==PLATFORM_WINDOWS {
        if kind==5 {return win_x64_alloc();}
        fail("system call requires the Windows runtime");
    }
    if program_os!=PLATFORM_LINUX {fail("missing x86-64 OS services");}
    if kind==5 {return linux_x64_alloc();}
    return linux_x64_syscall();
}
fn x64_finish(main_address) {
    if program_image==IMAGE_FLAT {return baremetal_finish();}
    if program_os==PLATFORM_WINDOWS {win_x64_bind();}
    else if ffi_dynamic {ffi_finish(main_address);}
    if program_image==IMAGE_PE {return pe_finish();}
    if program_image==IMAGE_ELF {return elf_x64_finish();}
    fail("missing x86-64 image writer");return 0;
}

fn x64_resolve(entry) {
    patch32(native_main_call, load64(entry + 16) - native_main_call - 4);
    if nm_checked {nm_callbacks();nm_finish_literals();}
    let i = 0;
    while i < call_count {
        let site = calls + i * 32;
        let index = find(functions, function_count, load64(site), load64(site + 8));
        let target = 0;
        if index < 0 {
            target = ffi_resolve(load64(site),load64(site+8),load64(site+24));
            if !target { locate_name(load64(site)); if baremetal_target {fail("undefined function; dynamic FFI is unavailable on bare metal");}fail("undefined function"); }
        } else {
            let function = functions + index * 32;
            if load64(function + 24) != load64(site + 24) {
                locate_name(load64(site)); fail("wrong function argument count");
            }
            target=load64(function+16);
        }
        let at = load64(site + 16);
        if at>=0 && (!nm_checked || at!=nm_callback_site()) {patch32(at, target - at - 4);}
        i = i + 1;
    }
    return x64_finish(load64(entry+16));
}
