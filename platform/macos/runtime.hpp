// C++17 host for the Flexscript word ABI. The shared libraries use Linux
// call numbers, flags and negative errno values. Translate at the boundary
// and use Darwin's public C API, never its private kernel call numbers.
#pragma once
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

// Integer/pointer FFI. A normal call takes six words. The extended form
// takes a descriptor [function, arg1, ... arg12] from lib/ffi-words.flex.
// Both trampolines live in the signed text segment, including on Apple silicon.
extern "C" U fs_call(U,U,U,U,U,U,U);
extern "C" U fs_words(const U*);
#if defined(__aarch64__)
asm(".text\n.p2align 2\n.private_extern _fs_call\n_fs_call:\n"
    "mov x16,x0\nmov x0,x1\nmov x1,x2\nmov x2,x3\n"
    "mov x3,x4\nmov x4,x5\nmov x5,x6\nbr x16\n"
    ".private_extern _fs_words\n_fs_words:\n"
    "sub sp,sp,#48\nstp x29,x30,[sp,#32]\nadd x29,sp,#32\n"
    "ldr x16,[x0]\nldp x8,x9,[x0,#72]\nstp x8,x9,[sp]\n"
    "ldp x8,x9,[x0,#88]\nstp x8,x9,[sp,#16]\n"
    "ldp x6,x7,[x0,#56]\nldp x4,x5,[x0,#40]\n"
    "ldp x2,x3,[x0,#24]\nldp x0,x1,[x0,#8]\nblr x16\n"
    "ldp x29,x30,[sp,#32]\nadd sp,sp,#48\nret\n");
#elif defined(__x86_64__)
asm(".text\n.private_extern _fs_call\n_fs_call:\n"
    "mov %rdi,%r10\nmov %rsi,%rdi\nmov %rdx,%rsi\nmov %rcx,%rdx\n"
    "mov %r8,%rcx\nmov %r9,%r8\nmov 8(%rsp),%r9\nxor %eax,%eax\njmp *%r10\n"
    ".private_extern _fs_words\n_fs_words:\n"
    "mov %rdi,%r10\nsub $8,%rsp\n"
    "pushq 96(%r10)\npushq 88(%r10)\npushq 80(%r10)\n"
    "pushq 72(%r10)\npushq 64(%r10)\npushq 56(%r10)\n"
    "mov 8(%r10),%rdi\nmov 16(%r10),%rsi\nmov 24(%r10),%rdx\n"
    "mov 32(%r10),%rcx\nmov 40(%r10),%r8\nmov 48(%r10),%r9\n"
    "xor %eax,%eax\ncall *(%r10)\nadd $56,%rsp\nret\n");
#else
#error macos-cxx supports arm64 and x86_64
#endif

static inline U cc_op128() { return 0; } // Linux clone is unavailable.

