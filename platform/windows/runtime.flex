import "sockets.flex";
import "threads.flex";
import "trust.flex";
// Native Windows x64 process startup, file I/O and SDK services. The compiler
// links this module only for Windows. The Win64 FFI adapter supplies two
// additional NULL arguments to CreateFileW and WideCharToMultiByte.
global __win_kernel = 0;
global __win_last_error = 0;
global __win_to_utf8 = 0;
global __win_to_wide = 0;
global __win_read_file = 0;
global __win_write_file = 0;
global __win_release = 0;
global __win_tls=0;
global __win_tls_get=0;
global __win_tls_set=0;
global __win_fd_lock=0;
global __win_nt_open=0;
global __win_counter=0;
global __win_frequency=0;
global __win_random=0;
global __win_fds = 0;
global __win_executable = 0;
global __win_executable_size = 0;

fn __win_api(name) {
    return ffi_symbol(__win_kernel, name);
}

fn __win_exit(status) {
    ffi_call(__win_api("ExitProcess"), status, 0, 0, 0, 0, 0);
    return 0;
}

// Win32 I/O reports counts and paths through caller-owned buffers.
// Worker threads lazily acquire distinct storage and release it on return.
fn __win_scratch() {
    let p=ffi_call(__win_tls_get,__win_tls,0,0,0,0,0);
    if p {return p;}
    p=alloc(64+65536*2);
    if p<=0 || !ffi_call_i32(__win_tls_set,__win_tls,p,0,0,0,0) {return __win_exit(127);}
    return p;
}
fn __win_scratch_release() {
    let p=ffi_call(__win_tls_get,__win_tls,0,0,0,0,0);
    if p {
        ffi_call(__win_tls_set,__win_tls,0,0,0,0,0);
        ffi_call(__win_release,p,0,0x8000,0,0,0);
    }
    return 0;
}
fn __win_init() {
    if __win_fds { return 0; }
    __win_kernel = ffi_open("kernel32.dll");
    __win_last_error = __win_api("GetLastError");
    __win_to_utf8 = __win_api("WideCharToMultiByte");
    __win_to_wide = __win_api("MultiByteToWideChar");
    __win_read_file = __win_api("ReadFile");
    __win_write_file = __win_api("WriteFile");
    __win_release = __win_api("VirtualFree");
    __win_tls=ffi_call_u32(__win_api("TlsAlloc"),0,0,0,0,0,0);
    __win_tls_get=__win_api("TlsGetValue");
    __win_tls_set=__win_api("TlsSetValue");
    __win_random=ffi_symbol(ffi_open("bcrypt.dll"),"BCryptGenRandom");
    __win_nt_open=ffi_symbol(ffi_open("ntdll.dll"),"NtOpenFile");
    __win_fds=alloc(1024*16+8);
    if __win_fds<=0 || __win_tls==0xffffffff {return __win_exit(127);}
    __win_fd_lock=__win_fds+1024*16;
    __win_counter=__win_api("QueryPerformanceCounter");
    let frequency=__win_scratch();
    if !ffi_call_i32(__win_api("QueryPerformanceFrequency"),frequency,0,0,0,0,0) {return __win_exit(127);}
    __win_frequency=load64(frequency);
    __win_thread_init();
    __win_socket_init();
    let standard = __win_api("GetStdHandle");
    let i = 0;
    while i < 3 {
        let handle = ffi_call(standard, -10 - i, 0, 0, 0, 0, 0);
        if handle != -1 { store64(__win_fds + i * 16, handle); }
        i = i + 1;
    }
    // Populate the shared path once, before any user thread can read it.
    if __win_readlink("/proc/self/exe",__win_scratch(),1)<0 {return __win_exit(127);}
    return 0;
}

fn __win_wlen(text) {
    let p = text;
    while load8(p) || load8(p + 1) { p = p + 2; }
    return (p - text) / 2;
}

