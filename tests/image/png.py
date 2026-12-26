#!/usr/bin/env python3
"""Exercise the standalone Flexscript PNG codec with Python zlib and Pillow oracles."""

import argparse
import io
import os
from pathlib import Path
import random
import struct
import subprocess
import tempfile
import zlib

from PIL import Image


ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / "build/image-png"
COMPILER = Path(os.environ.get("FLEX_COMPILER", ROOT / "build/orbit/flexscript")).resolve()
SIGNATURE = b"\x89PNG\r\n\x1a\n"
ADAM7 = [(0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4),
         (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2)]
DEPTHS = {0: (1, 2, 4, 8, 16), 2: (8, 16), 3: (1, 2, 4, 8), 4: (8, 16), 6: (8, 16)}


def chunk(tag, data=b""):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))


def ihdr(w=1, h=1, depth=8, color=6, compression=0, filtering=0, interlace=0):
    return chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, depth, color, compression, filtering, interlace))


def png(header, z, before=b"", after=b"", split=False):
    if split:
        stream = chunk(b"IDAT") + b"".join(chunk(b"IDAT", z[i:i+1]) for i in range(len(z)))
        stream += chunk(b"IDAT")
    else:
        stream = chunk(b"IDAT", z)
    return SIGNATURE + header + before + stream + after + chunk(b"IEND")


