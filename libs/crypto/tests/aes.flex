import "../aes-x86.flex";

fn aes_test_require(ok, text) {
    if !ok {
        let n = 0;
        while load8(text + n) { n = n + 1; }
        syscall(1, 2, text, n, 0, 0, 0);
        syscall(60, 1, 0, 0, 0, 0, 0);
    }
    return 0;
}

fn aes_test_unhex(hex, out, n) {
    aes_test_require(crypto_unhex(hex, 2 * n, out, n) == n, "AES bad test input\n");
    return out;
}

// FIPS 197 Table 4 is used only here, with public test indices. Exercise
// all 256 inputs in every byte lane with different neighboring values.
fn aes_test_sub(p) {
    aes_test_unhex("637c777bf26b6fc53001672bfed7ab76ca82c97dfa5947f0add4a2af9ca472c0", p, 32);
    aes_test_unhex("b7fd9326363ff7cc34a5e5f171d8311504c723c31896059a071280e2eb27b275", p + 32, 32);
    aes_test_unhex("09832c1a1b6e5aa0523bd6b329e32f8453d100ed20fcb15b6acbbe394a4c58cf", p + 64, 32);
    aes_test_unhex("d0efaafb434d338545f9027f503c9fa851a3408f929d38f5bcb6da2110fff3d2", p + 96, 32);
    aes_test_unhex("cd0c13ec5f974417c4a77e3d645d197360814fdc222a908846eeb814de5e0bdb", p + 128, 32);
    aes_test_unhex("e0323a0a4906245cc2d3ac629195e479e7c8376d8dd54ea96c56f4ea657aae08", p + 160, 32);
    aes_test_unhex("ba78252e1ca6b4c6e8dd741f4bbd8b8a703eb5664803f60e613557b986c11d9e", p + 192, 32);
    aes_test_unhex("e1f8981169d98e949b1e87e9ce5528df8ca1890dbfe6426841992d0fb054bb16", p + 224, 32);
    let b = 0;
    while b < 256 {
        let x = 0;
        let expected = 0;
        let i = 0;
        while i < 8 {
            let v = (b + i * 37) & 255;
            x = x | (v << (8 * i));
            expected = expected | (load8(p + v) << (8 * i));
            i = i + 1;
        }
        aes_test_require(cr_aes_sub(x) == expected, "AES SubBytes\n");
        b = b + 1;
    }
    return 0;
}

// FIPS 197 Appendix C. Use unaligned input, schedule and block.
fn aes_test_block(p, kn, expected) {
    let key = p + 1;
    let rk = p + 35;
    let block = p + 277;
    let i = 0;
    while i < kn { store8(key + i, i); i = i + 1; }
    aes_test_unhex("00112233445566778899aabbccddeeff", block, 16);
    cr_aes_expand(rk, key, kn);
    cr_aes_encrypt(rk, cr_aes_rounds(kn), block);
    aes_test_require(crypto_equal(block, aes_test_unhex(expected, p + 295, 16), 16),
                     "AES block encryption\n");
    return 0;
}

fn aes_test_seal(hw, key, kn, iv, aad, an, msg, n, out, tag) {
    if hw { return crypto_aes_gcm_seal_x86(key, kn, iv, aad, an, msg, n, out, tag); }
    return crypto_aes_gcm_seal(key, kn, iv, aad, an, msg, n, out, tag);
}

fn aes_test_open(hw, key, kn, iv, aad, an, cipher, n, tag, out) {
    if hw { return crypto_aes_gcm_open_x86(key, kn, iv, aad, an, cipher, n, tag, out); }
    return crypto_aes_gcm_open(key, kn, iv, aad, an, cipher, n, tag, out);
}