fn __win_argv() {
    __win_init();
    let __win_tmp=__win_scratch();
    let shell = ffi_open("shell32.dll");
    if !shell { return __win_exit(127); }
    let split = ffi_symbol(shell, "CommandLineToArgvW");
    if !split { return __win_exit(127); }
    let line = ffi_call(__win_api("GetCommandLineW"), 0, 0, 0, 0, 0, 0);
    let args = ffi_call(split, line, __win_tmp, 0, 0, 0, 0);
    let argc = load64(__win_tmp) & 0xffffffff;
    let env = ffi_call(__win_api("GetEnvironmentStringsW"), 0, 0, 0, 0, 0, 0);
    if !args || !env { return __win_exit(127); }

    // One allocation for argc, argv[], NULL, envp[], NULL and all strings.
    // Each UTF-16 code unit produces at most three UTF-8 bytes.
    let units = 0;
    let i = 0;
    while i < argc {
        units = units + __win_wlen(load64(args + i * 8)) + 1;
        i = i + 1;
    }
    let envc = 0;
    let p = env;
    while load8(p) || load8(p + 1) {
        let size = __win_wlen(p) + 1;
        units = units + size;
        envc = envc + 1;
        p = p + size * 2;
    }
    let base = (argc + envc + 3) * 8;
    let block = alloc(base + units * 3);
    if block <= 0 { return __win_exit(127); }
    store64(block, argc);
    let bytes = block + base;
    p = env;
    i = 0;
    while i < argc + envc {
        let src = p;
        let slot = i + 1;
        if i < argc { src = load64(args + i * 8); }
        else {
            slot = slot + 1;
            p = p + (__win_wlen(p) + 1) * 2;
        }
        store64(block + slot * 8, bytes);
        let n = ffi_call_i32(__win_to_utf8, 65001, 128, src, -1, bytes, block + base + units * 3 - bytes);
        if n <= 0 { return __win_exit(127); }
        bytes = bytes + n;
        i = i + 1;
    }
    ffi_call(__win_api("LocalFree"), args, 0, 0, 0, 0, 0);
    ffi_call(__win_api("FreeEnvironmentStringsW"), env, 0, 0, 0, 0, 0);
    return block;
}

fn __win_errno() {
    // Resolve GetLastError during startup so symbol lookup cannot clobber it.
    let code = ffi_call_u32(__win_last_error, 0, 0, 0, 0, 0, 0);
    if code == 2 || code == 3 || code == 15 { return -2; }
    if code == 5 || code == 32 || code == 33 { return -13; }
    if code == 6 { return -9; }
    if code == 8 || code == 14 { return -12; }
    if code == 80 || code == 183 { return -17; }
    if code == 87 || code == 123 { return -22; }
    if code == 109 { return -32; }
    if code == 112 { return -28; }
    if code == 206 { return -36; }
    if code == 267 { return -20; }
    return -5;
}

fn __win_handle(fd) {
    if fd < 0 || fd >= 1024 { return 0; }
    return load64(__win_fds + fd * 16);
}

fn __win_close(handle) {
    if !ffi_call_i32(__win_api("CloseHandle"), handle, 0, 0, 0, 0, 0) { return __win_errno(); }
    return 0;
}

fn __win_truncate(handle, size) {
    let __win_tmp=__win_scratch();
    if size < 0 { return -22; }
    // FileEndOfFileInfo changes the length without moving the file pointer.
    store64(__win_tmp, size);
    if !ffi_call_i32(__win_api("SetFileInformationByHandle"), handle, 6, __win_tmp, 8, 0, 0) {
        return __win_errno();
    }
    return 0;
}

fn __win_open_handle(path, flags, metadata) {
    let __win_tmp=__win_scratch();let __win_wide=__win_tmp+64;
    if !ffi_call_i32(__win_to_wide, 65001, 8, path, -1, __win_wide, 32768) { return -22; }
    let access = 0x80000000;
    if (flags & 3) == 1 { access = 0x40000080; }
    if (flags & 3) == 2 { access = 0xc0000000; }
    if (flags & 3) == 3 { return -22; }
    if metadata { access = 0; }
    let disposition = 3; // OPEN_EXISTING
    if flags & 64 {
        disposition = 4; // OPEN_ALWAYS
        if flags & 128 { disposition = 1; } // CREATE_NEW
    }
    let attributes = 0x80;
    if metadata || (flags & 0x10000) { attributes = attributes | 0x02000000; }
    if flags & 0x20000 { attributes = attributes | 0x00200000; }
    let handle = ffi_call(__win_api("CreateFileW"), __win_wide, access, 7, 0, disposition, attributes);
    if handle == -1 { return __win_errno(); }

    // Open the reparse point itself for O_NOFOLLOW. Validate this same handle
    // before any truncation, including when a link was swapped in concurrently.
    let error = 0;
    if !metadata && (flags & 0x30000) {
        if !ffi_call_i32(__win_api("GetFileInformationByHandle"), handle, __win_tmp, 0, 0, 0, 0) {
            error = __win_errno();
        } else {
            let attrs = load64(__win_tmp);
            if (flags & 0x20000) && (attrs & 0x400) { error = -40; }
            if (flags & 0x10000) && !(attrs & 16) { error = -20; }
        }
    }
    if !error && (flags & 512) { error = __win_truncate(handle, 0); }
    if error { __win_close(handle); return error; }
    return handle;
}