namespace fs_mac {
static int linux_error(int code) {
    switch (code) {
    case EAGAIN: return 11;
    case EINPROGRESS: return 115;
    case EALREADY: return 114;
    case ECONNABORTED: return 103;
    case ECONNRESET: return 104;
    case ECONNREFUSED: return 111;
    case ETIMEDOUT: return 110;
    case EADDRINUSE: return 98;
    case EADDRNOTAVAIL: return 99;
    case EHOSTUNREACH: return 113;
    case ENETUNREACH: return 101;
    case ENOTCONN: return 107;
    case ENOTSOCK: return 88;
    case EAFNOSUPPORT: return 97;
    case ENOSYS: return 38;
    case ENAMETOOLONG: return 36;
    case ELOOP: return 40;
    default: return code;
    }
}
static U result(int64_t r) { return r == -1 ? -linux_error(errno) : r; }
static int open_flags(int f) {
    return (f & 3) | (f & 64 ? O_CREAT : 0) | (f & 128 ? O_EXCL : 0) |
        (f & 512 ? O_TRUNC : 0) | (f & 1024 ? O_APPEND : 0) |
        (f & 2048 ? O_NONBLOCK : 0) | (f & 0x10000 ? O_DIRECTORY : 0) |
        (f & 0x20000 ? O_NOFOLLOW : 0) | (f & 0x80000 ? O_CLOEXEC : 0);
}
static U metadata(U nr,U file,U out,int dir=AT_FDCWD,int flags=0) {
    struct stat s;
    int rc = nr==5 ? fstat(file,&s) :
        fstatat(dir,(const char*)file,&s,nr==6 ? AT_SYMLINK_NOFOLLOW : flags);
    if (rc) return result(rc);
    U data[18] = {};
    data[0]=s.st_dev; data[1]=s.st_ino; data[2]=s.st_nlink;
    data[3]=s.st_mode | (U(s.st_uid)<<32); data[4]=s.st_gid; data[5]=s.st_rdev;
    data[6]=s.st_size; data[7]=s.st_blksize; data[8]=s.st_blocks;
    data[9]=s.st_atimespec.tv_sec; data[10]=s.st_atimespec.tv_nsec;
    data[11]=s.st_mtimespec.tv_sec; data[12]=s.st_mtimespec.tv_nsec;
    data[13]=s.st_ctimespec.tv_sec; data[14]=s.st_ctimespec.tv_nsec;
    memcpy((void*)out,data,sizeof data);
    return 0;
}

// Linux and Darwin lay out the address payload identically, but Darwin
// stores a one-byte length and one-byte family in place of sa_family_t.
static int family(int af) { return af==10 ? AF_INET6 : af; }
static void export_address(void *dst,const sockaddr *src,socklen_t n) {
    memcpy(dst,src,n);
    uint16_t af = src->sa_family==AF_INET6 ? 10 : src->sa_family;
    memcpy(dst,&af,n<2 ? n : 2);
}
static bool address(sockaddr *dst,U src,U n) {
    if (!src || n<2 || n>sizeof(sockaddr_storage)) return false;
    uint16_t af;
    memcpy(&af,(void*)src,2);
    memcpy(dst,(void*)src,n);
    dst->sa_len=n; dst->sa_family=family(af);
    return af==2 || af==10;
}
// lib/net.flex consumes Linux addrinfo records at fixed byte offsets.
// Copy the IP results before releasing the resolver's native linked list.
struct Address {
    int flags, family, type, protocol;
    socklen_t length;
    void *addr;
    const char *name;
    Address *next;
    sockaddr_storage storage;
};
static void release(Address *p) {
    while (p) { auto next=p->next; free(p); p=next; }
}
static int resolve(const char *host,const char *port,const Address *hints,Address **out) {
    addrinfo h={}, *list=nullptr;
    if (hints) {
        h.ai_flags=hints->flags; h.ai_family=family(hints->family);
        h.ai_socktype=hints->type; h.ai_protocol=hints->protocol;
    }
    int rc=getaddrinfo(host,port,hints ? &h : nullptr,&list);
    if (rc) return rc;
    *out=nullptr;
    auto tail=out;
    for (auto p=list;p;p=p->ai_next) {
        if ((p->ai_family!=AF_INET && p->ai_family!=AF_INET6) ||
            p->ai_addrlen>sizeof(sockaddr_storage)) continue;
        auto item=(Address*)calloc(1,sizeof(Address));
        if (!item) { release(*out); *out=nullptr; rc=EAI_MEMORY; break; }
        item->flags=p->ai_flags; item->family=p->ai_family==AF_INET6 ? 10 : 2;
        item->type=p->ai_socktype; item->protocol=p->ai_protocol;
        item->length=p->ai_addrlen; item->addr=&item->storage;
        export_address(item->addr,p->ai_addr,item->length);
        *tail=item; tail=&item->next;
    }
    freeaddrinfo(list);
    return rc;
}
static U configure(int fd,U flags) {
    if (fd<0) return result(fd);
    int one=1;
    if (setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&one,sizeof one) ||
        ((flags&0x80000) && fcntl(fd,F_SETFD,FD_CLOEXEC)<0) ||
        ((flags&2048) && fcntl(fd,F_SETFL,O_NONBLOCK)<0)) {
        U error=result(-1); close(fd); return error;
    }
    return fd;
}
static U network(U nr,int fd,U b,U c,U d,U e,U f) {
    sockaddr_storage storage={};
    auto addr=(sockaddr*)&storage;
    socklen_t len=sizeof storage;
    int flags=(d&64 ? MSG_DONTWAIT : 0) | (d&2 ? MSG_PEEK : 0);
    switch (nr) {
    case 41: return configure(socket(family(fd),b&15,c),b);
    case 42: case 49:
        if (!address(addr,b,c)) return -22;
        return result(nr==42 ? connect(fd,addr,c) : bind(fd,addr,c));
    case 44:
        if (e && !address(addr,e,f)) return -22;
        return result(sendto(fd,(void*)b,c,flags,e ? addr : nullptr,e ? f : 0));
    case 45: {
        int pending=0;
        if (d&32) ioctl(fd,FIONREAD,&pending);
        auto n=recvfrom(fd,(void*)b,c,flags,addr,&len);
        if (n<0) return result(n);
        if (e && f) {
            auto size=(socklen_t*)f;
            export_address((void*)e,addr,len<*size ? len : *size); *size=len;
        }
        return n==int64_t(c) && pending>n ? pending : n;
    }
    case 48: return result(shutdown(fd,b));
    case 50: return result(listen(fd,b));
    case 43: case 288: case 51: case 52: {
        int rc=nr==51 ? getsockname(fd,addr,&len) :
               nr==52 ? getpeername(fd,addr,&len) : accept(fd,addr,&len);
        if (rc<0) return result(rc);
        if (b && c) {
            auto size=(socklen_t*)c;
            export_address((void*)b,addr,len<*size ? len : *size); *size=len;
        }
        return nr==43 || nr==288 ? configure(rc,d) : 0;
    }
    case 54:
        if (b==6 && c==1) return result(setsockopt(fd,IPPROTO_TCP,TCP_NODELAY,(void*)d,e));
        if (b==1 && c==2) return result(setsockopt(fd,SOL_SOCKET,SO_REUSEADDR,(void*)d,e));
        return -92;
    case 55:
        if (b==1 && c==4) {
            if (getsockopt(fd,SOL_SOCKET,SO_ERROR,(void*)d,(socklen_t*)e)) return result(-1);
            if (*(socklen_t*)e==sizeof(int)) *(int*)d=linux_error(*(int*)d);
            return 0;
        }
        return -92;
    default: return -38;
    }
}
} // namespace fs_mac

