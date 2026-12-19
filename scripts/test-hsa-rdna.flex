import "../lib/hsa.flex";

fn print_str(s) {
    let n = 0;
    while load8(s + n) { n = n + 1; }
    return syscall(1, 1, s, n, 0, 0, 0);
}
fn print_i64(v) {
    let b = alloc(32);
    let neg = 0;
    if v < 0 { neg = 1; v = -v; }
    let i = 31;
    store8(b + i, 10); i = i - 1;
    if v == 0 { store8(b + i, 48); i = i - 1; }
    while v > 0 { store8(b + i, 48 + (v % 10)); v = v / 10; i = i - 1; }
    if neg { store8(b + i, 45); i = i - 1; }
    syscall(1, 1, b + i + 1, 31 - i, 0, 0, 0);
    syscall(11, b, 32, 0, 0, 0, 0);
    return 0;
}
fn cpu_transform(value) {
    let n = 0;
    while n < 3 { value = value * 3 + 7; n = n + 1; }
    if value < 0 { return (value >> 65) ^ 0x8000000000000000; }
    return value ^ (value << 7);
}
fn main() {
    if !hsa_open() {
        print_str("hsa_open FAILED: ");
        print_str(hsa_error());
        print_str("\n");
        return 1;
    }
    print_str("GPU: ");
    print_str(hsa_device_name());
    print_str(" VRAM_MB=");
    print_i64(hsa_vram_total() / (1024 * 1024));

    let mod = hsa_load_hsaco_file("/tmp/vector.hsaco");
    if !mod {
        print_str("load hsaco FAILED: ");
        print_str(hsa_error());
        print_str("\n");
        hsa_close();
        return 2;
    }
    let count = 1024;
    let bytes = count * 8;
    let hin = alloc(bytes);
    let hout = alloc(bytes);
    let i = 0;
    while i < count { store64(hin + i * 8, i * 13 - 5000); i = i + 1; }
    let din = hsa_alloc_gpu(bytes);
    let dout = hsa_alloc_gpu(bytes);
    hsa_upload(din, hin, bytes);
    let gx = (count + 63) / 64;
    hsa_dispatch_3d(mod, gx, 1, 1, 64, 1, 1, 0, din, dout, count, 0, 1);
    hsa_download(hout, dout, bytes);
    let bad = 0;
    i = 0;
    while i < count {
        let exp = cpu_transform(load64(hin + i * 8));
        let got = load64(hout + i * 8);
        if exp != got { bad = bad + 1; }
        i = i + 1;
    }
    print_str("vector bad=");
    print_i64(bad);
    hsa_free(din);
    hsa_free(dout);
    hsa_unload_module(mod);
    hsa_close();
    if bad { return 3; }
    print_str("HSA RDNA4 SMOKE TEST PASSED!\n");
    return 0;
}
