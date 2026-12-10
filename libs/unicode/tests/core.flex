// Unit tests for libs/unicode (utf8, grapheme, linebreak, bidi).

import "test";
import "unicode";

fn make_bytes4(b0, b1, b2, b3) {
    let p = alloc(8);
    store8(p + 0, b0);
    store8(p + 1, b1);
    store8(p + 2, b2);
    store8(p + 3, b3);
    return p;
}

fn test_utf8_valid_and_invalid() {
    let nul = make_bytes4(0, 0, 0, 0);
    ft_eq(unicode_utf8_read("A", 1, 0), (0x41 << 3) | 1, "1-byte ASCII");
    ft_eq(unicode_utf8_read(nul, 1, 0), 1, "embedded NUL U+0000");

    // U+00E9 (0xC3 0xA9), U+20AC (0xE2 0x82 0xAC), U+1F600 (0xF0 0x9F 0x98 0x80)
    let b2 = make_bytes4(0xC3, 0xA9, 0, 0);
    let b3 = make_bytes4(0xE2, 0x82, 0xAC, 0);
    let b4 = make_bytes4(0xF0, 0x9F, 0x98, 0x80);
    ft_eq(unicode_utf8_read(b2, 2, 0), (0xE9 << 3) | 2, "2-byte U+00E9");
    ft_eq(unicode_utf8_read(b3, 3, 0), (0x20AC << 3) | 3, "3-byte U+20AC");
    ft_eq(unicode_utf8_read(b4, 4, 0), (0x1F600 << 3) | 4, "4-byte U+1F600");

    // Invalid sequences
    let overlong = make_bytes4(0xC0, 0xAF, 0, 0);
    let surrogate = make_bytes4(0xED, 0xA0, 0x80, 0);
    let above_max = make_bytes4(0xF4, 0x90, 0x80, 0x80);
    let stray = make_bytes4(0x80, 0, 0, 0);
    ft_eq(unicode_utf8_read(overlong, 2, 0), -1, "overlong rejected");
    ft_eq(unicode_utf8_read(surrogate, 3, 0), -1, "surrogate U+D800 rejected");
    ft_eq(unicode_utf8_read(above_max, 4, 0), -1, "U+110000 rejected");
    ft_eq(unicode_utf8_read(b3, 2, 0), -1, "truncated 3-byte rejected");
    ft_eq(unicode_utf8_read(stray, 1, 0), -1, "stray continuation rejected");
    return 0;
}

fn test_grapheme_clusters() {
    // CRLF: "a\r\nb" -> boundaries at [0, 1, 3, 4]
    let g1 = unicode_graphemes("a\r\nb", 4);
    ft_require(g1 != 0, "graphemes CRLF");
    ft_eq(unicode_grapheme_next(g1, 0), 1, "before CR");
    ft_eq(unicode_grapheme_next(g1, 1), 3, "CRLF stays single cluster");
    ft_eq(unicode_grapheme_previous(g1, 3), 1, "previous from after CRLF");
    unicode_graphemes_free(g1);

    // Combining mark: 'e' (0x65) + U+0301 (0xCC 0x81) + 'x' (0x78)
    let comb = make_bytes4(0x65, 0xCC, 0x81, 0x78);
    let g2 = unicode_graphemes(comb, 4);
    ft_require(g2 != 0, "graphemes combining mark");
    ft_eq(unicode_grapheme_next(g2, 0), 3, "e + acute is 3 bytes");
    ft_eq(unicode_grapheme_next(g2, 3), 4, "trailing x is 1 byte");
    unicode_graphemes_free(g2);

    // Regional indicator pair: U+1F1EB (F0 9F 87 AB) + U+1F1EE (F0 9F 87 AE)
    let ri = alloc(8);
    store8(ri + 0, 0xF0); store8(ri + 1, 0x9F); store8(ri + 2, 0x87); store8(ri + 3, 0xAB);
    store8(ri + 4, 0xF0); store8(ri + 5, 0x9F); store8(ri + 6, 0x87); store8(ri + 7, 0xAE);
    let g3 = unicode_graphemes(ri, 8);
    ft_require(g3 != 0, "graphemes regional indicator");
    ft_eq(unicode_grapheme_next(g3, 0), 8, "RI pair is 1 cluster");
    unicode_graphemes_free(g3);

    // Emoji ZWJ: U+1F469 (F0 9F 91 A9) + U+200D (E2 80 8D) + U+1F4BB (F0 9F 92 BB)
    let zwj = alloc(16);
    store8(zwj + 0, 0xF0); store8(zwj + 1, 0x9F); store8(zwj + 2, 0x91); store8(zwj + 3, 0xA9);
    store8(zwj + 4, 0xE2); store8(zwj + 5, 0x80); store8(zwj + 6, 0x8D);
    store8(zwj + 7, 0xF0); store8(zwj + 8, 0x9F); store8(zwj + 9, 0x92); store8(zwj + 10, 0xBB);
    let g4 = unicode_graphemes(zwj, 11);
    ft_require(g4 != 0, "graphemes emoji ZWJ");
    ft_eq(unicode_grapheme_next(g4, 0), 11, "emoji ZWJ sequence is 1 cluster");
    unicode_graphemes_free(g4);
    return 0;
}

