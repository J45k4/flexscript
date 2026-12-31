// OS of the executing program. A cross compiler chooses its output
// independently. Keep the query usable by the original Linux seed.
global PLATFORM_LINUX=0;
global PLATFORM_WINDOWS=1;
global PLATFORM_MACOS=2;
fn platform_os() {
    let os=syscall(0x46534f53,0,0,0,0,0,0);
    // Linux has no such system call. The portable VM returns zero.
    if os<0 {return PLATFORM_LINUX;}
    return os;
}
fn platform_windows() {return platform_os()==PLATFORM_WINDOWS;}
fn platform_macos() {return platform_os()==PLATFORM_MACOS;}