fn __win_open(path, flags) {
    let handle = __win_open_handle(path, flags, 0);
    if handle < 0 { return handle; }
    return __win_register_file(handle,flags);
}

// Asset dependencies use read-only openat, one component at a time. Keep
// the parent directory handle as the root, even if the directory is moved.
fn __win_child(fd,path,flags) {
    let parent=__win_handle(fd);
    if !parent {return -9;}
    if !__win_nt_open || !(flags&0x20000) || (flags& ~0xb0900) {return -38;}
    let i=0;
    while load8(path+i) {
        let c=load8(path+i);
        if c==47 || c==92 || c==58 || i>=1020 {return -22;}
        i=i+1;
    }
    if !i || (load8(path)==46 && (i==1 || (i==2 && load8(path+1)==46))) {return -22;}
    let tmp=__win_scratch();
    let wide=tmp+96;
    let n=ffi_call_i32(__win_to_wide,65001,8,path,-1,wide,256);
    if n<=1 {return -22;}
    // OBJECT_ATTRIBUTES, UNICODE_STRING, IO_STATUS_BLOCK and out HANDLE.
    store64(tmp,48);store64(tmp+8,parent);store64(tmp+16,tmp+48);
    store64(tmp+24,0x40);store64(tmp+32,0);store64(tmp+40,0);
    store64(tmp+48,((n-1)*2)|((n*2)<<16));store64(tmp+56,wide);
    // FILE_OPEN_REPARSE_POINT | FILE_SYNCHRONOUS_IO_NONALERT
    let status=ffi_call_i32(__win_nt_open,tmp+80,0x120089,tmp,tmp+64,7,0x200020);
    if status<0 {return -5;}
    let child=load64(tmp+80);
    if !ffi_call_i32(__win_api("GetFileInformationByHandle"),child,tmp,0,0,0,0) {
        __win_close(child);return -5;
    }
    if load64(tmp)&0x400 {__win_close(child);return -40;}
    if (flags&0x10000) && !(load64(tmp)&16) {__win_close(child);return -20;}
    return __win_register_file(child,flags);
}

fn __win_register_file(handle,flags) {
    ffi_call(__win_api("AcquireSRWLockExclusive"),__win_fd_lock,0,0,0,0,0);
    let fd = 0;
    while fd < 1024 && __win_handle(fd) { fd = fd + 1; }
    if fd<1024 {
        store64(__win_fds + fd * 16 + 8, flags);
        store64(__win_fds + fd * 16, handle);
    }
    ffi_call(__win_api("ReleaseSRWLockExclusive"),__win_fd_lock,0,0,0,0,0);
    if fd==1024 {__win_close(handle);return -24;}
    return fd;
}

fn __win_filetime(dest, ticks) {
    ticks = ticks - 116444736000000000;
    store64(dest, ticks / 10000000);
    store64(dest + 8, (ticks % 10000000) * 100);
    return 0;
}

