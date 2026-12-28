#!/usr/bin/env python3
"""Exchange HPACK blocks with libnghttp2, used only by this test."""

import ctypes as c
from ctypes.util import find_library
import random
import struct
import subprocess
import sys


class NV(c.Structure):
    _fields_ = [
        ("name", c.c_void_p), ("value", c.c_void_p),
        ("namelen", c.c_size_t), ("valuelen", c.c_size_t),
        ("flags", c.c_uint8),
    ]

    def field(self):
        return c.string_at(self.name, self.namelen), c.string_at(self.value, self.valuelen)


lib = c.CDLL(find_library("nghttp2") or "libnghttp2.so.14")
ptr = c.c_void_p
size = c.c_size_t


def api(name, result, *arguments):
    function = getattr(lib, "nghttp2_hd_" + name)
    function.restype = result
    function.argtypes = arguments
    return function


deflate_new = api("deflate_new", c.c_int, c.POINTER(ptr), size)
deflate_del = api("deflate_del", None, ptr)
deflate_resize = api("deflate_change_table_size", c.c_int, ptr, size)
deflate_hd = api("deflate_hd", c.c_ssize_t, ptr, ptr, size, c.POINTER(NV), size)
deflate_size = api("deflate_get_dynamic_table_size", size, ptr)
deflate_limit = api("deflate_get_max_dynamic_table_size", size, ptr)
deflate_count = api("deflate_get_num_table_entries", size, ptr)
deflate_entry = api("deflate_get_table_entry", c.POINTER(NV), ptr, size)
inflate_new = api("inflate_new", c.c_int, c.POINTER(ptr))
inflate_del = api("inflate_del", None, ptr)
inflate_hd = api("inflate_hd2", c.c_ssize_t, ptr, c.POINTER(NV),
                 c.POINTER(c.c_int), ptr, size, c.c_int)
inflate_end = api("inflate_end_headers", c.c_int, ptr)
inflate_size = api("inflate_get_dynamic_table_size", size, ptr)


def deflate(ctx, fields):
    pairs = (NV * len(fields))()
    for pair, (name, value) in zip(pairs, fields):
        pair.name = c.cast(c.c_char_p(name), ptr)
        pair.value = c.cast(c.c_char_p(value), ptr)
        pair.namelen, pair.valuelen = len(name), len(value)
    out = c.create_string_buffer(262144)
    n = deflate_hd(ctx, out, len(out), pairs, len(fields))
    assert 0 <= n <= len(out), n
    return out.raw[:n]


def inflate(ctx, block):
    buf = c.create_string_buffer(block)
    pair, flags = NV(), c.c_int()
    fields = []
    at = 0
    while True:
        n = inflate_hd(ctx, c.byref(pair), c.byref(flags), c.byref(buf, at),
                       len(block) - at, 1)
        assert 0 <= n <= len(block) - at and (n or flags.value), (n, at, block[:40])
        at += n
        if flags.value & 2:  # NGHTTP2_HD_INFLATE_EMIT
            fields.append((*pair.field(), bool(pair.flags & 1)))
        if flags.value & 1:  # NGHTTP2_HD_INFLATE_FINAL
            assert at == len(block) and inflate_end(ctx) == 0
            return fields


def exchange(peer, op, payload):
    peer.stdin.write(struct.pack(">II", op, len(payload)) + payload)
    peer.stdin.flush()
    length, = struct.unpack(">I", peer.stdout.read(4))
    if length == 0xFFFFFFFF:
        return None
    assert length <= 262144
    data = peer.stdout.read(length)
    assert len(data) == length
    return data


def check_decode(peer, ctx, fields, block=None):
    if block is None:
        block = deflate(ctx, fields)
    actual = exchange(peer, 1, block)
    expected = struct.pack(">III", deflate_limit(ctx), deflate_size(ctx),
                           deflate_count(ctx) - 61)
    expected += b"".join(struct.pack(">II", len(k), len(v)) + k + v for k, v in fields)
    assert actual == expected, (block[:50], expected[:100], actual and actual[:100])
    return block


def check_encode(peer, ctx, fields):
    payload = b"".join(struct.pack(">III", len(k), len(v), flag) + k + v
                       for k, v, flag in fields)
    block = exchange(peer, 2, payload)
    assert block is not None
    private = {b"authorization", b"proxy-authorization", b"cookie", b"set-cookie"}
    expected = [(k, v, bool(flag) or k.lower() in private) for k, v, flag in fields]
    decoded = inflate(ctx, block)
    assert decoded == expected, (block[:50], expected[:2], decoded[:2])
    assert inflate_size(ctx) == 0
    return block


