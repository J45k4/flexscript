// Row dependencies shared by the AVC encoder and HEVC decoder.
import "../thread/atomic.flex";
import "common.flex";

// Exactly one row waits for its predecessor. Use a waiter bit to avoid
// waking the kernel when the next row is already far enough behind.
global VID_WPP_WAIT=0x40000000;
global VID_WPP_FAIL=0x20000000;
fn vid_wpp_publish(r,col) {
    if atomic_exchange32(r,col)&VID_WPP_WAIT {syscall(202,r,129,1,0,0,0);}
    return 0;
}
fn vid_wpp_wait(r,goal) {
    while 1 {
        let cur=atomic_load32(r);
        if cur&VID_WPP_FAIL {return 0;}
        if (cur&65535)>=goal {return 1;}
        let expected=cur|VID_WPP_WAIT;
        if cur==expected || atomic_compare_exchange32(r,cur,expected)==cur {
            syscall(202,r,128,expected,0,0,0);
        }
    }
    return 0;
}

// Respect the calling thread's affinity and leave a few blocks of lead
// per row. An unavailable affinity query selects serial execution.
fn vid_wpp_threads(cols,rows) {
    let mask=alloc(128);if mask<=0 {return 0;}
    let size=syscall(204,0,128,mask,0,0,0);let cpus=0;let i=0;
    while i<size {
        let bits=load8(mask+i);
        while bits {bits=bits&(bits-1);cpus=cpus+1;}
        i=i+1;
    }
    syscall(11,mask,128,0,0,0,0);
    return vid_min(vid_min(cpus,12),vid_min(rows,cols/3));
}
