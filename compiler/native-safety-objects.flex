// Common Linux x86-64 and AArch64 checked object representation.
// Each ID is issued once. The gap above the 32-bit length catches a carry
// out of an ordinary byte offset, including a one-past-end access at 4 GiB.
// Directory slot 0 always has a null base. Each live entry holds its
// native base and exact byte count with bit 32 set for heap objects.
fn nm_limit() {return 4194304;}
fn nm_frames() {return 65536;}
fn nm_metadata_size() {return nm_limit()*16+nm_frames()*32;}
fn nm_handle(id) {return id<<40;}
fn nm_token(index) {return 0x40000000+index;}

// Offsets are relative to the data segment. Leave room for the vector and
// check the subtraction before packing the two u32 fields.
fn nm_static_range(address,n,used,count) {
    if count<0 || count>=nm_limit()-2 || address<8 || address>=used
        || used>268435456 || n<=0 || n>used-address {return 0;}
    return address|(n<<32);
}