def check_padding(peer, ctx):
    # Symbol '0' has five zero bits. Eight repetitions reach every final
    # alignment. Compare valid tails with nghttp2 and reject broken ones.
    for count in range(1, 9):
        padding = (-5 * count) % 8
        width = (5 * count + padding) // 8
        body = ((1 << padding) - 1).to_bytes(width, "big")
        block = bytes([1, 128 + width]) + body
        expected = [(b":authority", b"0" * count)]
        assert inflate(ctx, block) == [(*expected[0], False)]
        reply = exchange(peer, 1, block)
        assert reply[12:] == struct.pack(">II", 10, count) + b":authority" + b"0" * count
        bad = [bytes([1, 129 + width]) + body + b"\xff"]  # padding longer than 7
        if padding:
            bad.append(block[:-1] + bytes([body[-1] ^ 1]))
        for invalid in bad:
            assert exchange(peer, 1, invalid) is None
            assert exchange(peer, 3, b"") == b""


def check_capacities(peer):
    rows = [(b"x-row", b"value-%d" % i) for i in range(160)]
    for limit in (0, 31, 32, 67, 103, 255, 256, 257, 4095, 8191, 65536):
        assert exchange(peer, 3, struct.pack(">I", limit)) == b""
        encoder = ptr()
        assert deflate_new(c.byref(encoder), limit) == 0
        try:
            assert deflate_resize(encoder, limit) == 0
            check_decode(peer, encoder, rows)
            block = check_decode(peer, encoder, rows[:3] + rows[-3:])
            if limit == 65536:
                # The oldest live entry now needs a multi-octet index.
                assert block[0] == 255
        finally:
            deflate_del(encoder)


def exercise(peer, encoder, decoder):
    # Test every static index in order, and all 256 octet codes (including
    # NUL). The leading zeroes make the binary value benefit from Huffman.
    table = [deflate_entry(encoder, i).contents.field() for i in range(1, 62)]
    check_decode(peer, encoder, table, bytes(range(129, 190)))
    check_encode(peer, decoder, [(k, v, 0) for k, v in table])
    check_encode(peer, decoder, [(k, v, 1) for k, v in table])
    for alignment in range(8):
        # Five bits per leading '0' put each code at all eight alignments.
        alphabet = b"0" * (2048 + alignment) + bytes(range(256))
        block = check_decode(peer, encoder, [(b":authority", alphabet)])
        assert block[0] in (1, 65) and block[1] & 128
    check_encode(peer, decoder, [(b"x-octets", bytes(range(256)), 0)])
    check_encode(peer, decoder, [
        (b":method", b"GET", 0), (b":scheme", b"https", 0),
        (b":path", b"/private", 1), (b":authority", b"www.example.com", 0),
        (b"authorization", b"Bearer test", 0), (b"Proxy-Authorization", b"test", 0),
        (b"cookie", b"id=test", 0), (b"x-private", b"test", 1),
    ])
    for size in (0, 1, 126, 127, 128, 254, 255, 16383, 16384, 16511):
        check_encode(peer, decoder, [(b"x", b"a" * size, 0)])
        check_decode(peer, encoder, [(b"x", b"a" * size)])

    # Exercise long-lived contexts, indexed names, evictions, and a
    # reduction followed by a restoration before the next block.
    rng = random.Random(7541)
    names = [b"x-field-%d" % i for i in range(20)] + [b"cache-control", b"location"]
    values = [b"value-%d" % i for i in range(16)] + [b"", b"private", b"/index.html"]
    updates = {0: (4096,), 29: (111,), 58: (0,), 60: (4096,), 127: (31, 1234),
               169: (128,), 190: (511,), 200: (0, 4096)}
    for i in range(256):
        for limit in updates.get(i, ()):
            assert deflate_resize(encoder, limit) == 0
        fields = [(b":status", rng.choice([b"200", b"302", b"404", b"503"]))]
        fields += [(rng.choice(names), rng.choice(values)) for _ in range(rng.randrange(1, 16))]
        if i % 4 == 0:
            fields.append((b"x-binary", rng.randbytes(rng.randrange(10, 300))))
        check_decode(peer, encoder, fields)
        check_encode(peer, decoder, [(k, v, rng.randrange(4) == 0) for k, v in fields])
    check_padding(peer, decoder)
    check_capacities(peer)


def run(executable):
    encoder, decoder = ptr(), ptr()
    assert deflate_new(c.byref(encoder), 4096) == 0
    assert inflate_new(c.byref(decoder)) == 0
    try:
        with subprocess.Popen([executable], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as peer:
            try:
                exercise(peer, encoder, decoder)
            finally:
                if peer.poll() is None:
                    peer.stdin.write(bytes(8))
                    peer.stdin.flush()
            assert peer.wait(timeout=10) == 0
    finally:
        deflate_del(encoder)
        inflate_del(decoder)
    print(f"{executable} passed HPACK exchanges with nghttp2")


if __name__ == "__main__":
    if len(sys.argv) < 2 or not __debug__:
        raise SystemExit("usage: python3 tests/https/hpack.py <compiled hpack-peer> ...")
    for executable in sys.argv[1:]:
        run(executable)