static inline U fs_alloc(U size) {
    auto p=mmap(nullptr,size,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANON,-1,0);
    return p==MAP_FAILED ? fs_mac::result(-1) : U(p);
}
static inline U fs_syscall(U nr,U a,U b,U c,U d,U e,U f) {
    using namespace fs_mac;
    switch (nr) {
    case 0x46534f53: return a==1 ? U(fs_words) : 2;
    case 0: return result(read(a,(void*)b,c));
    case 1: return result(write(a,(void*)b,c));
    case 2: return result(open((const char*)a,open_flags(b),int(c)));
    case 3: return result(close(a));
    case 4: case 5: case 6: return metadata(nr,a,b);
    case 7: return result(poll((pollfd*)a,b,c));
    case 8: return result(lseek(a,b,c));
    case 9: {
        int flags=(d&1 ? MAP_SHARED : MAP_PRIVATE) | (d&32 ? MAP_ANON : 0);
        auto p=mmap((void*)a,b,c,flags,d&32 ? -1 : int(e),f);
        return p==MAP_FAILED ? result(-1) : U(p);
    }
    case 10: return result(mprotect((void*)a,b,c));
    case 11: return result(munmap((void*)a,b));
    case 13:
        if (a!=SIGPIPE || !b || c || *(U*)b>1) return -38;
        return signal(SIGPIPE,*(U*)b ? SIG_IGN : SIG_DFL)==SIG_ERR ? result(-1) : 0;
    case 16:
        if (b!=0x5421 && b!=0x541b) return -25;
        return result(ioctl(a,b==0x5421 ? FIONBIO : FIONREAD,(void*)c));
    case 21: return result(access((const char*)a,b));
    case 35: return result(nanosleep((timespec*)a,(timespec*)b));
    case 39: return getpid();
    case 60: case 231: _exit(a);
    case 72: {
        if (b==1 || b==2) return result(fcntl(a,int(b),int(c)));
        if (b==4) return result(fcntl(a,F_SETFL,open_flags(c)));
        if (b!=3) return -22;
        int flags=fcntl(a,F_GETFL);
        if (flags<0) return result(-1);
        return (flags&3) | (flags&O_NONBLOCK ? 2048 : 0) | (flags&O_APPEND ? 1024 : 0);
    }
    case 74: return result(fsync(a));
    case 77: return result(ftruncate(a,b));
    case 79: return getcwd((char*)a,b) ? strlen((char*)a)+1 : result(-1);
    case 82: return result(rename((const char*)a,(const char*)b));
    case 83: return result(mkdir((const char*)a,b));
    case 84: return result(rmdir((const char*)a));
    case 87: return result(unlink((const char*)a));
    case 160:
        if (a==4) return result(setrlimit(RLIMIT_CORE,(rlimit*)b));
        return -38;
    case 186: {
        uint64_t id;
        int rc=pthread_threadid_np(nullptr,&id);
        return rc ? -linux_error(rc) : id;
    }
    case 228:
        if (a>1) return -22;
        return result(clock_gettime(a ? CLOCK_MONOTONIC : CLOCK_REALTIME,(timespec*)b));
    case 262: // newfstatat, including the no-follow check before atomic saves
        if (d&~U(0x100)) return -22;
        return metadata(nr,b,c,int(a)==-100 ? AT_FDCWD : int(a),d ? AT_SYMLINK_NOFOLLOW : 0);
    case 318: arc4random_buf((void*)a,b); return b;
    default: return network(nr,a,b,c,d,e,f);
    }
}

