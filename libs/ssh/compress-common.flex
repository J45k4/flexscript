// RFC 1950/1951 state for one direction of an SSH connection. No borrowed
// packet pointers survive a call. A zero mode denotes a new stream, 1 and
// 2 select the encoder and decoder, and -1 marks an interrupted packet.
import "wire.flex";

// 0 mode, 8 next ring slot, 16 bytes retained, 24 advertised window,
// 32 outstanding zero bits of a partial flush, 40 current output count.
// The last 64 KiB hold either 32768 two-byte hash heads or decode tables.
fn sz_size() {return 98368;}
fn sz_ring(z) {return z+64;}
fn sz_work(z) {return z+32832;}
fn sz_new() {return cr_alloc(sz_size());}
fn sz_free(z) {return cr_free(z,sz_size());}

fn sz_spans(z,p,n,out,cap) {
    if n<1 || n>262144 || cap<1 || cap>262144 || !cr_span(z,sz_size())
        || !cr_span(p,n) || !cr_span(out,cap) {return 0;}
    return !cr_overlap(p,n,out,cap) && !cr_overlap(z,sz_size(),p,n)
        && !cr_overlap(z,sz_size(),out,cap);
}
fn sz_begin(z,p,n,out,cap,mode) {
    if !sz_spans(z,p,n,out,cap) || (load64(z) && load64(z)!=mode) {return 0;}
    // Commit the direction only once the entire packet succeeds.
    store64(z,-1);
    return 1;
}

fn sz_part(at,n) {if n>32768-at {return 32768-at;}return n;}
fn sz_commit(z,mode,p,n) {
    let end=(load64(z+8)+n)&32767;
    let keep=n;if keep>32768 {keep=32768;}
    let start=(end-keep)&32767;
    let cut=sz_part(start,keep);
    cr_copy(sz_ring(z)+start,p+n-keep,cut);
    cr_copy(sz_ring(z),p+n-keep+cut,keep-cut);
    let have=load64(z+16)+n;if have>32768 {have=32768;}
    store64(z+8,end);store64(z+16,have);store64(z,mode);
    return n;
}

// Huffman codes arrive most significant bit first in a little-endian bit
// stream. Reverse just the requested low bits, ignoring the lookahead.
fn sz_reverse(x,n) {
    x=((x&0x5555)<<1)|((x>>1)&0x5555);
    x=((x&0x3333)<<2)|((x>>2)&0x3333);
    x=((x&0x0f0f)<<4)|((x>>4)&0x0f0f);
    return (((x&255)<<8)|(x>>8))>>(16-n);
}

// RFC 1951 section 3.2.5. The final length symbol has no extra bits.
fn sz_length_bits(s) {if s<265 || s==285 {return 0;}return (s-261)>>2;}
fn sz_length(s,x) {
    if s<265 {return s-254;}
    if s==285 {return 258;}
    let b=sz_length_bits(s);
    return 3+((4+((s-261)&3))<<b)+(x&((1<<b)-1));
}
fn sz_distance_bits(s) {if s<4 {return 0;}return (s>>1)-1;}
fn sz_distance(s,x) {
    if s<4 {return s+1;}
    let b=sz_distance_bits(s);
    return 1+((2+(s&1))<<b)+(x&((1<<b)-1));
}