fn __win_fstat(handle, dest) {
    let i = 0;
    while i < 144 { store64(dest + i, 0); i = i + 8; }
    let kind = ffi_call_u32(__win_api("GetFileType"), handle, 0, 0, 0, 0, 0);
    if kind == 2 { store64(dest + 24, 0x21b6); return 0; }
    if kind == 3 { store64(dest + 24, 0x11b6); return 0; }
    let info = __win_scratch();
    if !ffi_call_i32(__win_api("GetFileInformationByHandle"), handle, info, 0, 0, 0, 0) {
        return __win_errno();
    }
    // BY_HANDLE_FILE_INFORMATION -> Linux x86-64 stat. Device and inode are
    // the volume serial and 64-bit file index, also for hard-link aliases.
    let attrs = load64(info);
    let mode = 0x81b6;
    if attrs & 16 { mode = 0x41ff; }
    if attrs & 0x400 { mode = 0xa1ff; }
    if attrs & 1 { mode = mode & ~0x92; }
    let size = (load64(info + 32) << 32) | (load64(info + 36) & 0xffffffff);
    store64(dest, load64(info + 28) & 0xffffffff);
    store64(dest + 8, (load64(info + 44) << 32) | (load64(info + 48) & 0xffffffff));
    store64(dest + 16, load64(info + 40) & 0xffffffff);
    store64(dest + 24, mode);
    store64(dest + 48, size);
    store64(dest + 56, 4096);
    store64(dest + 64, (size + 511) / 512);
    __win_filetime(dest + 72, load64(info + 12));
    __win_filetime(dest + 88, load64(info + 20));
    __win_filetime(dest + 104, load64(info + 4));
    return 0;
}

fn __win_readlink(path, dest, capacity) {
    let name = "/proc/self/exe";
    let i = 0;
    while load8(name + i) && load8(name + i) == load8(path + i) { i = i + 1; }
    if load8(name + i) != load8(path + i) { return -2; }
    if capacity <= 0 { return -22; }
    if !__win_executable {
        let __win_wide=__win_scratch()+64;
        let n = ffi_call_u32(__win_api("GetModuleFileNameW"), 0, __win_wide, 32768, 0, 0, 0);
        if !n || n >= 32768 { return -36; }
        let text = alloc(n * 3);
        if text <= 0 { return -12; }
        __win_executable_size = ffi_call_i32(__win_to_utf8, 65001, 128, __win_wide, n, text, n * 3);
        if !__win_executable_size { ffi_call(__win_release, text, 0, 0x8000, 0, 0, 0); return -22; }
        __win_executable = text;
    }
    i = 0;
    while i < __win_executable_size && i < capacity {
        let c = load8(__win_executable + i);
        if c == 92 { c = 47; }
        store8(dest + i, c);
        i = i + 1;
    }
    return i;
}

fn __win_getcwd(dest, capacity) {
    let __win_wide=__win_scratch()+64;
    if capacity<=0 || capacity>0x7fffffff {return -22;}
    let n=ffi_call_u32(__win_api("GetCurrentDirectoryW"),32768,__win_wide,0,0,0,0);
    if !n {return __win_errno();}
    if n>=32768 {return -34;}
    let bytes=ffi_call_i32(__win_to_utf8,65001,128,__win_wide,-1,dest,capacity);
    if !bytes {return -34;}
    let i=0;
    while i<bytes {
        if load8(dest+i)==92 {store8(dest+i,47);}
        i=i+1;
    }
    return bytes;
}

