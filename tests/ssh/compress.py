"""Check both native packet codecs against independent Python zlib streams."""

import os
from pathlib import Path
import random
import struct
import subprocess
import sys
import tempfile
import zlib


ROOT = Path(__file__).resolve().parents[2]
LIMIT = 262144
PARTIAL = zlib.Z_PARTIAL_FLUSH
SYNC = zlib.Z_SYNC_FLUSH
LINE = b"\x5e\0\0\0\x01Channel data, binary \xff\x00 and repeated text.\r\n"


def peer(binary, mode, streams):
    """Run many independent streams. Exchange one counted result per packet."""
    request = bytearray()
    for i, stream in enumerate(streams):
        if i:
            request += struct.pack(">II", 0, 1)
        for data, capacity in stream:
            if not (1 <= len(data) <= LIMIT and 1 <= capacity <= LIMIT):
                raise ValueError((len(data), capacity))
            request += struct.pack(">II", len(data), capacity)
            request += data
    request += bytes(8)
    reply = subprocess.check_output([binary, mode], input=request, env={"PATH": ""}, timeout=60)
    offset = 0
    results = []
    for stream in streams:
        packets = []
        for _, capacity in stream:
            count, = struct.unpack_from(">i", reply, offset)
            offset += 4
            if count == -1:
                packets.append(None)
                continue
            if count < 1 or count > capacity or offset + count > len(reply):
                raise AssertionError((mode, count, capacity, offset, len(reply)))
            packets.append(reply[offset:offset+count])
            offset += count
        results.append(packets)
    if offset != len(reply):
        raise AssertionError((mode, "extra bytes", len(reply) - offset))
    return results