def filter_row(raw, previous, unit, mode):
    data = bytearray([mode])
    for i, sample in enumerate(raw):
        a = raw[i-unit] if i >= unit else 0
        b = previous[i] if previous else 0
        c = previous[i-unit] if previous and i >= unit else 0
        predictor = a + b - c
        paeth = min((a, b, c), key=lambda x: abs(predictor - x))
        data.append((sample - (0, a, b, (a+b)//2, paeth)[mode]) % 256)
    return data


def fixture(color, depth, interlace, w, h, first):
    """Build raw samples, encode independent filtered passes and derive RGBA directly."""
    rng = random.Random(repr((color, depth, interlace, w, h, first)))
    channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[color]
    high = (1 << depth) - 1
    samples = [tuple(rng.randrange(high+1) for _ in range(channels)) for _ in range(w*h)]
    before = chunk(b"tEXt", b"fixture\0Flexscript")
    key = None
    if color == 3:
        palette = [(i, 255-i, i*73 % 256) for i in range(high+1)]
        alphas = bytes(i*31 % 256 for i in range(max(1, high-1)))
        before += chunk(b"PLTE", bytes(c for p in palette for c in p)) + chunk(b"tRNS", alphas)
        samples[0] = (0,)
        if w*h > 1:
            samples[1] = (high,)
    elif color in (0, 2):
        key = samples[0]
        before += chunk(b"tRNS", struct.pack(">" + "H"*channels, *key))
        if depth == 16 and len(samples) > 1:
            samples[1] = (key[0] ^ 1,) + key[1:]
    expected = bytearray()
    for pixel in samples:
        if color == 3:
            index, = pixel
            expected.extend((*palette[index], alphas[index] if index < len(alphas) else 255))
        else:
            scaled = [round(v*255/high) for v in pixel]
            rgb = scaled[:3] if color in (2, 6) else [scaled[0]]*3
            alpha = scaled[-1] if color in (4, 6) else (0 if pixel == key else 255)
            expected.extend((*rgb, alpha))
    body = bytearray()
    for k, (x0, y0, dx, dy) in enumerate(ADAM7 if interlace else [(0, 0, 1, 1)]):
        if x0 >= w or y0 >= h:
            continue
        previous = None
        for line, y in enumerate(range(y0, h, dy)):
            row = [v for x in range(x0, w, dx) for v in samples[y*w+x]]
            if depth < 8:
                # The low padding bits are deliberately nonzero.
                bits = "".join(f"{v:0{depth}b}" for v in row)
                bits += "1" * (-len(bits) % 8)
                raw = int(bits, 2).to_bytes(len(bits)//8, "big")
            else:
                raw = struct.pack(">" + ("H" if depth == 16 else "B")*len(row), *row)
            body += filter_row(raw, previous, max(1, channels*depth//8), (k+line+first) % 5)
            previous = raw
    compressed = zlib.compress(body)
    encoded = png(ihdr(w, h, depth, color, interlace=interlace), compressed, before,
                  chunk(b"teST", b"ignored"), split=interlace)
    return encoded, bytes(expected)


def pack_bits(bits):
    bits += "0" * (-len(bits) % 8)
    return bytes(int(bits[i:i+8][::-1], 2) for i in range(0, len(bits), 8))


def huffman_stream(lens, distances, payload):
    """Use a simple four-bit code for each code length, with no repeat symbols."""
    header = "101"  # BFINAL followed by dynamic BTYPE, low bits first
    header += f"{len(lens)-257:05b}"[::-1] + f"{len(distances)-1:05b}"[::-1] + "1111"
    header += "000"*3 + "001"*16
    return pack_bits(header + "".join(f"{v:04b}" for v in lens + distances) + payload)


def zlib_stream(deflate, raw):
    return b"\x78\x01" + deflate + struct.pack(">I", zlib.adler32(raw))


def verify_output(encoded, w, h, expected):
    assert encoded.startswith(SIGNATURE)
    at = len(SIGNATURE)
    chunks = []
    while at < len(encoded):
        n, tag = struct.unpack_from(">I4s", encoded, at)
        body = encoded[at+8:at+8+n]
        assert chunk(tag, body) == encoded[at:at+n+12], tag
        chunks.append((tag, body))
        at += n+12
    assert at == len(encoded)
    assert [tag for tag, _ in chunks] == [b"IHDR", b"IDAT", b"IEND"]
    assert chunk(*chunks[0]) == ihdr(w, h) and not chunks[-1][1]
    compressed = chunks[1][1]
    reader = zlib.decompressobj()
    raw = reader.decompress(compressed) + reader.flush()
    assert reader.eof and not reader.unused_data and not reader.unconsumed_tail
    assert len(raw) == h*(w*4+1)
    filters = set(raw[::w*4+1])
    assert filters <= set(range(5))
    with Image.open(io.BytesIO(encoded)) as image:
        assert image.mode == "RGBA" and image.size == (w, h) and image.tobytes() == expected
    return (compressed[2] >> 1) & 3, filters


def run_tests(driver, work):
    path = work / "fixture.png"
    checks = 0
    block_types, filters = set(), set()
    signatures = []

    def run(data, expected=None, alpha=None, encode=False):
        nonlocal checks
        path.write_bytes(data)
        with path.open("rb") as file:
            result = subprocess.run([str(driver)] + (["encode"] if encode else []),
                                    stdin=file, capture_output=True, timeout=15)
        checks += 1
        if expected is None:
            assert result.returncode == 2 and result.stderr and not result.stdout, (
                checks, result.returncode, result.stderr, data[:100])
            return
        assert result.returncode == 0, (checks, result.returncode, result.stderr, data[:100])
        w, h = struct.unpack_from(">II", data, 16)
        assert struct.unpack_from("<4Q", result.stdout) == (w, h, w*4, alpha), checks
        end = 32 + w*h*4
        assert result.stdout[32:end] == expected, (checks, data[:100])
        if encode:
            encoded = result.stdout[end:]
            kind, modes = verify_output(encoded, w, h, expected)
            block_types.add(kind)
            filters.update(modes)
            signatures.append((len(encoded), zlib.crc32(encoded)))
            run(encoded, expected, True)
            return len(encoded)
        assert len(result.stdout) == end

    # Pillow's encoder provides independently generated files and metadata.
    rng = random.Random(1729)
    rgba = Image.frombytes("RGBA", (73, 57), rng.randbytes(73*57*4))
    for mode in ("RGB", "RGBA", "L", "LA", "1", "P"):
        source = rgba.convert(mode)
        if mode == "P":
            source.info["transparency"] = bytes(range(256))
        exif = Image.Exif()
        exif[274] = 8
        stream = io.BytesIO()
        source.save(stream, format="PNG", exif=exif)
        with Image.open(io.BytesIO(stream.getvalue())) as reference:
            run(stream.getvalue(), reference.convert("RGBA").tobytes(), mode in ("RGBA", "LA", "P"), True)

    # All fifteen legal color/depth pairs, row predictors and small Adam7 passes.
    for color, depths in DEPTHS.items():
        for depth in depths:
            for interlace in (0, 1):
                for first in range(5):
                    run(*fixture(color, depth, interlace, 19, 17, first), True, first == 0)
            for w, h in ((1, 1), (1, 9), (3, 2), (7, 1), (2, 7)):
                run(*fixture(color, depth, 1, w, h, 4), True)

    # Literal and distance codes as long as 15 bits, with a far match and an
    # EOB in the last byte. The other stream has no distance codes at all.
    lens = list(range(1, 15)) + [0]*242 + [15, 15]
    distances = list(range(1, 15)) + [15, 15]
    payload = "0"*254 + "1"*30 + f"{61:06b}"[::-1] + "1"*14 + "0"
    for tree, dist, bits in [(lens, distances, payload), ([1]+[0]*255+[1], [0], "0"*257+"1")]:
        compressed = zlib_stream(huffman_stream(tree, dist, bits), bytes(257))
        assert zlib.decompress(compressed) == bytes(257)
        run(png(ihdr(64), compressed), bytes(256), True, True)

    # A match into the previous block, at the exact 32 KiB window boundary.
    # The 15-bit distance code starts at bit seven, with 13 extra bits.
    stored = struct.pack("<BHH", 0, 32768, 32767) + bytes(32768)
    dist = list(range(1, 15)) + [0]*14 + [15, 15]
    tail = huffman_stream(lens, dist, "0"*6 + "1"*43 + "1"*14 + "0")
    compressed = zlib_stream(stored+tail, bytes(32777))
    assert zlib.decompress(compressed) == bytes(32777)
    run(png(ihdr(32776, color=0), compressed), b"\0\0\0\xff"*32776, False)
    # The same data violates the smaller window declared by this new zlib header.
    run(png(ihdr(32776, color=0), b"\x08\x1d"+compressed[2:]))

    # Exercise multi-block streams, window sizes, overlapping copies and flush boundaries.
    w, h = 257, 130
    row = bytes([17, 0, 18, 245])*w
    pixels = row*h
    raw = (b"\0"+row)*h
    incoming = set()
    for strategy in (zlib.Z_DEFAULT_STRATEGY, zlib.Z_FIXED, zlib.Z_HUFFMAN_ONLY, zlib.Z_RLE, zlib.Z_FILTERED):
        for level in (0, 6, 9):
            c = zlib.compressobj(level, zlib.DEFLATED, 9 if level == 6 else 15, 8, strategy)
            compressed = c.compress(raw[:8013]) + c.flush(zlib.Z_SYNC_FLUSH)
            compressed += c.compress(raw[8013:76000]) + c.flush(zlib.Z_FULL_FLUSH)
            compressed += c.compress(raw[76000:]) + c.flush()
            incoming.add((compressed[2] >> 1) & 3)
            run(png(ihdr(w, h), compressed), pixels, True)
    assert incoming == {0, 1, 2}

    def encode_rows(rows):
        w = len(rows[0])//4
        source = b"".join(b"\0" + row for row in rows)
        return run(png(ihdr(w, len(rows)), zlib.compress(source)), b"".join(rows), True, True)

    assert encode_rows([row]*h) < len(raw)//50
    for height in (254, 255, 256, 511):
        # 255 rows occupy exactly 65535 filtered bytes.
        noisy = [rng.randbytes(256) for _ in range(height)]
        size = encode_rows(noisy)
        assert size <= 63 + height*257 + 5*((height*257+65534)//65535)
    prior = bytes(256) + rng.randbytes(256)
    hybrid = bytes([90])*256 + prior[256:]
    average = bytearray()
    for i, value in enumerate(hybrid):
        average.append(((average[i-4] if i >= 4 else 0)+value)//2)
    encode_rows([bytes(512), bytes([85])*512, prior, hybrid, bytes(average)])
    encode_rows([rng.randbytes(4*3001) for _ in range(10)] + [bytes(4*3001)]*12)
    assert block_types == {0, 1, 2}, block_types
    assert filters == set(range(5)), filters

    # Invalid chunks and stream boundaries. Keep CRCs correct for tests which
    # should reach the zlib, Huffman, scanline and palette validators.
    valid = png(ihdr(), zlib.compress(bytes(5)))
    for i in range(len(valid)):
        run(valid[:i])
        run(valid[:i] + bytes([valid[i] ^ 1]) + valid[i+1:])
    for args in (dict(w=0), dict(h=0), dict(w=40000001), dict(w=0xffffffff, h=0xffffffff),
                 dict(depth=4), dict(color=7), dict(color=3, depth=16), dict(interlace=2),
                 dict(compression=1), dict(filtering=1)):
        run(png(ihdr(**args), zlib.compress(bytes(5))))
    pal = chunk(b"PLTE", b"\x12\x34\x56")
    trns = chunk(b"tRNS", b"\x80")
    gray = ihdr(color=0)
    indexed = ihdr(color=3, depth=1)
    one = zlib.compress(bytes(2))
    z = zlib.compress(bytes(5))
    run(png(indexed, one, pal), b"\x12\x34\x56\xff", False, True)
    run(png(ihdr(), z, pal), bytes(4), True)
    run(png(ihdr(color=2), zlib.compress(bytes(4)), pal), b"\0\0\0\xff", False)
    run(png(ihdr(color=2), zlib.compress(bytes(4)), pal+chunk(b"tRNS", bytes(6))), bytes(4), True)
    for bad in (
        valid + b"\0", valid + valid, valid[:-12] + chunk(b"IEND", b"\0"),
        valid[:33] + b"\xff"*4 + valid[37:], SIGNATURE + ihdr() + chunk(b"IEND"),
        png(ihdr(), z, ihdr()), png(ihdr(), z, chunk(b"ABCD")), png(ihdr(), z, chunk(b"a?Cd")),
        png(ihdr(), z, trns), png(ihdr(), z, after=pal), png(ihdr(), z, after=trns),
        png(ihdr(), z[:1], after=chunk(b"tEXt", b"k\0v") + chunk(b"IDAT", z[1:])),
        png(gray, one, pal), png(gray, one, chunk(b"tRNS", b"\x01\0")),
        png(ihdr(color=2), zlib.compress(bytes(4)), chunk(b"tRNS", b"\0"*5)),
        png(indexed, one), png(indexed, one, trns+pal), png(indexed, one, pal+pal),
        png(indexed, one, pal+trns+trns), png(indexed, one, chunk(b"PLTE", bytes(9))),
        png(indexed, one, chunk(b"PLTE", bytes(4))), png(indexed, one, chunk(b"PLTE")),
        png(indexed, one, pal+chunk(b"tRNS", bytes(2))), png(indexed, zlib.compress(b"\0\x80"), pal),
        png(ihdr(), zlib.compress(b"\x05"+bytes(4))),
    ):
        run(bad)
    for invalid in (
        b"", z[:7], z[:-1], z+z, z+b"\0", z[:-1]+bytes([z[-1]^1]),
        b"\x78\x20"+z[2:], b"\x78\0"+z[2:], b"\x88\x1c"+z[2:],
        zlib.compress(bytes(4)), zlib.compress(bytes(6)), zlib.compress(bytes(1048576)),
        zlib_stream(b"\x07\0", bytes(5)), zlib_stream(b"\x01\x05\0\xff\xff"+bytes(5), bytes(5)),
        zlib_stream(b"\x03\x02\0", bytes(5)), zlib_stream(b"\x05\0\0\0", bytes(5)),
        # Reserved literal, repeat without previous length and repeat overrun.
        zlib_stream(pack_bits("110" + "11000110" + "0000000"), bytes(5)),
        zlib_stream(pack_bits("101" + "0"*14 + "100000000100" + "100"), bytes(5)),
        zlib_stream(pack_bits("101" + "0"*14 + "000000100100" + "1"*16), bytes(5)),
        zlib_stream(huffman_stream([1]+[0]*256, [0], "0"*6), bytes(5)),
        zlib_stream(huffman_stream([1, 1]+[0]*254+[1], [0], "0"*5+"1"), bytes(5)),
        zlib_stream(huffman_stream([2]+[0]*255+[2], [0], "00"*5+"01"), bytes(5)),
    ):
        run(png(ihdr(), invalid))
    print(f"PASS {driver.name} - {checks} PNG checks, all color/depth pairs, Adam7, filters, "
          "DEFLATE block types, checksums, bounds and independent round trips", flush=True)
    return signatures


def check_limits(driver, work, compiler_args):
    limits = work / (driver.name + "-limits")
    subprocess.run([*compiler_args, ROOT / "tests/image/png-limits.flex", "-o", limits], check=True)
    subprocess.run([limits], check=True, timeout=90)

    # At width one, every 16-bit RGBA pixel has a separate filter byte.
    # Generate the full 360 MB scanline stream incrementally.
    path = work / "large.png"
    block = bytes(1_000_000)
    compressor = zlib.compressobj(1)
    body = b"".join(compressor.compress(block) for _ in range(360)) + compressor.flush()
    path.write_bytes(png(ihdr(1, 40000000, 16, 6, interlace=1), body))
    with path.open("rb") as file:
        subprocess.run([driver], stdin=file, stdout=subprocess.DEVNULL, check=True, timeout=90)

    # Pad a valid PNG to exactly 64 MiB with an ancillary chunk.
    small = png(ihdr(), zlib.compress(bytes(5)))
    size = 67108864 - len(small) - 12
    with path.open("wb") as file:
        file.write(small[:33] + struct.pack(">I", size) + b"teST")
        crc = zlib.crc32(b"teST")
        while size:
            part = block[:size]
            file.write(part)
            crc = zlib.crc32(part, crc)
            size -= len(part)
        file.write(struct.pack(">I", crc) + small[33:])
    assert path.stat().st_size == 67108864
    with path.open("rb") as file:
        result = subprocess.run([driver], stdin=file, capture_output=True, check=True, timeout=30)
    assert result.stdout == struct.pack("<4Q", 1, 1, 4, 1) + bytes(4)
    print(f"PASS {driver.name} - 40 MP and 64 MiB input/output limits", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pipeline", choices=("ir", "direct", "both"), default="both")
    parser.add_argument("--lowering-mode", choices=("hardware", "reference"), default="hardware")
    parser.add_argument("--large", action="store_true", help="Also test the 40 MP and 64 MiB limits")
    args = parser.parse_args()
    BUILD.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=BUILD) as directory:
        work = Path(directory)
        signatures = []
        for pipeline in (("ir", "direct") if args.pipeline == "both" else (args.pipeline,)):
            driver = work / pipeline
            compiler_args = [COMPILER, "--native-pipeline", pipeline, "--lowering-mode", args.lowering_mode]
            subprocess.run([*compiler_args, ROOT / "tests/image/png-driver.flex", "-o", driver], check=True)
            signatures.append(run_tests(driver, work))
            if args.large:
                check_limits(driver, work, compiler_args)
        assert signatures[0] == signatures[-1], "Different PNG output across native pipelines"


if __name__ == "__main__":
    main()
