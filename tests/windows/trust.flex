// Read the local Windows trust snapshot without making a network request.
import "tls/trust.flex";

// Exercise the actual chain-call boundary without depending on which
// certificate algorithms the runner has installed.
global test_set_error=0;
fn test_chain_failure(engine,error,time,store,params,flags) {
    ffi_call(test_set_error,error,0,0,0,0,0);
    return 0;
}

fn main() {
    test_set_error=ffi_symbol(ffi_open("kernel32.dll"),"SetLastError");
    let call=alloc(168);
    if !test_set_error || call<=0 {return 5;}
    store64(call,native_callback(test_chain_failure));
    if __win_server_root(0x80090008,call,0)!=0 {return 6;} // NTE_BAD_ALGID
    if __win_server_root(8,call,0)!= -1 {return 7;} // ERROR_NOT_ENOUGH_MEMORY
    syscall(11,call,168,0,0,0,0);
    let t=tls_trust_system();
    let count=tls_trust_count(t);
    if count<1 || count>tt_max_count() {return 1;}
    let i=0;
    while i<count {
        let p=tls_trust_data(t,i);let n=tls_trust_size(t,i);
        if !p || !tt_frame(p,n) {return 2;}
        i=i+1;
    }
    let copy=tls_trust_der(tls_trust_data(t,0),tls_trust_size(t,0));
    tls_trust_free(t);
    if tls_trust_count(copy)!=1 {return 3;}
    tls_trust_free(copy);
    let bytes=alloc(32);
    if bytes<=0 || syscall(318,bytes,32,0,0,0,0)!=32 {return 4;}
    return syscall(11,bytes,32,0,0,0,0);
}