fn aes_test_vector(hw, p, k, kn, nonce, a, an, m, n, c, t) {
    let key = aes_test_unhex(k, p + 1, kn);
    let iv = aes_test_unhex(nonce, p + 35, 12);
    let aad = aes_test_unhex(a, p + 49, an);
    let msg = aes_test_unhex(m, p + 71, n);
    let cipher = aes_test_unhex(c, p + 137, n);
    let expected = aes_test_unhex(t, p + 203, 16);
    let out = p + 221;
    let tag = p + 287;
    cr_fill(out - 1, 0xa5, n + 2);
    cr_fill(tag - 1, 0x5a, 18);
    aes_test_require(aes_test_seal(hw, key, kn, iv, aad, an, msg, n, out, tag) == 1, "GCM seal\n");
    aes_test_require(crypto_equal(cipher, out, n), "GCM ciphertext vector\n");
    aes_test_require(crypto_equal(expected, tag, 16), "GCM tag vector\n");
    aes_test_require(aes_test_open(hw, key, kn, iv, aad, an, cipher, n, expected, out) == 1
                     && crypto_equal(msg, out, n), "GCM open vector\n");
    aes_test_require(aes_test_seal(hw, key, kn, iv, aad, an, out, n, out, tag) == 1
                     && crypto_equal(cipher, out, n) && crypto_equal(expected, tag, 16),
                     "GCM in-place seal\n");
    aes_test_require(aes_test_open(hw, key, kn, iv, aad, an, out, n, tag, out) == 1
                     && crypto_equal(msg, out, n), "GCM in-place open\n");
    aes_test_require(load8(out - 1) == 0xa5 && load8(out + n) == 0xa5
                     && load8(tag - 1) == 0x5a && load8(tag + 16) == 0x5a, "GCM output bounds\n");
    return 0;
}

// GCM test cases 1-4 and 13-16 from McGrew and Viega's GCM specification.
fn aes_test_vectors(hw, p) {
    let z128 = "00000000000000000000000000000000";
    let z256 = "0000000000000000000000000000000000000000000000000000000000000000";
    let iv0 = "000000000000000000000000";
    let k128 = "feffe9928665731c6d6a8f9467308308";
    let k256 = "feffe9928665731c6d6a8f9467308308feffe9928665731c6d6a8f9467308308";
    let iv = "cafebabefacedbaddecaf888";
    let aad = "feedfacedeadbeeffeedfacedeadbeefabaddad2";
    let m = "d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a721c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b391aafd255";
    let c128 = "42831ec2217774244b7221b784d0d49ce3aa212f2c02a4e035c17e2329aca12e21d514b25466931c7d8f6a5aac84aa051ba30b396a0aac973d58e091473f5985";
    let c256 = "522dc1f099567d07f47f37a32a84427d643a8cdcbfe5c0c97598a2bd2555d1aa8cb08e48590dbb3da7b08b1056828838c5f61e6393ba7a0abcc9f662898015ad";
    aes_test_vector(hw, p, z128, 16, iv0, "", 0, "", 0, "", "58e2fccefa7e3061367f1d57a4e7455a");
    aes_test_vector(hw, p, z128, 16, iv0, "", 0, z128, 16, "0388dace60b6a392f328c2b971b2fe78",
                    "ab6e47d42cec13bdf53a67b21257bddf");
    aes_test_vector(hw, p, k128, 16, iv, "", 0, m, 64, c128, "4d5c2af327cd64a62cf35abd2ba6fab4");
    aes_test_vector(hw, p, k128, 16, iv, aad, 20, m, 60, c128, "5bc94fbc3221a5db94fae95ae7121a47");
    aes_test_vector(hw, p, z256, 32, iv0, "", 0, "", 0, "", "530f8afbc74536b9a963b4f1c4cb738b");
    aes_test_vector(hw, p, z256, 32, iv0, "", 0, z128, 16, "cea7403d4d606b6e074ec5d3baf39d18",
                    "d0d1c8a799996bf0265b98b5d48ab919");
    aes_test_vector(hw, p, k256, 32, iv, "", 0, m, 64, c256, "b094dac5d93471bdec1a502270e3cc6c");
    aes_test_vector(hw, p, k256, 32, iv, aad, 20, m, 60, c256, "76fc6ece0f4e1768cddf8853bb2d551b");
    return 0;
}

