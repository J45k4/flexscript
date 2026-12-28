import "../kex.flex";

// All accepted shares have room for exactly the selected components.
// No short input can be interpreted as a classical share after selecting
// the hybrid, and no suffix is silently ignored.
ensures result==((!hybrid && n==32) || (hybrid && ((!server && n==1120) || (server && n==1216))));
fn kh_prove_share(server,hybrid,n) {return kx_share_size(server,hybrid,n);}

ensures result==271552;
fn kh_prove_layout() {
    let w=4096;let qc=kx_qc(w,1);let qs=kx_qs(w,1);
    let dk=kx_dk(w);let parts=kx_parts(w);let packet=kx_packet(w);
    let cn=kx_qc_size(1);let sn=kx_qs_size(1);let cap=kx_work_size();
    let x=kx_qc(w,0);let xn=kx_qc_size(0);let y=kx_qs(w,0);let yn=kx_qs_size(0);
    assert w+3072+262144<=qc;
    assert qc+1184+32==qc+cn && qc+1216<=qs;
    assert qs+1088+32==qs+sn && qs+1120<=dk;
    assert dk+2400<=parts && parts+64<=packet;
    assert 5+1216<=1536 && 1+55+4+1120+87<=1536;
    assert packet+1536<=w+cap;
    assert x+xn<=y;
    assert y+yn<=w+128;
    return kx_work_size();
}

// The hybrid K is always one 32-byte string with a big-endian prefix.
// The high bit, any leading zero octets and even an all-zero byte string
// are included in both the transcript and the key expansion unchanged.
requires readable_bytes(8192,32) && writable_bytes(4096,36);
reads bytes(8192,32),bytes(4096,36);
modifies bytes(4096,36);
ensures result==36 && load8(4096)==0 && load8(4097)==0 && load8(4098)==0 && load8(4099)==32;
ensures forall i in 0..32: load8(4100+i)==old(load8(8192+i));
fn kh_prove_string() {return kx_hybrid_secret(4096,8192);}

// One client preference step. A server ranks offers by their position
// in the peer's list, while the client keeps its first local match.
requires best>=0 && best<=262144;
ensures result==(next>0 && (!best || (server!=0 && best>next)));
ensures !result || next>0;
fn kh_prove_rank(server,best,next) {return kx_better(server,best,next);}

ensures (result!=0)==(id>=1 && id<=8 && pos>=1 && pos<=262144);
ensures !result || ((result>>2)==id && ((result&3)==2)==(pos==1));
ensures !result || result>=5 && result<=34;
fn kh_prove_selected(id,pos) {return kx_selection(id,pos);}

ensures result==((id==1 && bn==51 && sn==83) ||
    (id>=2 && id<=8 && bn>=1 && bn<=32768 && sn>=1 && sn<=2048));
fn kh_prove_host_bounds(id,bn,sn) {return kx_host_sizes(id,bn,sn);}

// A failed or noncanonical verification flag cannot even access state.
requires verified!=1;
reads nothing;
modifies nothing;
ensures !result;
fn kh_prove_rejected(s,id,key,n,sig,sn,verified) {
    return kx_retain(s,id,key,n,sig,sn,verified);
}

// Any different-length rekey fails without dereferencing either blob.
// Restrict permissions to only the words needed by the live session gate.
requires readable_bytes(4096,48) && readable_bytes(4360,8);
requires load64(4120)==0 && load64(4136)!=0 && load64(4360)!=n;
reads bytes(4096,48),bytes(4360,8);
modifies nothing;
ensures !result;
fn kh_prove_rekey_extent(id,key,n,sig,sn) {return kx_retain(4096,id,key,n,sig,sn,1);}

ensures result==(phase==3 && context>0);
fn kh_prove_delayed(phase,context) {return st_zip_enabled(phase,context);}

requires sending==0 || sending==1;
ensures result>=594256 && result+8<=594272;
ensures (result==594256)==(sending==1);
fn kh_prove_streams(sending) {
    let slot=st_zip_slot(0,sending);
    let other=st_zip_slot(0,1-sending);let sig=st_host_signature(0);let table=sc_table(0);
    assert slot!=other;
    assert sig+64<=slot && slot+8<=table;
    return slot;
}

