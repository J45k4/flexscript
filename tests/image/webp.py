#!/usr/bin/env python3
"""Verify the standalone native WebP codec against Pillow and hand-written RFC 9649 streams."""

import argparse
import io
import os
from pathlib import Path
import random
import struct
import subprocess
import tempfile

from PIL import Image, ImageChops


ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / "build/image-webp"
COMPILER = Path(os.environ.get("FLEX_COMPILER", ROOT / "build/orbit/flexscript")).resolve()


def u24(value):
    return value.to_bytes(3, "little")


def chunk(tag, data):
    return tag + struct.pack("<I", len(data)) + data + bytes(len(data) & 1)


def riff(*items):
    body = b"WEBP" + b"".join(items)
    return b"RIFF" + struct.pack("<I", len(body)) + body


def chunks(data):
    assert data[:4] == b"RIFF" and data[8:12] == b"WEBP"
    assert int.from_bytes(data[4:8], "little") == len(data) - 8
    result = {}
    pos = 12
    while pos < len(data):
        tag, size = struct.unpack_from("<4sI", data, pos)
        pos += 8
        assert size <= len(data) - pos and tag not in result
        result[tag] = data[pos:pos+size]
        pos += size
        if size & 1:
            assert data[pos] == 0
            pos += 1
    return result


def extended(size, flags):
    w, h = size
    return chunk(b"VP8X", bytes([flags, 0, 0, 0]) + u24(w-1) + u24(h-1))