// Check each backend's ciphertext and tag, then open across backends.
// The optional external tag was computed with Python cryptography AESGCM.
fn aes_test_compare(p, kn, n, an, external) {
    let key = p + 1;
    let iv = p + 35;
    let aad = p + 49;
    let t0 = p + 129;
    let t1 = p + 147;
    let msg = p + 257;
    let c0 = msg + 16400;
    let c1 = c0 + 16400;
    cr_store32be(iv + 4, n);
    cr_store32be(iv + 8, an);
    cr_fill(c0 - 1, 0x5a, n + 2);
    cr_fill(c1 - 1, 0xa5, n + 2);
    aes_test_require(crypto_aes_gcm_seal(key, kn, iv, aad, an, msg, n, c0, t0)
                  && crypto_aes_gcm_seal_x86(key, kn, iv, aad, an, msg, n, c1, t1),
                     "GCM cross-check seal\n");
    aes_test_require(crypto_equal(c0, c1, n) && crypto_equal(t0, t1, 16), "GCM backend mismatch\n");
    if external {
        aes_test_require(crypto_equal(t0, aes_test_unhex(external, p + 165, 16), 16),
                         "GCM independent tag\n");
    }
    aes_test_require(crypto_aes_gcm_open_x86(key, kn, iv, aad, an, c0, n, t0, c0)
                  && crypto_aes_gcm_open(key, kn, iv, aad, an, c1, n, t1, c1)
                  && crypto_equal(msg, c0, n) && crypto_equal(msg, c1, n), "GCM cross-check open\n");
    aes_test_require(load8(c0 - 1) == 0x5a && load8(c0 + n) == 0x5a
                  && load8(c1 - 1) == 0xa5 && load8(c1 + n) == 0xa5, "GCM cross-check bounds\n");
    return 0;
}

fn aes_test_cross(p) {
    let i = 0;
    while i < 16641 {
        store8(p + i, (i * 29 + (i >> 3) * 137) ^ ((i * i) >> 7) ^ 0xa5);
        i = i + 1;
    }
    let n = 0;
    while n <= 65 {
        aes_test_compare(p, 16, n, (n * 17 + 3) % 49, 0);
        aes_test_compare(p, 32, n, (n * 17 + 3) % 49, 0);
        n = n + 1;
    }
    aes_test_compare(p, 16, 1, 0, "a80d7b1d3acfb081b231fcc688d60d18");
    aes_test_compare(p, 32, 1, 0, "25fc90d07b20da5acc52c7cb0cd1fd0e");
    aes_test_compare(p, 16, 15, 16, "831dbb9184618062b3fb0fd520d43309");
    aes_test_compare(p, 32, 15, 16, "61d9a0979d20929cc6056ba2cb5d0352");
    aes_test_compare(p, 16, 16, 17, "aca7266301dc0921643dc4caabef134d");
    aes_test_compare(p, 32, 16, 17, "1a68244907526b52258db6d5183bf9ae");
    aes_test_compare(p, 16, 17, 15, "4c0193345eeb024c2e6fa9937aa2da73");
    aes_test_compare(p, 32, 17, 15, "228a4fadaa3e6660668b9ea60ccf4e61");
    aes_test_compare(p, 16, 127, 31, "e5e2e832cbdba6d6259f716ed9917a73");
    aes_test_compare(p, 32, 127, 31, "aeb9c97c15b0e49bd6410c00f2c2b4f1");
    aes_test_compare(p, 16, 128, 32, "4876b21f08578da4c370fb9230cf67a9");
    aes_test_compare(p, 32, 128, 32, "4cb0fec0837028a2bb7c6f574ad285cd");
    aes_test_compare(p, 16, 129, 33, "8b092bc4daf2c1f547d38b0c54fd86a0");
    aes_test_compare(p, 32, 129, 33, "439d286be303bc43120120d65a8b73ad");
    aes_test_compare(p, 16, 257, 0, "5fbe1dc3d7249e8fde688df2953f0681");
    aes_test_compare(p, 32, 257, 0, "af8e351ea1ba3f1422d67b8e4ac6cb3e");
    aes_test_compare(p, 16, 1024, 48, "c86d81a700b51057d5ae0c70bcd3808b");
    aes_test_compare(p, 32, 1024, 48, "2246f98bcc9b5c15737bc70f774ad1e7");
    aes_test_compare(p, 16, 4097, 47, "b783c1c4193204eb7ad274774d898725");
    aes_test_compare(p, 32, 4097, 47, "5fd9a4afc6dde817f3d42080aeaa7d68");
    aes_test_compare(p, 16, 16384, 13, "9a83209d59f843063c745f40dd17efb5");
    aes_test_compare(p, 32, 16384, 13, "56ef334db43accc30f4304078ccddaa1");
    return 0;
}

