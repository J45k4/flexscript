// Linux AArch64 implementation of the x86-64 Linux calls used by SSH.
// Only the cross-build wrapper imports this module. The builder leaves its
// syscall instructions untouched and redirects the rest of the application.
// The compiler implements alloc directly for the selected target.
fn sa64_nr(n) {
    if n<0 || n>437 {return -1;}
    if n==0 {return 63;}    // read
    if n==1 {return 64;}    // write
    if n==2 || n==257 {return 56;} // open, openat
    if n==3 {return 57;}    // close
    if n==4 || n==6 || n==262 {return 79;} // stat, lstat, newfstatat
    if n==5 {return 80;}    // fstat
    if n==7 {return 73;}    // poll via ppoll
    if n==8 {return 62;}    // lseek
    if n==10 {return 226;}  // mprotect
    if n==11 {return 215;}  // munmap
    if n==13 {return 134;}  // rt_sigaction (default disposition)
    if n==14 {return 135;}  // rt_sigprocmask
    if n==16 {return 29;}   // ioctl
    if n==17 {return 67;}   // pread64
    if n==18 {return 68;}   // pwrite64
    if n==33 {return 24;}   // dup2 via dup3
    if n==35 {return 101;}  // nanosleep
    if n==39 {return 172;}  // getpid
    if n==41 {return 198;}  // socket
    if n==42 {return 203;}  // connect
    if n==43 {return 202;}  // accept
    if n==44 {return 206;}  // sendto
    if n==45 {return 207;}  // recvfrom
    if n==46 {return 211;}  // sendmsg
    if n==47 {return 212;}  // recvmsg
    if n==48 {return 210;}  // shutdown
    if n==49 {return 200;}  // bind
    if n==50 {return 201;}  // listen
    if n==51 {return 204;}  // getsockname
    if n==52 {return 205;}  // getpeername
    if n==53 {return 199;}  // socketpair
    if n==54 {return 208;}  // setsockopt
    if n==55 {return 209;}  // getsockopt
    if n==56 || n==57 {return 220;} // clone, fork
    if n==59 {return 221;}  // execve
    if n==60 {return 93;}   // exit
    if n==61 {return 260;}  // wait4
    if n==62 {return 129;}  // kill
    if n==63 {return 160;}  // uname
    if n==72 {return 25;}   // fcntl
    if n==73 {return 32;}   // flock
    if n==74 {return 82;}   // fsync
    if n==77 {return 46;}   // ftruncate
    if n==91 {return 52;}   // fchmod
    if n==102 {return 174;} // getuid
    if n==104 {return 176;} // getgid
    if n==107 {return 175;} // geteuid
    if n==108 {return 177;} // getegid
    if n==110 {return 173;} // getppid
    if n==111 {return 155;} // getpgrp via getpgid
    if n==112 {return 157;} // setsid
    if n==135 {return 92;}  // personality
    if n==138 {return 44;}  // fstatfs
    if n==157 {return 167;} // prctl
    if n==217 {return 61;}  // getdents64
    if n==228 {return 113;} // clock_gettime
    if n==231 {return 94;}  // exit_group
    if n==258 {return 34;}  // mkdirat
    if n==263 {return 35;}  // unlinkat
    if n==265 {return 37;}  // linkat
    if n==266 {return 36;}  // symlinkat
    if n==267 {return 78;}  // readlinkat
    if n==280 {return 88;}  // utimensat
    if n==288 {return 242;} // accept4
    if n==289 {return 74;}  // signalfd4
    if n==292 {return 24;}  // dup3
    if n==293 {return 59;}  // pipe2
    if n==302 {return 261;} // prlimit64
    if n==316 {return 276;} // renameat2
    if n==318 {return 278;} // getrandom
    if n==319 {return 279;} // memfd_create
    if n==322 {return 281;} // execveat
    if n==332 {return 291;} // statx has the same layout
    if n==436 {return 436;} // close_range
    if n==437 {return 437;} // openat2
    return -1;
}