fn test_linebreaks() {
    let m1 = unicode_linebreaks("hello world", 11);
    ft_require(m1 != 0, "linebreaks hello world");
    ft_eq(unicode_line_break(m1, 0), 0, "no break at start");
    ft_eq(unicode_line_break(m1, 5), 0, "no break before space");
    ft_eq(unicode_line_break(m1, 6), 1, "soft break after space");
    ft_eq(unicode_line_break(m1, 11), 2, "mandatory break at end");
    unicode_linebreaks_free(m1);

    let m2 = unicode_linebreaks("a\nb", 3);
    ft_require(m2 != 0, "linebreaks newline");
    ft_eq(unicode_line_break(m2, 2), 2, "mandatory break after LF");
    ft_eq(unicode_line_break(m2, 3), 2, "mandatory break at end");
    unicode_linebreaks_free(m2);

    let m3 = unicode_linebreaks("a, b", 4);
    ft_require(m3 != 0, "linebreaks comma");
    ft_eq(unicode_line_break(m3, 1), 0, "no break before comma");
    ft_eq(unicode_line_break(m3, 3), 1, "soft break after space");
    unicode_linebreaks_free(m3);

    let m4 = unicode_linebreaks("", 0);
    ft_require(m4 != 0, "linebreaks empty");
    ft_eq(unicode_line_break(m4, 0), 2, "empty input has mandatory end");
    unicode_linebreaks_free(m4);
    return 0;
}

fn test_bidi_levels_reordering_and_mirrors() {
    let levels = alloc(16);
    let order = alloc(16 * 8);

    // Pure LTR
    let m1 = unicode_bidi("hello", 5, 2);
    ft_require(m1 != 0, "bidi LTR");
    let i = 0;
    while i < 5 {
        ft_eq(unicode_bidi_level(m1, i), 0, "LTR char level 0");
        i = i + 1;
    }
    let cnt1 = unicode_bidi_line(m1, 0, 5, levels, order, 16);
    ft_eq(cnt1, 5, "LTR line count 5");
    ft_eq(load64(order + 0), 0, "LTR visual 0");
    ft_eq(load64(order + 32), 4, "LTR visual 4");
    unicode_bidi_free(m1);

    // Pure RTL Hebrew: U+05D0 (D7 90), U+05D1 (D7 91), U+05D2 (D7 92)
    let heb = alloc(8);
    store8(heb + 0, 0xD7); store8(heb + 1, 0x90);
    store8(heb + 2, 0xD7); store8(heb + 3, 0x91);
    store8(heb + 4, 0xD7); store8(heb + 5, 0x92);
    let m2 = unicode_bidi(heb, 6, 2);
    ft_require(m2 != 0, "bidi RTL");
    ft_eq(unicode_bidi_level(m2, 0), 1, "RTL level 1");
    ft_eq(unicode_bidi_offset(m2, 1), 2, "scalar 1 at byte offset 2");
    ft_eq(unicode_bidi_index(m2, 4), 2, "byte offset 4 is scalar 2");
    let cnt2 = unicode_bidi_line(m2, 0, 3, levels, order, 16);
    ft_eq(cnt2, 3, "RTL line count 3");
    ft_eq(load64(order + 0), 2, "RTL visual first is logical 2");
    ft_eq(load64(order + 8), 1, "RTL visual second is logical 1");
    ft_eq(load64(order + 16), 0, "RTL visual third is logical 0");
    unicode_bidi_free(m2);

    // Mixed LTR + RTL: "a " + U+05D0 + U+05D1 + " b" (8 bytes, 6 scalars) in LTR mode (0)
    let mix = alloc(16);
    store8(mix + 0, 97);  // 'a'
    store8(mix + 1, 32);  // ' '
    store8(mix + 2, 0xD7); store8(mix + 3, 0x90);
    store8(mix + 4, 0xD7); store8(mix + 5, 0x91);
    store8(mix + 6, 32);  // ' '
    store8(mix + 7, 98);  // 'b'
    let m3 = unicode_bidi(mix, 8, 0);
    ft_require(m3 != 0, "bidi mixed");
    ft_eq(unicode_bidi_level(m3, 0), 0, "mixed 'a' level 0");
    ft_eq(unicode_bidi_level(m3, 2), 1, "mixed Hebrew 0 level 1");
    ft_eq(unicode_bidi_level(m3, 3), 1, "mixed Hebrew 1 level 1");
    ft_eq(unicode_bidi_level(m3, 5), 0, "mixed 'b' level 0");
    let cnt3 = unicode_bidi_line(m3, 0, 6, levels, order, 16);
    ft_eq(cnt3, 6, "mixed line count 6");
    ft_eq(load64(order + 0), 0, "mixed visual 0 is 'a'");
    ft_eq(load64(order + 16), 3, "mixed visual 2 is reversed Hebrew 1");
    ft_eq(load64(order + 24), 2, "mixed visual 3 is reversed Hebrew 0");
    ft_eq(load64(order + 40), 5, "mixed visual 5 is 'b'");
    unicode_bidi_free(m3);

    // Bracket mirrors
    ft_eq(unicode_bidi_mirror(40), 41, "mirror ( -> )");
    ft_eq(unicode_bidi_mirror(41), 40, "mirror ) -> (");
    ft_eq(unicode_bidi_mirror(91), 93, "mirror [ -> ]");
    ft_eq(unicode_bidi_mirror(65), 65, "non-mirrored A unchanged");
    return 0;
}
