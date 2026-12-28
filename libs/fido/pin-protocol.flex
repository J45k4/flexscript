// CTAP 2.1 clientPIN policy and canonical request/response fields.
// Only call the response readers with maps already validated by fido_ctap.
import "cbor.flex";
import "pin-crypto.flex";

fn fpin_protocol(mask) {
    if mask<0 || mask>7 {return 0;}
    if mask&2 {return 2;}
    return mask&1;
}
fn fpin_token_command(mask,permission) {
    if !fpin_protocol(mask) || (permission!=1 && permission!=2) {return 0;}
    if mask&4 {return 9;} // getPinUvAuthTokenUsingPinWithPermissions
    return 5;             // getPinToken
}

// The caller supplies the original PIN in NFC. Count UTF-8 scalar values
// and reject a trailing zero before making any device request (6.5.1).
fn fpin_pin_bytes(pin,n) {
    return n>=4 && n<=63 && cr_span(pin,n) && load8(pin+n-1)!=0;
}
fn fpin_valid_pin(pin,n) {
    if !fpin_pin_bytes(pin,n) {return 0;}
    let at=0;let count=0;
    while at<n {
        let c=unicode_utf8_read(pin,n,at);
        if c<0 {return 0;}
        at=at+(c&7);
        count=count+1;
    }
    return count>=4;
}

fn fpin_key_request(w,protocol) {
    if protocol!=1 && protocol!=2 {return -1;}
    fc_map(w,2);
    fc_int(w,1);fc_int(w,protocol);
    fc_int(w,2);fc_int(w,2); // getKeyAgreement
    return fc_size(w);
}
fn fpin_key_fields(count,kty,alg,curve) {
    return count==5 && kty==2 && alg== -25 && curve==1;
}
// fido_ctap has validated the entire response as a canonical map. Require
// exactly the five COSE EC2 fields. crypto_p256 checks the point itself.
fn fpin_read_key(response,end,peer) {
    let k=fc_get(response,end,1);
    if !fpin_key_fields(fc_len(k,end),fc_num(fc_get(k,end,1),end,0),
        fc_num(fc_get(k,end,3),end,0),fc_num(fc_get(k,end,-1),end,0)) {return 0;}
    let x=fc_blob(fc_get(k,end,-2),end,32);
    let y=fc_blob(fc_get(k,end,-3),end,32);
    if !x || !y {return 0;}
    cr_copy(peer,x,32);cr_copy(peer+32,y,32);
    return 1;
}

fn fpin_token_header(w,mask,permission,n) {
    let protocol=fpin_protocol(mask);
    let sub=fpin_token_command(mask,permission);
    if !sub || n!=16*protocol {return 0;}
    fc_map(w,4+2*(sub==9));
    fc_int(w,1);fc_int(w,protocol);
    fc_int(w,2);fc_int(w,sub);
    if fc_size(w)<0 {return 0;}
    return sub;
}
fn fpin_token_request(w,mask,permission,rp,pub,encrypted,n) {
    let sub=fpin_token_header(w,mask,permission,n);
    if !sub {return -1;}
    fc_int(w,3);fc_map(w,5);
    fc_int(w,1);fc_int(w,2);      // kty = EC2
    fc_int(w,3);fc_int(w,-25);    // alg = ECDH-ES + HKDF-256
    fc_int(w,-1);fc_int(w,1);     // crv = P-256
    fc_int(w,-2);fc_bytes(w,pub,32);
    fc_int(w,-3);fc_bytes(w,pub+32,32);
    fc_int(w,6);fc_bytes(w,encrypted,n);
    if sub==9 {
        fc_int(w,9);fc_int(w,permission);
        fc_int(w,10);fc_text(w,rp);
    }
    return fc_size(w);
}

fn fpin_finish(protocol,rk,reply,end,client_hash,out,tmp) {
    let item=fc_get(reply,end,2);
    let wire=fc_data(item,end,2);
    if !wire {return 0;}
    return fpin_auth_param(protocol,rk,wire,fc_len(item,end),client_hash,out,tmp);
}
