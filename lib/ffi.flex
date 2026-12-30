import "platform/host.flex";
// Integer and pointer FFI for Linux and Windows x86-64.
// ffi_open(name), ffi_symbol(handle,name), and ffi_call[_i32|_u32]
// (pointer,a,b,c,d,e,f) are provided by the compiler. Unused arguments are zero.
global ffi_close_library=0;
global ffi_close_symbol=0;
fn ffi_close(handle) {
    if !handle {return -1;}
    if !ffi_close_symbol {
        let name="libc.so.6";let symbol="dlclose";
        if platform_windows() {name="kernel32.dll";symbol="FreeLibrary";}
        ffi_close_library=ffi_open(name);if !ffi_close_library {return -1;}
        ffi_close_symbol=ffi_symbol(ffi_close_library,symbol);if !ffi_close_symbol {return -1;}
    }
    let result=ffi_call_i32(ffi_close_symbol,handle,0,0,0,0,0);
    if platform_windows() {if result {return 0;}return -1;}
    return result;
}