def anmf(data, size, offset=(0, 0), flags=0):
    x, y = offset
    w, h = size
    header = u24(x//2) + u24(y//2) + u24(w-1) + u24(h-1) + u24(60) + bytes([flags])
    return chunk(b"ANMF", header + data)


def pillow(image, lossless=True, **options):
    out = io.BytesIO()
    image.save(out, format="WEBP", lossless=lossless, exact=True, **options)
    return out.getvalue()


def gradient(size):
    w, h = size
    raw = bytes(v % 256 for y in range(h) for x in range(w)
                for v in (x*7 + y, x + y*3, 193 + x*2 - y*5, x*11 + y*23))
    return Image.frombytes("RGBA", size, raw)


class Bits:
    """Tiny fixture writer for explicit entropy and transform choices."""

    order = (17, 18, 0, 1, 2, 3, 4, 5, 16, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15)

    def __init__(self):
        self.data = bytearray()
        self.word = self.count = 0

    def put(self, value, count):
        self.word |= value << self.count
        self.count += count
        while self.count >= 8:
            self.data.append(self.word & 255)
            self.word >>= 8
            self.count -= 8

    def code(self, value, n):
        for i in reversed(range(n)):
            self.put((value >> i) & 1, 1)

    def simple(self, first, second=None):
        self.put(5 if second is None else 7, 3)
        self.put(first, 8)
        if second is not None:
            self.put(second, 8)

    def group(self, green=0, red=0, blue=0, alpha=255, distance=0):
        for value in (green, red, blue, alpha, distance):
            self.simple(value)

    def repeat_tree(self, symbol):
        self.put(0, 1)
        self.put(5, 4)
        for value in self.order[:9]:
            self.put(int(value == symbol), 3)

    def normal(self, lengths):
        # A complete, uniform 4-bit tree for symbols 0..15. Limit the
        # number of explicit lengths, leaving the trailing alphabet unused.
        self.put(0, 1)
        self.put(15, 4)
        for symbol in self.order:
            self.put(4 if symbol < 16 else 0, 3)
        self.put(1, 1)
        width = max(2, ((len(lengths)-2).bit_length()+1) & ~1)
        self.put(width//2-1, 3)
        self.put(len(lengths)-2, width)
        for length in lengths:
            self.code(length, 4)
        codes = {}
        previous = code = 0
        for length, symbol in sorted((n, k) for k, n in enumerate(lengths) if n):
            code <<= length - previous
            codes[symbol] = code, length
            previous = length
            code += 1
        return codes

    def file(self, w, h, alpha=True):
        header = (w-1) | ((h-1) << 14) | (alpha << 28)
        tail = bytes([self.word]) if self.count else b""
        return riff(chunk(b"VP8L", b"/" + struct.pack("<I", header) + self.data + tail))


def custom_streams():
    # A mixed residual image exposes all 14 predictor formulas, including
    # the exceptional top, left and rightmost pixels.
    for mode in range(14):
        b = Bits()
        b.put(1, 3)
        b.put(1, 3)
        b.put(0, 1)
        b.group(mode)
        b.put(0, 3)
        for a, z in ((11, 200), (0, 222), (3, 99), (7, 142)):
            b.simple(a, z)
        b.simple(0)
        for k in range(56):
            b.put((5*k + k//3) & 15, 4)
        yield b.file(8, 7)

    # Signed cross-color multipliers and subtract green in reverse order.
    b = Bits()
    b.put(3, 3)
    b.put(0, 4)
    b.group(191, 67, 229)
    b.put(5, 3)
    b.put(0, 3)
    b.group(153, 27, 249)
    yield b.file(9, 7)

    # Three delta-coded colors in one byte of packed two-bit indices.
    # The fourth index lies outside the table and yields transparent black.
    b = Bits()
    b.put(7, 3)
    b.put(2, 8)
    b.put(0, 1)
    b.group(13, 17, 31, 53)
    b.put(0, 3)
    b.group(0xe4)
    yield b.file(4, 1)

    # Alternating groups selected by the red and green entropy image.
    b = Bits()
    b.put(4, 3)
    b.put(0, 4)
    b.simple(0, 1)
    for symbol in (0, 0, 255, 0):
        b.simple(symbol)
    b.put(0b011010, 6)
    b.group(200, 125, 61)
    b.group(15, 67, 199, 101)
    yield b.file(9, 7)

    # Only group 257 is referenced. An unused group still has a nontrivial
    # description that must be consumed before decoding can proceed.
    b = Bits()
    b.put(4, 3)
    b.put(0, 4)
    b.group(1, 1)
    b.normal(list(range(1, 15)) + [15, 15])
    for symbol in (4, 2, 255, 1):
        b.simple(symbol)
    for i in range(1, 258):
        b.group(i & 255, 45, 91)
    yield b.file(4, 4)

    # Longest legal code path, including every length from 1 through 15.
    b = Bits()
    b.put(0, 3)
    codes = b.normal(list(range(1, 15)) + [15, 15])
    for symbol in (54, 211, 255, 0):
        b.simple(symbol)
    for k in range(16):
        b.code(*codes[(11*k) % 16])
    yield b.file(4, 4)

    # The first repeat defaults to length eight. A limit of 43 symbols
    # covers 42 runs of six plus a final run of four, all 256 literals.
    b = Bits()
    b.put(0, 3)
    b.repeat_tree(16)
    b.put(1, 1)
    b.put(2, 3)
    b.put(41, 6)
    for _ in range(42):
        b.put(3, 2)
    b.put(1, 2)
    for symbol in (24, 36, 255, 0):
        b.simple(symbol)
    for green in (0, 255, 1, 152):
        b.code(green, 8)
    yield b.file(4, 1)

    # The largest cache, a hit, and an untouched entry (transparent black).
    b = Bits()
    b.put(2 | (11 << 2), 7)
    key = ((0xff7d4799 * 0x1e35a7bd) & 0xffffffff) >> 21
    lengths = [0]*2328
    lengths[71], lengths[280+key], lengths[2327] = 1, 2, 2
    codes = b.normal(lengths)
    for symbol in (125, 153, 255, 0):
        b.simple(symbol)
    for symbol in (71, 280+key, 2327, 280+key):
        b.code(*codes[symbol])
    yield b.file(4, 1)

    # Use every special 2-D distance and a set of linear distances.
    b = Bits()
    b.put(0, 3)
    green = b.normal([1] + [0]*254 + [2, 2])
    for symbol in (19, 96, 255):
        b.simple(symbol)
    distances = b.normal([4]*16)
    rng = random.Random(17)
    for _ in range(8*17):
        b.code(*green[rng.choice([0, 255])])
    for distance in range(1, 8*17+1):
        b.code(*green[256])
        prefix = distance-1
        extra = 0
        if distance >= 5:
            extra = (distance-1).bit_length()-2
            prefix = 2*extra + ((distance-1) >> extra)
        b.code(*distances[prefix])
        b.put((distance-1) & ((1 << extra)-1), extra)
    yield b.file(17, 16)

    # Every length prefix, including overlapping 4096-pixel copies.
    b = Bits()
    b.put(0, 3)
    green = b.normal([5]*8 + [0]*248 + [5]*24)
    for symbol in (88, 125, 255, 1):
        b.simple(symbol)
    count = 0
    for prefix in range(24):
        b.code(*green[prefix % 8])
        b.code(*green[256+prefix])
        extra = max(0, (prefix-2)//2)
        b.put((1 << extra)-1, extra)
        count += 1 + (prefix+1 if prefix < 4 else (3+(prefix & 1)) << extra)
    while count % 64:
        b.code(*green[3])
        count += 1
    yield b.file(64, count//64)


def alpha_plane(image, mode, compressed):
    w, h = image.size
    values = image.getchannel("A").tobytes()
    raw = bytearray()
    for i, value in enumerate(values):
        left = values[i-1] if i % w else values[i-w] if i >= w else 0
        top = values[i-w] if i >= w else left
        corner = values[i-w-1] if i >= w and i % w else left
        grad = min(255, max(0, left+top-corner))
        raw.append((value-(0, left, top, grad)[mode]) % 256)
    if compressed:
        # The compressed ALPH stream omits the 5-byte VP8L header and
        # carries the samples in green, independent of the other channels.
        green = Image.frombytes("L", (w, h), bytes(raw))
        colors = Image.merge("RGB", (Image.new("L", (w, h), 9), green, green))
        raw = chunks(pillow(colors))[b"VP8L"][5:]
    return chunk(b"ALPH", bytes([(mode << 2) | compressed]) + raw)


class Check:
    def __init__(self, work, pipeline, lowering_mode):
        self.exe = work / pipeline
        self.count = self.invalid = 0
        self.outputs = []
        self.rng = random.Random(1729)
        self.compiler = [COMPILER, "--native-pipeline", pipeline, "--lowering-mode", lowering_mode]
        subprocess.run([*self.compiler, ROOT / "tests/image/webp.flex", "-o", self.exe], check=True)

    def limits(self):
        exe = self.exe.with_suffix(".limits")
        subprocess.run([*self.compiler, ROOT / "tests/image/webp-limits.flex", "-o", exe], check=True)
        subprocess.run([exe], check=True, timeout=90)
        print(f"PASS {self.exe.name} WebP, 40 MP and 64 MiB input/output limits", flush=True)

    def run(self, data, size=(0, 0), quality=0, reject=False):
        request = struct.pack("<4I", len(data), *size, quality & 0xffffffff)
        result = subprocess.run([self.exe], input=request+data, capture_output=True, timeout=15)
        self.count += 1
        assert result.returncode == int(reject), (
            self.count, size, len(data), result.returncode, result.stderr)
        if reject:
            self.invalid += 1
            assert result.stderr and result.stderr != b"stale error" and not result.stdout
            return
        n, w, h, tag = struct.unpack_from("<4I", result.stdout)
        assert len(result.stdout) == n+16
        return (w, h), tag, result.stdout[16:]

    def decode(self, data, lossy=False, expected=None):
        if expected is None:
            expected = Image.open(io.BytesIO(data)).convert("RGBA")
        size, alpha, raw = self.run(data)
        assert size == expected.size and len(raw) == size[0]*size[1]*4
        if min(raw[3::4]) < 255:
            assert alpha
        if not lossy:
            assert raw == expected.tobytes(), (self.count, size)
        else:
            actual = Image.frombytes("RGBA", size, raw)
            delta = ImageChops.difference(actual, expected).getextrema()
            assert delta[3] == (0, 0) and max(m for _, m in delta[:3]) <= 2, (self.count, delta)
        return raw

    def encode(self, image, quality):
        rgba = image.convert("RGBA")
        size, tag, data = self.run(rgba.tobytes(), image.size, quality)
        assert size == image.size and tag == quality
        self.outputs.append(data)
        fields = chunks(data)
        oracle = Image.open(io.BytesIO(data)).convert("RGBA")
        assert oracle.size == image.size
        if not quality:
            assert list(fields) == [b"VP8L"] and fields[b"VP8L"][0] == 47
            assert oracle.tobytes() == rgba.tobytes(), (self.count, size)
        elif rgba.getchannel("A").getextrema()[0] < 255:
            assert list(fields) == [b"VP8X", b"ALPH", b"VP8 "] and fields[b"VP8X"][0] == 16
            assert oracle.getchannel("A").tobytes() == rgba.getchannel("A").tobytes()
        else:
            assert list(fields) == [b"VP8 "]
        self.decode(data, bool(quality), oracle)
        return data

    def lossless(self):
        for data in custom_streams():
            self.decode(data)
        for size in [(1, 1), (2, 1), (1, 7), (15, 1), (3, 9), (73, 57), (211, 199)]:
            w, h = size
            for image in (gradient(size), Image.frombytes("RGBA", size, self.rng.randbytes(4*w*h))):
                for method in (0, 2, 4, 6):
                    self.decode(pillow(image, method=method))
                self.encode(image, 0)
        for colors in (1, 2, 3, 4, 5, 16, 17, 255, 256, 257):
            palette = [self.rng.randbytes(4) for _ in range(colors)]
            raw = b"".join(self.rng.choices(palette, k=113*47))
            image = Image.frombytes("RGBA", (113, 47), raw)
            self.decode(pillow(image, method=6))
            self.encode(image, 0)
        for size in ((16384, 1), (1, 16384)):
            self.encode(Image.new("RGBA", size, (4, 195, 211, 0)), 0)
        large = gradient((509, 313))
        data = self.encode(large, 0)
        assert len(data) < large.width*large.height//4
        assert self.encode(large, 0) == data
        # The alpha hint must not discard an actual, nonopaque alpha plane.
        masked = bytearray(data)
        masked[24] &= 239
        self.decode(masked, expected=large)
        self.decode(riff(extended(large.size, 16), chunk(b"junk", b"abc"),
                         data[12:], chunk(b"EXIF", b"opaque metadata")), expected=large)

    def alpha_and_animation(self):
        for size in ((1, 1), (1, 17), (17, 1), (21, 19)):
            image = gradient(size)
            frame = chunk(b"VP8 ", chunks(pillow(image.convert("RGB"), False))[b"VP8 "])
            for mode in range(4):
                for compressed in (False, True):
                    alpha = alpha_plane(image, mode, compressed)
                    raw = self.decode(riff(extended(size, 16), alpha, frame), True)
                    assert raw[3::4] == image.getchannel("A").tobytes()
        for q in (1, 75, 100):
            self.encode(image.convert("RGB"), q)
            self.encode(image, q)
        noise = Image.frombytes("RGBA", (73, 57), self.rng.randbytes(73*57*4))
        self.decode(pillow(noise, False), True)
        assert chunks(self.encode(noise, 77))[b"ALPH"][0] & 3 == 0
        assert chunks(self.encode(gradient((163, 97)), 77))[b"ALPH"][0] & 3 == 1
        second = image.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        self.decode(pillow(image, save_all=True, append_images=[second], duration=45, loop=0))
        # Intentionally use an opaque background hint and a partial frame.
        anim = chunk(b"ANIM", bytes([17, 113, 47, 255, 0, 0]))
        opaque = pillow(image.convert("RGB"))[12:]
        first = anmf(opaque, size, (4, 2))
        data = riff(extended((29, 27), 2), anim, first, anmf(opaque, size))
        assert self.decode(data)[:4] == b"\0\0\0\xff"
        for lossy in (False, True):
            payload = pillow(image, not lossy)
            fields = chunks(payload)
            frame = b"".join(chunk(k, v) for k, v in fields.items() if k != b"VP8X")
            for flags in range(4):
                first = anmf(frame + chunk(b"test", b"x"), size, (4, 2), flags)
                last = anmf(pillow(second)[12:], size)
                data = riff(extended((29, 27), 18), anim, first, last)
                raw = self.decode(data, lossy)
                assert raw[:4] == bytes(4)
                assert raw[4*(2*29+4)+3] == image.getpixel((0, 0))[3]

    def malformed(self):
        size = (13, 11)
        image = gradient(size)
        valid = pillow(image)
        raw = chunks(next(custom_streams()))[b"VP8L"]
        frame = chunk(b"VP8 ", chunks(pillow(image.convert("RGB"), False))[b"VP8 "])
        alpha = alpha_plane(image, 3, False)
        x = extended(size, 16)
        for cut in (0, 1, 8, 12, 19, len(valid)//2, len(valid)-1):
            self.run(valid[:cut], reject=True)
        # Shorten the actual entropy payload and repair both length fields.
        for cut in sorted(set(range(min(35, len(raw)))) | {len(raw)//2, len(raw)-1}):
            self.run(riff(chunk(b"VP8L", raw[:cut])), reject=True)
        for bad in (b"\x00" + raw[1:], raw[:4] + b"\xe0" + raw[5:], b"/\xff\xff\xff\x0f" + raw[5:]):
            self.run(riff(chunk(b"VP8L", bad)), reject=True)
        anim = chunk(b"ANIM", bytes(6))
        frame1 = anmf(valid[12:], size)
        ax = extended(size, 18)
        cases = [
            riff(extended((12, 11), 16), valid[12:]), riff(x, x, valid[12:]),
            riff(chunk(b"VP8X", bytes(9)), valid[12:]), riff(valid[12:], valid[12:]),
            riff(x, b"junk\xff\xff\xff\xff", valid[12:]), riff(x, alpha, valid[12:]),
            riff(x, valid[12:], b"junk\x01\0\0\0zz"),
            riff(x, alpha, alpha, frame), riff(x, frame, alpha), riff(alpha, frame),
            riff(x, chunk(b"ALPH", b"\0a"), frame), riff(x, chunk(b"ALPH", b"\x02a"), frame),
            riff(x, chunk(b"ALPH", b"\x01\x00"), frame), riff(x, chunk(b"ALPH", b"\x21a"), frame),
            riff(ax, frame1), riff(ax, anim), riff(ax, anim, anmf(valid[12:], size, (2, 0))),
            riff(ax, anim, anmf(valid[12:], (12, 11))), riff(ax, anim, anmf(alpha, size)),
            riff(ax, anim, anmf(valid[12:]+valid[12:], size)),
            riff(ax, anim, frame1, anmf(valid[12:-2], size)),
            riff(ax, anim, frame1, chunk(b"ANMF", b"short")),
            riff(extended((10000, 10000), 18), anim, frame1),
        ]
        for data in cases:
            self.run(data, reject=True)
        for bad in (0, 12, 15):
            b = Bits()
            b.put(2 | (bad << 2), 7)
            b.group()
            self.run(b.file(1, 1), reject=True)
        b = Bits()
        b.put(5, 3)
        b.put(5, 3)
        b.put(0, 3)
        b.group()
        self.run(b.file(1, 1), reject=True)
        for lengths in ([0, 0], [2, 2], [1, 1, 1], [1, 1] + [0]*279):
            b = Bits()
            b.put(0, 3)
            b.normal(lengths)
            b.group()
            self.run(b.file(1, 1), reject=True)
        # All three repeat opcodes must reject runs crossing the alphabet.
        for symbol, extra, bits, count in ((16, 3, 2, 47), (17, 6, 3, 32), (18, 127, 7, 3)):
            b = Bits()
            b.put(0, 3)
            b.repeat_tree(symbol)
            b.put(0, 1)
            for _ in range(count):
                b.put(extra, bits)
            self.run(b.file(1, 1), reject=True)
        for symbol in (256, 279):
            b = Bits()
            b.put(0, 3)
            codes = b.normal([1] + [0]*(symbol-1) + [1])
            for v in (2, 3, 255, 1):
                b.simple(v)
            if symbol == 279:
                b.code(*codes[0])
            b.code(*codes[symbol])
            b.put(0, 10)
            self.run(b.file(2, 1), reject=True)
        b = Bits()
        b.put(0, 3)
        b.group(distance=40)
        self.run(b.file(1, 1), reject=True)
        for q in (-1, 101):
            self.run(image.tobytes(), size, q, reject=True)
        for w, q in ((16385, 0), (16384, 1)):
            self.run(bytes(w*4), (w, 1), q, reject=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pipeline", choices=("ir", "direct", "both"), default="both")
    parser.add_argument("--lowering-mode", choices=("hardware", "reference"), default="hardware")
    parser.add_argument("--large", action="store_true", help="Also test 40 MP and 64 MiB limits")
    args = parser.parse_args()
    BUILD.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=BUILD) as directory:
        outputs = []
        for pipeline in (("ir", "direct") if args.pipeline == "both" else (args.pipeline,)):
            check = Check(Path(directory), pipeline, args.lowering_mode)
            check.lossless()
            check.alpha_and_animation()
            check.malformed()
            print(f"PASS {pipeline} WebP, {check.count} checks including "
                  f"{check.invalid} rejections, VP8L, VP8/ALPH and composited animation", flush=True)
            outputs.append(check.outputs)
            if args.large:
                check.limits()
        assert outputs[0] == outputs[-1], "Different WebP output across native pipelines"


if __name__ == "__main__":
    main()