// ARM64 swaps the O_DIRECT/O_LARGEFILE pair with O_DIRECTORY/O_NOFOLLOW.
// O_TMPFILE includes O_DIRECTORY. The permutation is its own inverse.
fn sa64_flags(flags) {
    return (flags&~0x3c000)|((flags&0xc000)<<2)|((flags&0x30000)>>2);
}

// Convert a successful 128-byte kernel stat in the caller's 144-byte buffer.
// st_dev, st_ino, st_size, st_blocks and all three timespecs already match.
fn sa64_stat(st) {
    let mode_links=load64(st+16);
    let owners=load64(st+24);
    store64(st+40,load64(st+32));                   // rdev
    store64(st+32,(owners>>32)&0xffffffff);         // gid, padding
    store64(st+24,(mode_links&0xffffffff)|(owners<<32)); // mode, uid
    store64(st+16,(mode_links>>32)&0xffffffff);     // nlink
    store64(st+56,(load64(st+56)<<32)>>32);         // signed blksize
    store64(st+120,0);store64(st+128,0);store64(st+136,0);
    return 0;
}

fn sa64_timespec(p,ms) {
    if ms<0 || ms>2147483647 {return 0;}
    store64(p,ms/1000);store64(p+8,(ms%1000)*1000000);
    return 1;
}
fn sa64_poll(fds,count,ms) {
    // The raw interactive terminal can wait indefinitely. The checked
    // runtime rejects a null timeout. Do not truncate high bits into -1.
    if ms== -1 {return syscall(73,fds,count,0,0,8,0);}
    // Both native ABIs give writable literals their own storage. SSH processes
    // are single threaded and handle signals via signalfd. Reinitializing this
    // private timespec avoids spending a checked allocation ID on every wait.
    let p="\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0";
    if !sa64_timespec(p,ms) {return -1;}
    return syscall(73,fds,count,p,0,8,0);
}

// SSH uses the original 24-byte open_how. Keep the caller's flags intact,
// including on a failed open. Never drop mode bits or resolution constraints.
fn sa64_openat2(dir,path,how,size) {
    if !how || size!=24 {return -22;}
    let p=alloc(24);if p<=0 {return -12;}
    store64(p,sa64_flags(load64(how)));
    store64(p+8,load64(how+8));store64(p+16,load64(how+16));
    let result=syscall(437,dir,path,p,24,0,0);
    syscall(215,p,24,0,0,0,0);
    return result;
}

fn ssh_a64(n,a,b,c,d,e,f) {
    let nr=sa64_nr(n);
    if nr<0 {return -38;} // ENOSYS, never issue an untranslated number
    if n==7 {return sa64_poll(a,b,c);}
    if n==437 {return sa64_openat2(a,b,c,d);}
    if n==2 {return syscall(nr,-100,a,sa64_flags(b),c,0,0);}
    if n==33 {
        if a!=b {return syscall(nr,a,b,0,0,0,0);}
        // dup2(fd,fd) verifies the descriptor, preserving FD_CLOEXEC.
        let valid=syscall(25,a,1,0,0,0,0);
        if valid<0 {return valid;}
        return a;
    }
    if n==257 {c=sa64_flags(c);}
    if n==293 {b=sa64_flags(b);}
    if n==72 && b==4 {c=sa64_flags(c);} // F_SETFL
    if n==4 || n==6 {
        c=b;b=a;a= -100;d=256*(n==6); // AT_FDCWD, AT_SYMLINK_NOFOLLOW
    }
    if n==111 {a=0;}
    // A native call cannot return through a different stack. Only support
    // the fork-style clone(SIGCHLD,NULL,NULL,NULL,NULL) used by SSH.
    if n==56 && (a!=17 || b || c || d || e) {return -22;}
    if n==57 {return syscall(nr,17,0,0,0,0,0);}
    let result=syscall(nr,a,b,c,d,e,f);
    if result<0 {return result;}
    if n==72 && b==3 {return sa64_flags(result);} // F_GETFL
    if n==5 {return sa64_stat(b);}
    if n==4 || n==6 || n==262 {return sa64_stat(c);}
    return result;
}