static inline U fs_open(U name) {
    const char *lib=(const char*)name;
    if (!strcmp(lib,"libc.so.6") || !strcmp(lib,"libm.so.6"))
        return U(dlopen("/usr/lib/libSystem.B.dylib",RTLD_NOW));
    const char *framework=nullptr;
    if (!strcmp(lib,"libSDL2-2.0.so.0")) { framework="SDL2"; lib="libSDL2.dylib"; }
    else if (!strcmp(lib,"libSDL2_ttf-2.0.so.0")) { framework="SDL2_ttf"; lib="libSDL2_ttf.dylib"; }
    else if (!strcmp(lib,"libfontconfig.so.1")) lib="libfontconfig.1.dylib";
    else if (!strcmp(lib,"libfreetype.so.6")) lib="libfreetype.6.dylib";
    else if (!strcmp(lib,"libharfbuzz.so.0")) lib="libharfbuzz.0.dylib";
    else return U(dlopen(lib,RTLD_NOW));
    char path[128];
    if (framework) {
        const char *roots[]={"@executable_path/Frameworks","/Library/Frameworks"};
        for (auto root : roots) {
            snprintf(path,sizeof path,"%s/%s.framework/%s",root,framework,framework);
            if (auto h=dlopen(path,RTLD_NOW)) return U(h);
        }
    }
    const char *prefixes[]={"/opt/homebrew/lib/","/usr/local/lib/"};
    for (auto prefix : prefixes) {
        snprintf(path,sizeof path,"%s%s",prefix,lib);
        if (auto h=dlopen(path,RTLD_NOW)) return U(h);
    }
    return U(dlopen(lib,RTLD_NOW));
}
static inline U fs_symbol(U lib,U name) {
    const char *key=(const char*)name;
    if (!strcmp(key,"getaddrinfo")) return U(fs_mac::resolve);
    if (!strcmp(key,"freeaddrinfo")) return U(fs_mac::release);
    return U(dlsym((void*)lib,key));
}
