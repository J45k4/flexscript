// CTAP2 CBOR commands. The caller owns the negotiated CTAPHID channel.
// A successful command publishes one complete, validated map. Local errors
// use -1..-3 (including timeout/cancel), device errors use -256-status.
import "device.flex";
import "cbor.flex";

fn fido_ctap_size(cmd,n,cap) {
    if cap<1 || n<0 || n>7608 {return 0;}
    if cmd==4 {return n==0;}
    return n>0 && (cmd==1 || cmd==2 || cmd==6);
}
fn fido_ctap_result(got,status,cap) {
    if got== -2 || got== -3 {return got;}
    if got<1 || got>7609 || status<0 || status>255 {return -1;}
    if status {return -256-status;}
    if got<2 || got-1>cap {return -1;}
    return got-1;
}
fn fido_ctap(dev,cmd,body,n,out,cap) {
    if dev<=0 || !fido_ctap_size(cmd,n,cap) || !cr_span(body,n) || !cr_span(out,cap) {return -1;}
    if n && (!fc_canonical(body,n) || fc_type(body,body+n)!=5) {return -1;}
    let w=cr_alloc(15218);if !w {return -1;}
    let r=w+7609;
    store8(w,cmd);cr_copy(w+1,body,n);
    let got=fido_hid_cbor(dev,w,n+1,r,7609);
    let size=fido_ctap_result(got,load8(r),cap);
    if size>0 {
        if fc_canonical(r+1,size) && fc_type(r+1,r+1+size)==5 {cr_copy(out,r+1,size);}
        else {size= -1;}
    }
    cr_free(w,15218);
    return size;
}

fn fido_versions(versions,end) {
    let v=fc_first(versions,end,4);if !v {return 0;}
    let n=fc_len(versions,end);let found=0;
    while n>0 {
        if fc_type(v,end)!=3 {return 0;}
        if fc_equal(v,end,"FIDO_2_0") || fc_equal(v,end,"FIDO_2_1")
            || fc_equal(v,end,"FIDO_2_1_PRE") || fc_equal(v,end,"FIDO_2_2") {found=1;}
        v=fc_next(v,end);n=n-1;
    }
    return found;
}
fn fido_get_info(dev,out,cap) {
    let n=fido_ctap(dev,4,0,0,out,cap);
    if n<=0 {return n;}
    let end=out+n;
    if !fido_versions(fc_get(out,end,1),end) || !fc_blob(fc_get(out,end,3),end,16) {return -1;}
    return n;
}
// bit 0 = protocol one, bit 1 = two, bit 2 = permission-scoped tokens.
// Never send a PIN to a device which does not advertise an enrolled PIN.
fn fido_info_protocols(p,end) {
    let options=fc_get(p,end,4);
    if !fc_true(fc_named(options,end,"clientPin"),end) {return 0;}
    // CTAP 2.1 key 0x0c requires a PIN change, and the optional
    // noMcGaPermissionsWithClientPin flag forbids both supported uses.
    // An explicitly present value must be the CBOR boolean false.
    let change=fc_get(p,end,12);
    let restricted=fc_named(options,end,"noMcGaPermissionsWithClientPin");
    if (change && load8(change)!=244) || (restricted && load8(restricted)!=244) {return 0;}
    let protocols=fc_get(p,end,6);
    let item=fc_first(protocols,end,4);if !item {return 0;}
    let n=fc_len(protocols,end);let mask=0;
    while n>0 {
        let version=fc_num(item,end,0);
        if version<1 {return 0;}
        if version<=2 {mask=mask|version;}
        item=fc_next(item,end);n=n-1;
    }
    let scoped=fc_named(options,end,"pinUvAuthToken");
    if scoped && load8(scoped)!=244 && !fc_true(scoped,end) {return 0;}
    if mask && fc_true(scoped,end) {mask=mask|4;}
    return mask;
}
fn fido_protocols(dev) {
    let w=cr_alloc(7608);if !w {return 0;}
    let n=fido_get_info(dev,w,7608);
    let mask=0;
    if n>0 {mask=fido_info_protocols(w,w+n);}
    cr_free(w,7608);
    return mask;
}