// A rekey under Ed25519 must reproduce every byte of the original key
// blob, including its type and both lengths. The new signature is not
// read or saved at this stage. Signature verification precedes this call.
requires writable_bytes(4096,280) && readable_bytes(603136,51) && readable_bytes(8192,51);
reads bytes(4096,280),bytes(603136,51),bytes(8192,51);
modifies bytes(4136,8),bytes(4360,8);
ensures result==(forall i in 0..51: load8(603136+i)==load8(8192+i));
fn kh_prove_rekey_key(sig) {
    store64(4136,1);store64(4360,51);
    return kx_retain(4096,1,8192,51,sig,83,1);
}

// Exercise the memory frame at both upper bounds, the empty-string
// boundaries and outside the ID table. kh_prove_host_bounds covers all
// possible sizes in the decision itself.
reads nothing;
modifies nothing;
ensures result==0;
fn kh_prove_invalid_extent(s,key,sig) {
    return kx_retain(s,0,key,51,sig,83,1) | kx_retain(s,9,key,51,sig,83,1)
        | kx_retain(s,1,key,50,sig,83,1) | kx_retain(s,1,key,51,sig,82,1)
        | kx_retain(s,2,key,0,sig,83,1) | kx_retain(s,3,key,51,sig,0,1)
        | kx_retain(s,8,key,32769,sig,83,1) | kx_retain(s,7,key,51,sig,2049,1);
}

// For P-256 the type, curve, point format and both coordinates all
// belong to the initial host identity. The next signature is verified
// separately. Its pointer is deliberately unreadable here.
requires readable_bytes(4136,8) && readable_bytes(4360,8);
requires load64(4136)!=0 && load64(4360)==104;
requires readable_bytes(603136,104) && readable_bytes(8192,104);
reads bytes(4136,8),bytes(4360,8),bytes(603136,104),bytes(8192,104);
modifies nothing;
ensures !result || (sn>=1 && sn<=2048);
ensures !result || (forall i in 0..40: load8(603136+i)==load8(8192+i));
ensures !result || (forall i in 40..104: load8(603136+i)==load8(8192+i));
fn kh_prove_rekey_ec(sig,sn) {return kx_retain(4096,2,8192,104,sig,sn,1);}

// Conversely, any exact P-256 echo with a bounded, verified signature
// succeeds. Fix the two session fields to keep initialization unreachable.
requires writable_bytes(4096,280) && sn>=1 && sn<=2048;
requires readable_bytes(603136,104) && readable_bytes(8192,104);
requires forall i in 0..40: load8(603136+i)==load8(8192+i);
requires forall i in 40..104: load8(603136+i)==load8(8192+i);
reads bytes(4096,280),bytes(603136,104),bytes(8192,104);
modifies bytes(4136,8),bytes(4360,8);
ensures result==1;
fn kh_prove_rekey_ec_match(sig,sn) {
    store64(4136,1);store64(4360,104);
    return kx_retain(4096,2,8192,104,sig,sn,1);
}

// Only a live, authenticated session can expose an active compressor.
// The two directions have independently chosen, symbolic contexts.
requires readable_bytes(4120,16) && readable_bytes(598352,16);
reads bytes(4120,16),bytes(598352,16);
modifies nothing;
ensures (result&1)==(!load64(4120) && load64(4128)==3 && load64(598352)>0);
ensures (result>>1)==(!load64(4120) && load64(4128)==3 && load64(598360)>0);
fn kh_prove_compression() {
    return ssh_compression(4096,1)|(ssh_compression(4096,0)<<1);
}

requires readable_bytes(4120,8) && sending!=0 && sending!=1;
reads bytes(4120,8);
modifies nothing;
ensures !result;
fn kh_prove_direction(sending) {return ssh_compression(4096,sending);}

// A failed session cannot expose stale negotiated values. No algorithm
// name, direction slot or epoch may even be read after failure.
requires readable_bytes(4120,8) && load64(4120)!=0;
reads bytes(4120,8);
modifies nothing;
ensures !result;
fn kh_prove_closed(sending) {
    return ssh_kex(4096)|ssh_host_algorithm(4096)|ssh_compression(4096,sending)
        |ssh_cipher_tx(4096)|ssh_cipher_rx(4096);
}
