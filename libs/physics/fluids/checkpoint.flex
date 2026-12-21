// Take a restart only at a synchronized solver boundary. Save both sides
// of the MAC and scalar swaps, including the two-cell ghost layers,
// pressure, tile diagnostics and the transport/thermal rounding counters.
// Device addresses, launch state and temporary reductions never leave the GPU.
import "gas.flex";
import "../../../lib/bytes.flex";

fn gas_checkpoint_bytes(s) {
    if !s {return 0;}
    return 176+5*load64(s+8)+8*gas_tile_count(s);
}
fn gas_checkpoint(s,dst,bytes) {
    if !s || dst<=0 || gas_error(s) || load64(s+112) || bytes!=gas_checkpoint_bytes(s) {return 0;}
    store64(dst,0x315341474c584c46);store64(dst+8,bytes);
    store64(dst+16,gas_size(s));store64(dst+24,gas_tile_count(s));
    bytes_copy(dst+32,s+128,144);
    let at=dst+176;let size=load64(s+8);let i=0;
    while i<5 {
        if hsa_download(at,load64(s+32+i*8),size) {return 0;}
        i=i+1;at=at+size;
    }
    return !hsa_download(at,load64(s+96),gas_tile_count(s)*8);
}
fn gas_can_resume(s,src,bytes) {
    if !s || src<=0 || gas_error(s) || load64(s+112) || bytes!=gas_checkpoint_bytes(s) ||
       load64(src)!=0x315341474c584c46 || load64(src+8)!=bytes ||
       load64(src+16)!=gas_size(s) || load64(src+24)!=gas_tile_count(s) ||
       bytes_common_prefix(s+128,src+32,112)!=112 {return 0;}
    let i=144;
    while i<176 {if load64(src+i)<0 {return 0;}i=i+8;}
    return 1;
}
fn gas_resume(s,src,bytes) {
    if !gas_can_resume(s,src,bytes) {return 0;}
    let at=src+176;let size=load64(s+8);let i=0;
    while i<5 {
        if hsa_upload(load64(s+32+i*8),at,size) {store64(s+120,-1);return 0;}
        i=i+1;at=at+size;
    }
    if hsa_upload(load64(s+96),at,gas_tile_count(s)*8) {store64(s+120,-1);return 0;}
    bytes_copy(s+240,src+144,32);
    gas_velocity_changed(s);return 1;
}
