// Trusted private SSE4.1 image kernels emitted by Flexscript. No C/assembler
// dependency at build or runtime. Exact four-byte loads, bounded tap tables,
// Q16 weights, and rounding identical to the checked scalar implementation.
// CPUID.SSE4.1 gates every accelerated entry; pages become RX after emission.
// SysV: one descriptor argument, nonvolatile registers preserved. Alpha uses
// exact rounded /255 premultiplication and bounded integer-equivalent division.
import "../../lib/native.flex";
import "../../lib/platform/host.flex";
fn im_native_emit(code) {
    // CPUID feature test, preserving RBX
    im_code(code+128,"53b8010000000fa281e10002080031c081f9000208000f94c05bc3");
    // Horizontal RGBA filter; descriptor: source, dest, axis entries, width, alpha
    im_code(code+256,"4154415541564c8b074c8b4f084c8b57104c8b5f184c8b7720660fefe4b800800000660f6ee8660f70ed00b880008000660f6ef0660f70f600498b024d8d2c80498b4a084d8b6210660fefc066410f6e4d00660f60cc4d85f67429660f6fd9f20f70d1ff660fd5ca660ffdce660f6fd1660f71d208660ffdca660f71d108660f3a0ecb08660f61cc66410f6e1424660f70d200660f3840ca660ffec14983c5044983c40848ffc975a3660ffec5660f72d010660f6bc4660f67c466410f7e014983c1044983c21849ffcb0f8569ffffff415e415d415cc3");
    // Vertical RGBA filter; descriptor: row/weight pairs, dest, width, taps, alpha
    im_code(code+768,"4154415541564c8b074c8b4f084c8b57104c8b6f184c8b77204531db660fefe4b800800000660f6ee8660f70ed00b8ff000000660f6ef0660f70f6004d89c44c89e9660fefc0498b042466420f6e0c18660f60cc660f61cc66410f6e542408660f70d200660f3840ca660ffec14983c41048ffc975d0660ffec5660f72d0104d85f67454660f3a16c00385c074443dff0000007449660f6fd8660f3840c689c2d1ea660f6eca660f70c900660ffec10f5bc0660f6ec8660f70c9000f5bc90f5ec1f30f5bc0660f383bc6660f3a0ec3c0eb0c660fefc0eb06660f3a0ec6c0660f6bc4660f67c466430f7e04194983c30449ffca0f8543ffffff415e415d415cc3");
    // Affine orientation walk. Descriptor: source, dest, width, height, dx, dy.
    // Every pixel is an exact 32-bit load/store; only volatile GPRs are used.
    im_code(code+1344,"4c8b074c8b4f084c8b57104c8b5f18488b4f20488b57284c89c04c89d68b384189394801c84983c10448ffce75ef4901d049ffcb75e1c3");
    return 0;
}
fn im_code(code,hex) {
    let at=0;while load8(hex+at*2) {let a=load8(hex+at*2);let b=load8(hex+at*2+1);if a>57 {a=a-87;}else {a=a-48;}if b>57 {b=b-87;}else {b=b-48;}store8(code+at,(a<<4)|b);at=at+1;}return 0;
}
fn image_acceleration(c,enabled) {
    if c<=0 {return 0;}
    if enabled<0 {return load64(c+16)!=0;}
    store64(c+16,0);store64(c+24,0);store64(c+32,0);
    // The macOS C++ target also runs on ARM64, where x86 CPUID traps.
    if !enabled || platform_macos() {return 0;}
    let code=load64(c+8);
    if !code {
        code=alloc(4096);if code<=0 {return 0;}
        im_native_emit(code);
        if syscall(10,code,4096,5,0,0,0)<0 {
            syscall(11,code,4096,0,0,0,0);return 0;
        }
        store64(c+8,code);
    }
    if !native_call1(code+128,0) {return 0;}
    store64(c+16,code+256);store64(c+24,code+768);store64(c+32,code+1344);
    return 1;
}