def packets(seed, count):
    rng = random.Random(seed)
    data = [bytes([i]) for i in range(256)]
    for i in range(count):
        n = rng.randrange(1, 1800)
        if i % 5 == 0:
            data.append(rng.randbytes(n))
        elif i % 5 == 1:
            data.append(rng.choice(data))
        elif i % 5 == 2:
            data.append((LINE * 48)[:n])
        elif i % 5 == 3:
            data.append(rng.randbytes(13) * (1 + n // 13))
        else:
            data.append(bytes(rng.randrange(16) for _ in range(n)))
    return data


def encode(binary):
    rng = random.Random(631)
    dictionary = rng.randbytes(32768)
    data = [dictionary, dictionary, b"x" * LIMIT, bytes(range(256)) * 1024]
    data += [rng.randbytes(n) for n in (65535, 65536, 131070, 131071, LIMIT - 32)]
    data += packets(145, 1800)
    compressed, = peer(binary, "encode", [[(p, LIMIT) for p in data]])
    decoder = zlib.decompressobj()
    checksum = 1
    for i, (plain, wire) in enumerate(zip(data, compressed)):
        if not wire or not wire.endswith(b"\x00\x00\xff\xff") or len(wire) > len(plain) + 32:
            raise AssertionError(("encoding", i, len(plain), wire and len(wire)))
        if decoder.decompress(wire) != plain or decoder.unconsumed_tail or decoder.unused_data or decoder.eof:
            raise AssertionError(("zlib decode", i, len(plain), len(wire)))
        checksum = zlib.adler32(plain, checksum)
    # SSH never transmits this final block or Adler-32. Appending them here
    # verifies that all the preceding packets belonged to one valid stream.
    if decoder.decompress(b"\x03\x00" + struct.pack(">I", checksum)) or not decoder.eof:
        raise AssertionError("zlib did not reach a clean stream end")
    if len(compressed[0]) < 32000 or len(compressed[1]) > 2048 or len(compressed[2]) > 2048:
        raise AssertionError(("history or run compression", [len(p) for p in compressed[:3]]))
    exact, short, too_large = peer(binary, "encode", [
        [(p, len(c)) for p, c in zip(data, compressed)],
        [(dictionary, len(compressed[0]) - 1), (b"next", 64)],
        [(rng.randbytes(LIMIT), LIMIT)],
    ])
    if exact != compressed or short != [None, None] or too_large != [None]:
        raise AssertionError("encoder capacity or failed-stream handling")
    return len(data)


def decode(binary):
    options = [
        (0, 15, 8, zlib.Z_DEFAULT_STRATEGY),
        (1, 15, 8, zlib.Z_DEFAULT_STRATEGY),
        (6, 15, 8, zlib.Z_DEFAULT_STRATEGY),
        (9, 15, 8, zlib.Z_FILTERED),
        (6, 15, 8, zlib.Z_FIXED),
        (6, 15, 8, zlib.Z_HUFFMAN_ONLY),
        (6, 12, 4, zlib.Z_RLE),
        (9, 9, 1, zlib.Z_DEFAULT_STRATEGY),
    ]
    total = 0
    for j, (level, window, memory, strategy) in enumerate(options):
        data = packets(2026 + j, 1600 if j == 2 else 390)
        data += [LINE * 2500, random.Random(j).randbytes(131071), b"x" * (LIMIT if level else LIMIT - 128)]
        compressor = zlib.compressobj(level, zlib.DEFLATED, window, memory, strategy)
        wire = []
        for i, plain in enumerate(data):
            # One long partial-only stream mirrors OpenSSH. Exercise both
            # flush kinds in the same stream with the other settings.
            flush = PARTIAL if j == 2 or i % 7 else SYNC
            packet = compressor.compress(plain) + compressor.flush(flush)
            wire.append((packet, len(plain)))
        actual, = peer(binary, "decode", [wire])
        for i, (plain, decoded) in enumerate(zip(data, actual)):
            if decoded != plain:
                raise AssertionError(("zlib encode", options[j], i, len(plain), decoded and len(decoded)))
        total += len(data)
    return total


# Test-only DEFLATE construction. Strings are in arrival order, with
# high-bit-first Huffman codes and low-bit-first integer fields.
def low(value, width):
    return f"{value:0{width}b}"[::-1]


def pack(bits):
    return int(bits[::-1], 2).to_bytes((len(bits) + 7) // 8, "little")


def fixed(s):
    if s < 144:
        return f"{s+48:08b}"
    if s < 256:
        return f"{s+256:09b}"
    if s < 280:
        return f"{s-256:07b}"
    return f"{s-88:08b}"


def sync(bits):
    return pack(bits + "000") + b"\x00\x00\xff\xff"


def dynamic(lengths, nl=257, nd=1):
    order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
    return ("001" + low(nl - 257, 5) + low(nd - 1, 5) + "1111"
            + "".join(low(lengths.get(s, 0), 3) for s in order))


def boundaries(binary):
    header = b"\x78\x01"
    ok = []
    bad = []
    # One to eight nine-bit literals cover all possible subdivisions
    # of the empty fixed block that ends an OpenSSH partial flush.
    for k in range(1, 9):
        plain = bytes(range(144, 144 + k))
        bits = "010" + "".join(fixed(c) for c in plain) + fixed(256) + "0100000000"
        cut = len(bits) & ~7
        first = header + pack(bits[:cut])
        second = sync(bits[cut:] + "010" + fixed(65) + fixed(256))
        ok.append([(first, plain), (second, b"A")])
        if cut < len(bits):
            damaged = bytes([second[0] | 1]) + second[1:]
            bad.append([(first, len(plain), plain), (damaged, 1, None)])

    # Literal and EOB only, with an unused distance alphabet. Then a
    # complete tree with the longest possible (15-bit) literal and EOB.
    cl = dynamic({0: 1, 1: 1})
    lengths = "".join(str(int(i in (65, 256))) for i in range(258))
    ok.append([(header + sync(cl + lengths + "01"), b"A")])
    deep = dynamic(dict.fromkeys(range(16), 4))
    lens = [*range(1, 16)] + [0] * 241 + [15, 0]
    deep += "".join(f"{n:04b}" for n in lens)
    ok.append([(header + sync(deep + "1" * 14 + "0" + "1" * 15), b"\x0e")])

    # A single one-bit distance code leaves the other bit invalid. A
    # distance-one match starts in the previous packet and overlaps itself.
    literal = header + sync("010" + fixed(65) + fixed(256))
    single = dynamic({0: 1, 1: 1}, nl=258) + "0" * 256 + "111"
    ok.append([(literal, b"A"), (sync(single + "100"), b"AAA")])
    bad.append([(literal, 1, b"A"), (sync(single + "110"), 3, None)])

    # Maximum distance into the very beginning of the previous packet.
    # Unlike a normal zlib encoder this explicitly uses distance 32768.
    dictionary = random.Random(17).randbytes(32768)
    encoder = zlib.compressobj(0)
    stored = encoder.compress(dictionary) + encoder.flush(SYNC)
    far = sync("010" + fixed(285) + "11101" + "1" * 13 + fixed(256))
    ok.append([(stored, dictionary), (far, dictionary[:258])])
    # A 15-bit distance code plus 13 extra bits can cross the four-byte
    # lookahead boundary, so the suffix must be read from its own cursor.
    long_distance = "010" + fixed(256) + dynamic(dict.fromkeys(range(16), 4), nl=286, nd=30)
    lens = [0] * 256 + [1] + [0] * 28 + [1] + [*range(1, 16)] + [0] * 14 + [15]
    long_distance += "".join(f"{n:04b}" for n in lens)
    ok.append([(stored, dictionary), (sync(long_distance + "1" * 29 + "0"), dictionary[:258])])
    small = bytes([0x18, (-0x1800) % 31]) + stored[2:]
    bad.append([(small, len(dictionary), dictionary), (far, 258, None)])
    bad.append([(header + far, 258, None)])

    # Exact upper bound in both directions. The first header, four
    # stored blocks and an empty sync block cost 2 + 4*5 + 5 bytes.
    full = random.Random(77).randbytes(LIMIT - 27)
    blocks = bytearray(header)
    for pos in range(0, len(full), 65535):
        part = full[pos:pos+65535]
        blocks += struct.pack("<BHH", 0, len(part), 65535 - len(part)) + part
    largest = bytes(blocks) + sync("")
    ok.append([(largest, full)])
    bad.append([(largest, len(full) - 1, None)])
    exact = peer(binary, "encode", [
        [(b"A", len(literal))], [(b"A", len(literal) - 1)],
        [(full, LIMIT)], [(full + b"x", LIMIT)],
    ])
    if len(largest) != LIMIT or exact != [[literal], [None], [largest], [None]]:
        raise AssertionError("smallest fixed and largest stored packets")

    # Independently validate the hand-built positive streams.
    for stream in ok:
        decoder = zlib.decompressobj()
        for wire, expected in stream:
            if decoder.decompress(wire) != expected or decoder.eof:
                raise AssertionError("invalid test stream")
    results = peer(binary, "decode", [[(w, len(p)) for w, p in stream] for stream in ok])
    if results != [[p for _, p in stream] for stream in ok]:
        raise AssertionError("flush alignment, Huffman tree or history limit")

    # Reject finished members, empty packets, unnegotiated dictionaries,
    # reserved blocks and codes, invalid length runs and incomplete trees.
    valid = literal
    invalid = [
        zlib.compress(LINE), header + sync(""), header + b"\x02",
        b"\x78\x00" + valid[2:], b"\x78\x20" + valid[2:],
        bytes([0x88, (-0x8800) % 31]) + valid[2:],
        bytes([0x77, (-0x7700) % 31]) + valid[2:],
        header + b"\x06", header + b"\x00\x01\x00\xff\xffA" + sync(""),
        header + sync("010" + fixed(65) + fixed(286) + fixed(256)),
        header + sync("010" + fixed(65) + fixed(287) + fixed(256)),
        header + sync("010" + fixed(65) + fixed(257) + "11110" + fixed(256)),
        header + sync("010" + fixed(65) + fixed(257) + "11111" + fixed(256)),
        header + sync(dynamic({0: 1, 16: 1}) + "100"),
        header + sync(dynamic({0: 1, 18: 1}) + "1" * 16),
        header + sync(dynamic({0: 1, 1: 1, 2: 1}) + lengths + "01"),
        header + sync(dynamic({0: 1}) + "0" * 258),
        header + sync(cl + "1" * 258 + "01"),
        header + sync(cl + "0" * 258),
        header + sync(dynamic({0: 1, 1: 1}, nl=287) + "0" * 288),
        header + sync(dynamic({0: 1, 1: 1}, nd=31) + "0" * 288),
    ]
    for stream in ok:
        packet = stream[0][0]
        # Test all truncations of the small single-block cases.
        if len(packet) < 256:
            invalid += [packet[:i] for i in range(1, len(packet))]
    bad += [[(packet, LIMIT, None), (valid, 1, None)] for packet in invalid]
    for plain in (b"ab", LINE * 1500, b"x" * LIMIT, b"x" * (LIMIT + 1)):
        compressor = zlib.compressobj()
        wire = compressor.compress(plain) + compressor.flush(PARTIAL)
        bad.append([(wire, min(LIMIT, len(plain) - 1), None), (valid, 1, None)])
    results = peer(binary, "decode", [[(w, cap) for w, cap, _ in stream] for stream in bad])
    for i, (stream, actual) in enumerate(zip(bad, results)):
        for j, ((wire, _, expected), got) in enumerate(zip(stream, actual)):
            if got != expected:
                raise AssertionError(("decoder rejection", i, j, wire[:16].hex()))
    return len(ok), len(bad)


def main():
    with tempfile.TemporaryDirectory() as directory:
        for pipeline in ("direct", "ir"):
            binary = Path(directory) / "compress"
            subprocess.run([sys.argv[1], "--native-pipeline", pipeline,
                            ROOT / "libs/ssh/tests/compress.flex", "-o", binary],
                           env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")}, check=True)
            subprocess.run([binary], env={"PATH": ""}, timeout=30, check=True)
            encoded = encode(binary)
            decoded = decode(binary)
            special, rejected = boundaries(binary)
            print(f"SSH zlib {pipeline} passed {encoded} encoded and {decoded} decoded packets, "
                  f"{special} boundary streams and {rejected} rejection cases", flush=True)


if __name__ == "__main__":
    main()
