import "../password.flex";

// The header is "$argon2id$v=19$m=65536,t=3,p=4$". Check every byte,
// including the last '$', without needing the address of the string.
reads nothing;
modifies nothing;
ensures result==97;
fn cr_prove_password_prefix() {
    let p=cr_password_prefix();
    assert load64(p)==0x69326e6f67726124;
    assert load64(p+8)==0x6d2439313d762464;
    assert load64(p+16)==0x742c36333535363d;
    assert load64(p+23)==0x24343d702c333d74;
    return crypto_password_size();
}

// Use three disjoint model addresses to keep the memory circuit small.
// The record (4096), padded salt and tag (8192), and header (16384)
// all have arbitrary byte contents. Base64 syntax is checked separately.
requires readable_bytes(16384,31);
requires writable_bytes(4096,97) && readable_bytes(8192,68);
reads bytes(4096,97),bytes(8192,68),bytes(16384,31);
modifies bytes(4096,97);
ensures result==1;
ensures forall k in 0..31: load8(4096+k)==old(load8(16384+k));
ensures forall k in 0..22: load8(4096+31+k)==old(load8(8192+k));
ensures load8(4096+53)==36;
ensures forall k in 0..43: load8(4096+54+k)==old(load8(8192+24+k));
fn cr_prove_password_pack() {
    return cr_password_pack(4096,8192,16384);
}

requires readable_bytes(16384,31);
requires readable_bytes(4096,97) && writable_bytes(8192,68);
reads bytes(4096,97),bytes(8192,68),bytes(16384,31);
modifies bytes(8192,68);
ensures result==((forall k in 0..31: old(load8(4096+k))==old(load8(16384+k))) && old(load8(4096+53))==36);
ensures !result || (forall k in 0..22: old(load8(4096+31+k))==load8(8192+k));
ensures !result || (forall k in 0..43: old(load8(4096+54+k))==load8(8192+24+k));
ensures !result || (load8(8192+22)==61 && load8(8192+23)==61 && load8(8192+67)==61);
fn cr_prove_password_unpack() {
    return cr_password_unpack(4096,8192,16384);
}
