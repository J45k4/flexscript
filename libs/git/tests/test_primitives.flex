import "../zlib.flex";

fn t_assert(cond, msg) {
    if !cond {
        g_eprint("FAIL: ");
        g_eprintln(msg);
        syscall(60, 1, 0, 0, 0, 0, 0);
    }
    return 0;
}

fn test_sha1() {
    let raw = g_alloc(24);
    let hex = g_alloc(48);

    // Empty string
    g_sha1("", 0, raw);
    g_oid_to_hex(raw, hex);
    t_assert(g_streq(hex, "da39a3ee5e6b4b0d3255bfef95601890afd80709"), "sha1 empty");

    // "abc"
    g_sha1("abc", 3, raw);
    g_oid_to_hex(raw, hex);
    t_assert(g_streq(hex, "a9993e364706816aba3e25717850c26c9cd0d89d"), "sha1 abc");

    // 56-byte boundary case (triggers 2-block padding)
    let s56 = "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq";
    g_sha1(s56, 56, raw);
    g_oid_to_hex(raw, hex);
    t_assert(g_streq(hex, "84983e441c3bd26ebaae4aa1f95129e5e54670f1"), "sha1 56-byte");

    // Streaming update in small irregular chunks
    let ctx = g_alloc(128);
    g_sha1_init(ctx);
    g_sha1_update(ctx, s56, 7);
    g_sha1_update(ctx, s56 + 7, 19);
    g_sha1_update(ctx, s56 + 26, 30);
    g_sha1_final(ctx, raw);
    g_oid_to_hex(raw, hex);
    t_assert(g_streq(hex, "84983e441c3bd26ebaae4aa1f95129e5e54670f1"), "sha1 streaming");

    // Git blob "hello\n"
    g_oid_hash_object("blob", "hello\n", 6, raw);
    g_oid_to_hex(raw, hex);
    t_assert(g_streq(hex, "ce013625030ba8dba906f756967f9e9ca394464a"), "git blob hash");

    // Hex round-trip
    let raw2 = g_alloc(24);
    t_assert(g_hex_to_oid(hex, raw2), "hex_to_oid");
    t_assert(g_oid_eq(raw, raw2), "oid round-trip");
    return 0;
}

fn test_checksums() {
    t_assert(g_crc32("123456789", 9) == 0xcbf43926, "crc32 check value");
    t_assert(g_adler32("Wikipedia", 9) == 0x11e60398, "adler32 Wikipedia");
    t_assert(g_base64_encode("user:pass", 9) && g_streq(g_base64_encode("user:pass", 9), "dXNlcjpwYXNz"), "base64");
    return 0;
}

fn test_zlib_roundtrip(data, len, name) {
    let comp = g_buf_new(len + 64);
    t_assert(g_zlib_deflate(data, len, comp) == 0, name);
    let out = g_buf_new(len + 64);
    let consumed = g_alloc(8);
    let rc = g_zlib_inflate(g_buf_data(comp), g_buf_len(comp), out, consumed);
    t_assert(rc == 0, name);
    t_assert(load64(consumed) == g_buf_len(comp), "zlib exact consumed");
    t_assert(g_buf_len(out) == len, "zlib roundtrip length");
    t_assert(g_memcmp(g_buf_data(out), data, len) == 0, "zlib roundtrip bytes");
    g_buf_free(comp);
    g_buf_free(out);
    return 0;
}

fn main(argc, argv) {
    g_env_init(argc, argv);
    test_sha1();
    test_checksums();

    // Empty, tiny, repetitive, and multi-KB file roundtrip
    test_zlib_roundtrip("", 0, "zlib empty");
    test_zlib_roundtrip("a", 1, "zlib 1 byte");
    test_zlib_roundtrip("hello world", 11, "zlib hello");

    // Highly repetitive (tests overlapping dist < len RLE copy!)
    let rep = g_buf_new(8192);
    let i = 0;
    while i < 4000 { g_buf_puts(rep, "abc"); i = i + 1; }
    test_zlib_roundtrip(g_buf_data(rep), g_buf_len(rep), "zlib repetitive");
    g_buf_free(rep);

    // Pseudo-random incompressible data (tests stored block fallback!)
    let rnd = g_buf_new(4096);
    let x = 0x123456789abcdef;
    i = 0;
    while i < 2048 {
        x = (x * 6364136223846793005 + 1442695040888963407);
        g_buf_push(rnd, (x >> 24) & 255);
        i = i + 1;
    }
    test_zlib_roundtrip(g_buf_data(rnd), g_buf_len(rnd), "zlib random");
    g_buf_free(rnd);

    // If args passed: --inflate <in> <out> or --deflate <in> <out>
    if argc == 4 {
        let mode = load64(argv + 8);
        let in_path = load64(argv + 16);
        let out_path = load64(argv + 24);
        let inb = g_buf_new(4096);
        t_assert(g_read_file(in_path, inb) == 0, "read input");
        let outb = g_buf_new(4096);
        if g_streq(mode, "--inflate") {
            let cons = g_alloc(8);
            t_assert(g_zlib_inflate(g_buf_data(inb), g_buf_len(inb), outb, cons) == 0, "cli inflate");
        } else if g_streq(mode, "--deflate") {
            t_assert(g_zlib_deflate(g_buf_data(inb), g_buf_len(inb), outb) == 0, "cli deflate");
        }
        t_assert(g_write_file(out_path, g_buf_data(outb), g_buf_len(outb), 420) == 0, "write output");
        g_buf_free(inb);
        g_buf_free(outb);
    }

    g_println("PRIMITIVES OK");
    return 0;
}