// Snapshot all caller buffers, including the ciphertext, before both forms
// of open. A bad tag must leave even a preexisting destination untouched.
fn aes_test_bad_auth(hw, p, kn, an, n) {
    let key = p + 1;
    let iv = p + 35;
    let aad = p + 49;
    let cipher = p + 111;
    let tag = p + 145;
    cr_copy(p + 512, p, 512);
    aes_test_require(aes_test_open(hw, key, kn, iv, aad, an, cipher, n, tag, p + 163) == 0
                  && crypto_equal(p, p + 512, 512), "GCM failed open modified output\n");
    aes_test_require(aes_test_open(hw, key, kn, iv, aad, an, cipher, n, tag, cipher) == 0
                  && crypto_equal(p, p + 512, 512), "GCM failed in-place open modified input\n");
    return 0;
}

fn aes_test_tamper(hw, p, kn) {
    let key = p + 1;
    let iv = p + 35;
    let aad = p + 49;
    let msg = p + 75;
    let cipher = p + 111;
    let tag = p + 145;
    let i = 0;
    while i < 512 { store8(p + i, 19 * i + 71); i = i + 1; }
    aes_test_require(aes_test_seal(hw, key, kn, iv, aad, 21, msg, 33, cipher, tag) == 1,
                     "GCM tamper setup\n");
    i = 0;
    while i < 128 {
        let b = tag + (i >> 3);
        let saved = load8(b);
        store8(b, saved ^ (1 << (i & 7)));
        aes_test_bad_auth(hw, p, kn, 21, 33);
        store8(b, saved);
        i = i + 1;
    }
    // Alter every ciphertext and AAD byte, including partial final blocks.
    i = 0;
    while i < 33 {
        store8(cipher + i, load8(cipher + i) ^ 1);
        aes_test_bad_auth(hw, p, kn, 21, 33);
        store8(cipher + i, load8(cipher + i) ^ 1);
        i = i + 1;
    }
    i = 0;
    while i < 21 {
        store8(aad + i, load8(aad + i) ^ 128);
        aes_test_bad_auth(hw, p, kn, 21, 33);
        store8(aad + i, load8(aad + i) ^ 128);
        i = i + 1;
    }
    aes_test_bad_auth(hw, p, kn, 20, 33);
    aes_test_bad_auth(hw, p, kn, 21, 32);
    store8(iv, load8(iv) ^ 1);
    aes_test_bad_auth(hw, p, kn, 21, 33);
    store8(iv, load8(iv) ^ 1);
    store8(key + kn - 1, load8(key + kn - 1) ^ 1);
    aes_test_bad_auth(hw, p, kn, 21, 33);
    store8(key + kn - 1, load8(key + kn - 1) ^ 1);
    aes_test_require(aes_test_open(hw, key, kn, iv, aad, 21, cipher, 33, tag, p + 163)
                  && crypto_equal(msg, p + 163, 33), "GCM restored inputs\n");
    return 0;
}

fn aes_test_invalid(hw, p, key, kn, iv, aad, an, input, n, out, tag) {
    cr_copy(p + 512, p, 512);
    aes_test_require(aes_test_seal(hw, key, kn, iv, aad, an, input, n, out, tag) == 0
                  && crypto_equal(p, p + 512, 512), "GCM invalid seal arguments\n");
    aes_test_require(aes_test_open(hw, key, kn, iv, aad, an, input, n, tag, out) == 0
                  && crypto_equal(p, p + 512, 512), "GCM invalid open arguments\n");
    return 0;
}

