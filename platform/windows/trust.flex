// Win64 ROOT snapshot for the native TLS verifier. Keep Wincrypt imports
// inside the Windows runtime so the Linux client can remain a static ELF.
lowering __win_chain_thunk "windows.ffi.words" "native-x86_64";
lowering __win_chain_call "machine.call1" "native-x86_64";
fn __win_chain_thunk() {return 0;}
fn __win_chain_call(thunk,args) {return 0;}

fn __win_server_root(cert,call,free) {
    // CertGetCertificateChain(NULL, cert, NULL, NULL, params, flags, NULL, out).
    // Only a single, trusted root valid for server authentication qualifies.
    store64(call+16,cert);store64(call+160,0);
    if !(__win_chain_call(__win_chain_thunk(),call)&0xffffffff) {
        // NTE_BAD_ALGID rejects this certificate. Other chain API errors
        // still invalidate the whole snapshot.
        if ffi_call_u32(__win_last_error,0,0,0,0,0,0)==0x80090008 {return 0;}
        return -1;
    }
    let chain=load64(call+160);
    if !chain {return -1;}
    let ok=!(load64(chain+4)&0xffffffff) && (load64(chain+12)&0xffffffff)==1;
    if ok {ok=(load64(load64(load64(chain+16))+12)&0xffffffff)==1;}
    ffi_call(free,chain,0,0,0,0,0);
    return ok;
}

fn __win_trust_snapshot(dll,out,capacity) {
    let open=ffi_symbol(dll,"CertOpenStore");
    let next=ffi_symbol(dll,"CertEnumCertificatesInStore");
    let release=ffi_symbol(dll,"CertFreeCertificateContext");
    let close=ffi_symbol(dll,"CertCloseStore");
    let check=ffi_symbol(dll,"CertGetCertificateChain");
    let free=ffi_symbol(dll,"CertFreeCertificateChain");
    if !open || !next || !release || !close || !check || !free {return -1;}
    // Current user's logical ROOT store, read-only, open existing.
    let store=ffi_call(open,9,0,0,0x1c000,"ROOT",0);
    if !store {return -1;}
    let call=__win_scratch()+64;
    let i=0;while i<168 {store64(call+i,0);i=i+8;}
    store64(call,check);store64(call+40,call+112);
    // Cache-only URL retrieval, no root auto-update or AIA downloads.
    store64(call+48,0x2104);store64(call+64,call+160);
    // CERT_CHAIN_PARA (base fields) and a single required serverAuth OID.
    store64(call+112,32);store64(call+128,1);
    store64(call+136,call+144);store64(call+144,"1.3.6.1.5.5.7.3.1");
    let used=0;let cert=0;let more=1;
    while more {
        // Enumeration frees the previous CERT_CONTEXT, including at EOF.
        cert=ffi_call(next,store,cert,0,0,0,0);
        if !cert {
            if ffi_call_u32(__win_last_error,0,0,0,0,0,0)!=0x80092004 {used= -1;}
            more=0;
        }else {
            let ok=__win_server_root(cert,call,free);
            let size=load64(cert+16)&0xffffffff;
            if ok<0 || (ok && (!size || size>capacity-used-8)) {
                ffi_call(release,cert,0,0,0,0,0);used= -1;more=0;
            }else if ok {
                let src=load64(cert+8);
                store64(out+used,size);used=used+8;
                i=0;while i<size {store8(out+used+i,load8(src+i));i=i+1;}
                used=used+size;
            }
        }
    }
    if !ffi_call_i32(close,store,0,0,0,0,0) {return -1;}
    return used;
}
fn __win_trust(out,capacity) {
    if !out || capacity<=0 || !__win_chain_thunk() {return -1;}
    let dll=ffi_open("crypt32.dll");if !dll {return -1;}
    let size=__win_trust_snapshot(dll,out,capacity);
    ffi_call(__win_api("FreeLibrary"),dll,0,0,0,0,0);
    return size;
}
