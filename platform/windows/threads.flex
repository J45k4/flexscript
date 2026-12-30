// Windows-only bridge used by libs/thread.flex. Keep native_callback out of
// the portable import graph so merely importing "thread" still works in a VM.
global __win_get_tid=0;
global __win_switch_thread=0;
global __win_wait_address=0;
global __win_wake_single=0;
global __win_wake_all=0;
global __win_wait_values=0;

lowering __win_set_tid "atomic.exchange32" "native-x86_64";
fn __win_set_tid(address,value) {return -38;}

// Called before main. These slots remain immutable during worker execution.
fn __win_thread_init() {
    __win_get_tid=__win_api("GetCurrentThreadId");
    __win_switch_thread=__win_api("SwitchToThread");
    let sync=ffi_open("api-ms-win-core-synch-l1-2-0.dll");
    if sync {
        __win_wait_address=ffi_symbol(sync,"WaitOnAddress");
        __win_wake_single=ffi_symbol(sync,"WakeByAddressSingle");
        __win_wake_all=ffi_symbol(sync,"WakeByAddressAll");
    }
    // Avoid allocating a comparison buffer on each contended mutex wait.
    __win_wait_values=alloc(24);
    if __win_wait_values>0 {
        store64(__win_wait_values+8,1);
        store64(__win_wait_values+16,2);
    }
    return 0;
}
fn __win_tid() {return ffi_call_u32(__win_get_tid,0,0,0,0,0,0);}
fn __win_yield() {ffi_call_i32(__win_switch_thread,0,0,0,0,0,0);return 0;}

// CreateThread passes one argument. Only the record pointer is meaningful
// on entry. Forward all six words according to the public callback contract.
fn __win_thread_entry(record,b,c,d,e,f) {
    __win_set_tid(record+16,__win_tid());
    let result=ffi_call(load64(record),load64(record+8),0,0,0,0,0);
    store64(record+24,result);
    __win_scratch_release();
    // Do not mistake a subsequently recycled Windows TID for a self-join.
    __win_set_tid(record+16,0);
    return 0;
}
fn __win_thread_create(record,size) {
    if record<=0 || size<65536 || size>1073741824 {return -22;}
    // STACK_SIZE_PARAM_IS_A_RESERVATION. Windows grows and releases the
    // stack and supplies its own guard page in the reservation.
    let entry=native_callback(__win_thread_entry);
    let h=ffi_call(__win_api("CreateThread"),0,size+4096,entry,record,0x10000,0);
    if !h {return __win_errno();}
    store64(record+32,h);
    return 0;
}
fn __win_thread_wait(record) {
    let h=load64(record+32);
    let status=ffi_call_u32(__win_api("WaitForSingleObject"),h,0xffffffff,0,0,0,0);
    if status!=0 {return __win_errno();}
    return __win_close(h);
}

// Map the in-process 32-bit WAIT and WAKE operations the SDK uses. Win32
// wakes can be spurious and return no waiter count. Callers retry the CAS.
fn __win_futex(address,operation,value,timeout) {
    if address<=0 || (address&3) {return -22;}
    if !__win_wait_address || !__win_wake_single || !__win_wake_all {return -38;}
    if operation==1 || operation==129 {
        if value<0 {return -22;}
        if value==1 {ffi_call(__win_wake_single,address,0,0,0,0,0);}
        else if value>1 {ffi_call(__win_wake_all,address,0,0,0,0,0);}
        return 0;
    }
    if operation!=0 && operation!=128 {return -38;}
    let ms=0xffffffff;
    if timeout {
        let seconds=load64(timeout);let ns=load64(timeout+8);
        if seconds<0 || ns<0 || ns>=1000000000 {return -22;}
        ms=0xfffffffe;
        if seconds<=4294967 {
            ms=seconds*1000+(ns+999999)/1000000;
            if ms>0xfffffffe {ms=0xfffffffe;}
        }
    }
    value=value&0xffffffff;
    let local=value>2 || __win_wait_values<=0;
    let expected=__win_wait_values+value*8;
    if local {
        expected=alloc(8);if expected<=0 {return -12;}
        store64(expected,value);
    }
    let ok=ffi_call_i32(__win_wait_address,address,expected,4,ms,0,0);
    let result=0;
    if !ok {
        let code=ffi_call_u32(__win_last_error,0,0,0,0,0,0);
        if code==1460 {result=-110;}else {result=-5;}
    }
    if local {ffi_call(__win_release,expected,0,0x8000,0,0,0);}
    return result;
}