fn aes_test_args(hw, p) {
    // Separate by more than a payload so each deliberate overlap below
    // triggers only the intended alias check.
    let key = p + 1;
    let iv = p + 65;
    let aad = p + 129;
    let text = p + 193;
    let out = p + 257;
    let tag = p + 321;
    aes_test_require(cr_gcm_lengths(16, 0x1fffffffffffffff, 0xfffffffe0)
                  && cr_gcm_counter(0xfffffffdf) == 0xffffffff
                  && !cr_gcm_lengths(32, 0x2000000000000000, 0)
                  && !cr_gcm_lengths(32, 0, 0xfffffffe1), "GCM maximum lengths\n");
    aes_test_invalid(hw, p, key, 0, iv, aad, 21, text, 33, out, tag);
    aes_test_invalid(hw, p, key, 15, iv, aad, 21, text, 33, out, tag);
    aes_test_invalid(hw, p, key, 24, iv, aad, 21, text, 33, out, tag);
    aes_test_invalid(hw, p, key, 33, iv, aad, 21, text, 33, out, tag);
    aes_test_invalid(hw, p, key, 16, iv, aad, -1, text, 33, out, tag);
    aes_test_invalid(hw, p, key, 16, iv, aad, 21, text, -1, out, tag);
    aes_test_invalid(hw, p, key, 16, iv, aad, 0x2000000000000000, text, 33, out, tag);
    aes_test_invalid(hw, p, key, 16, iv, aad, 21, text, 0xfffffffe1, out, tag);
    aes_test_invalid(hw, p, 0, 16, iv, aad, 21, text, 33, out, tag);
    aes_test_invalid(hw, p, key, 16, 0, aad, 21, text, 33, out, tag);
    aes_test_invalid(hw, p, key, 16, iv, 0, 21, text, 33, out, tag);
    aes_test_invalid(hw, p, key, 16, iv, aad, 21, 0, 33, out, tag);
    aes_test_invalid(hw, p, key, 16, iv, aad, 21, text, 33, 0, tag);
    aes_test_invalid(hw, p, key, 16, iv, aad, 21, text, 33, out, 0);
    aes_test_invalid(hw, p, -1, 16, iv, aad, 21, text, 33, out, tag);
    aes_test_invalid(hw, p, key, 16, iv, aad, 21, 0x7ffffffffffffff0, 33, out, tag);
    aes_test_invalid(hw, p, key, 16, iv, aad, 21, text, 33, 0x7ffffffffffffff0, tag);
    aes_test_invalid(hw, p, key, 16, iv, aad, 21, text, 33, out, 0x7ffffffffffffff0);
    aes_test_invalid(hw, p, key, 16, iv, aad, 21, text, 33, text + 1, tag);
    aes_test_invalid(hw, p, key, 16, iv, aad, 21, text, 33, text - 1, tag);
    aes_test_invalid(hw, p, key, 16, iv, aad, 21, text, 33, key, tag);
    aes_test_invalid(hw, p, key, 16, iv, aad, 21, text, 33, iv, tag);
    aes_test_invalid(hw, p, key, 16, iv, aad, 21, text, 33, aad, tag);
    aes_test_invalid(hw, p, key, 16, iv, aad, 21, text, 33, out, key + 15);
    aes_test_invalid(hw, p, key, 16, iv, aad, 21, text, 33, out, iv);
    aes_test_invalid(hw, p, key, 16, iv, aad, 21, text, 33, out, aad);
    aes_test_invalid(hw, p, key, 16, iv, aad, 21, text, 33, out, text);
    aes_test_invalid(hw, p, key, 16, iv, aad, 21, text, 33, out, out + 32);
    aes_test_require(aes_test_seal(hw, key, 16, iv, 0, 0, 0, 0, 0, tag)
                  && aes_test_open(hw, key, 16, iv, 0, 0, 0, 0, tag, 0), "GCM empty buffers\n");
    store8(tag, load8(tag) ^ 1);
    aes_test_require(!aes_test_open(hw, key, 16, iv, 0, 0, 0, 0, tag, 0), "GCM empty bad tag\n");
    aes_test_require(aes_test_seal(hw, key, 16, iv, aad, 21, text, 33, out, out + 33)
                  && aes_test_open(hw, key, 16, iv, aad, 21, out, 33, out + 33, out)
                  && crypto_equal(out, text, 33), "GCM adjacent ciphertext and tag\n");
    return 0;
}

fn main() {
    let p = cr_alloc(50000);
    if !p { return 1; }
    aes_test_sub(p);
    aes_test_block(p, 16, "69c4e0d86a7b0430d8cdb78070b4c55a");
    aes_test_block(p, 32, "8ea2b7ca516745bfeafc49904b496089");
    aes_test_vectors(0, p);
    aes_test_vectors(1, p);
    aes_test_cross(p);
    aes_test_tamper(0, p, 16);
    aes_test_tamper(0, p, 32);
    aes_test_tamper(1, p, 16);
    aes_test_tamper(1, p, 32);
    aes_test_args(0, p);
    aes_test_args(1, p);
    if crypto_aes_gcm_x86_available() {
        syscall(1, 1, "AES-GCM portable + AES-NI\n", 26, 0, 0, 0);
    } else {
        syscall(1, 1, "AES-GCM portable + fallback\n", 28, 0, 0, 0);
    }
    cr_free(p, 50000);
    return 0;
}