fn __win_syscall(n, a, b, c, d, e, f) {
    if n==0x46534f53 {return 1;}
    if n==0x46534341 {return __win_trust(a,b);}
    if n==186 {return __win_tid();}
    if n==24 {return __win_yield();}
    if n==202 {return __win_futex(a,b,c,d);}
    if n==0x46535401 {return __win_thread_create(a,b);}
    if n==0x46535402 {return __win_thread_wait(a);}
    if n==0x46534e01 {return __win_dns_start(a,b);}
    if n==0x46534e02 {return __win_dns_poll(a,b);}
    if n==0x46534e03 {return __win_dns_free(a);}
    if n==7 || (n>=41 && n<=55) || n==288 ||
       (a>=1024 && (n==0 || n==1 || n==3 || n==16 || n==72)) {
        return __win_socket_call(n,a,b,c,d,e,f);
    }
    if n == 60 || n == 231 { return __win_exit(a); }
    if n == 11 {
        if !ffi_call_i32(__win_release, a, 0, 0x8000, 0, 0, 0) { return -22; }
        return 0;
    }
    if n==318 {
        if !__win_random || b<0 || b>0x7fffffff || (c& ~1) {return -22;}
        if !b {return 0;}
        if ffi_call_i32(__win_random,0,a,b,2,0,0)!=0 {return -5;}
        return b;
    }
    if n==35 {
        let sec=load64(a);let ns=load64(a+8);
        if sec<0 || sec>4294966 || ns<0 || ns>=1000000000 {return -22;}
        ffi_call(__win_api("Sleep"),sec*1000+(ns+999999)/1000000,0,0,0,0,0);
        return 0;
    }
    if n==257 && a== -100 {return __win_open(b,c);}
    if n==257 {return __win_child(a,b,c);}
    if n==262 && a== -100 && (d==0 || d==256) {
        n=4;if d {n=6;}
        a=b;b=c;
    }
    let __win_tmp=__win_scratch();
    if n==82 || n==87 {
        let first=__win_tmp+64;let second=first+65536;
        if !ffi_call_i32(__win_to_wide,65001,8,a,-1,first,32768) {return -22;}
        if n==82 {
            if !ffi_call_i32(__win_to_wide,65001,8,b,-1,second,32768) {return -22;}
            if !ffi_call_i32(__win_api("MoveFileExW"),first,second,1,0,0,0) {return __win_errno();}
        }else if !ffi_call_i32(__win_api("DeleteFileW"),first,0,0,0,0,0) {return __win_errno();}
        return 0;
    }
    if n == 2 { return __win_open(a, b); }
    if n == 4 || n == 6 {
        let flags = 0;
        if n == 6 { flags = 0x20000; }
        let file = __win_open_handle(a, flags, 1);
        if file < 0 { return file; }
        let result = __win_fstat(file, b);
        __win_close(file);
        return result;
    }
    if n == 39 { return ffi_call_u32(__win_api("GetCurrentProcessId"), 0, 0, 0, 0, 0, 0); }
    if n == 79 { return __win_getcwd(a, b); }
    if n == 89 { return __win_readlink(a, b, c); }
    if n == 90 { return 0; } // No POSIX mode bits.
    if n == 228 {
        if a == 0 {
            ffi_call(__win_api("GetSystemTimeAsFileTime"), __win_tmp, 0, 0, 0, 0, 0);
            return __win_filetime(b, load64(__win_tmp));
        }
        if a != 1 { return -22; }
        if !ffi_call_i32(__win_counter,__win_tmp,0,0,0,0,0) {return -5;}
        let ticks=load64(__win_tmp);
        store64(b,ticks/__win_frequency);
        store64(b+8,(ticks%__win_frequency)*1000000000/__win_frequency);
        return 0;
    }
    if n != 0 && n != 1 && n != 3 && n != 5 && n != 8 && n != 74 && n != 77 && n != 91 {
        return -38;
    }
    let handle = __win_handle(a);
    if !handle { return -9; }
    if n == 3 {
        ffi_call(__win_api("AcquireSRWLockExclusive"),__win_fd_lock,0,0,0,0,0);
        handle=__win_handle(a);
        store64(__win_fds + a * 16, 0);
        ffi_call(__win_api("ReleaseSRWLockExclusive"),__win_fd_lock,0,0,0,0,0);
        if !handle {return -9;}
        return __win_close(handle);
    }
    if n == 5 { return __win_fstat(handle, b); }
    if n == 8 {
        if !ffi_call_i32(__win_api("SetFilePointerEx"), handle, b, __win_tmp, c, 0, 0) { return __win_errno(); }
        return load64(__win_tmp);
    }
    if n == 74 {
        if !ffi_call_i32(__win_api("FlushFileBuffers"), handle, 0, 0, 0, 0, 0) { return __win_errno(); }
        return 0;
    }
    if n == 77 { return __win_truncate(handle, b); }
    if n == 91 { return 0; }
    if c < 0 { return -22; }
    if c > 0x7ffff000 { c = 0x7ffff000; }
    let op = __win_read_file;
    if n == 1 {
        op = __win_write_file;
        if load64(__win_fds + a * 16 + 8) & 1024 {
            if !ffi_call_i32(__win_api("SetFilePointerEx"), handle, 0, 0, 2, 0, 0) { return __win_errno(); }
        }
    }
    if !ffi_call_i32(op, handle, b, c, __win_tmp, 0, 0) {
        let error = __win_errno();
        if !n && error == -32 { return 0; } // Broken stdin pipe denotes EOF.
        return error;
    }
    return load64(__win_tmp) & 0xffffffff;
}
