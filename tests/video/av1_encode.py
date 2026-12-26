"""Independent AV1 Main packet, random-access and reconstruction checks."""
import json
import math
import random
import subprocess
import sys
from pathlib import Path


root = Path(sys.argv[1])
driver = root / "av1_encode"
records = root / "native-av1-records.bin"
rng = random.Random(90174)


def run(*args, data=None):
    return subprocess.run(args, input=data, stdout=subprocess.PIPE, check=True).stdout


installed = run("ffmpeg", "-hide_banner", "-decoders").decode()
decoders = [name for name in ("libdav1d", "libaom-av1") if f" {name} " in installed]
assert decoders, "FFmpeg needs an independent AV1 software decoder"


def decode(data, decoder):
    return run("ffmpeg", "-v", "error", "-xerror", "-err_detect", "explode",
               "-threads", "1", "-f", "obu", "-c:v", decoder, "-i", "-",
               "-threads", "1", "-pix_fmt", "yuv420p", "-f", "rawvideo", "-", data=data)


def split_records(data):
    pos = 0
    while pos < len(data):
        size = int.from_bytes(data[pos:pos+4], "big")
        pos += 4
        assert 0 < size <= len(data)-pos
        yield data[pos:pos+size]
        pos += size
    assert pos == len(data)


def obus(data):
    pos = 0
    while pos < len(data):
        header = data[pos]
        pos += 1
        assert header & 0x87 == 2  # no extension, explicit size, reserved bits clear
        size = shift = 0
        while True:
            assert pos < len(data) and shift < 56
            b = data[pos]
            pos += 1
            size |= (b & 127) << shift
            if b < 128:
                assert not shift or b  # minimal leb128
                break
            shift += 7
        assert 0 < size <= len(data)-pos
        yield header >> 3, data[pos:pos+size]
        pos += size
    assert pos == len(data)


def stream(samples):
    # The raw OBU demuxer needs delimiters. MP4 samples omit them.
    return b"".join(b"\x12\0"+sample for sample in samples)


def encode(w, h, qp, interval, data, rgba=False, probe=False):
    count, remainder = divmod(len(data), w*h*4 if rgba else w*h*3//2)
    assert count and not remainder
    native = run(driver, str(w), str(h), str(qp), str(interval), str(count),
                 str(int(rgba)), records, data=data)
    config, *samples = split_records(records.read_bytes())
    assert config[:4] == b"\x81\x1f\x0c\0"
    (seq,) = obus(config[4:])
    assert seq[0] == 1 and len(samples) == count
    for i, sample in enumerate(samples):
        units = list(obus(sample))
        key = i % interval == 0
        if key:
            assert sample.startswith(config[4:]) and units.pop(0) == seq
        ((kind, body),) = units
        assert kind == 6 and body[0] >> 4 == (1 if key else 3)
        if w <= 4096 and h <= 2304:
            # One uniform tile. The fixed header precedes the tile flag
            # and one zero increment bit for each nontrivial dimension.
            offset = (8 if key else 46) + 1 + (w > 64) + (h > 64)
            value = int.from_bytes(body[offset//8:offset//8+2], "big")
            actual = (value >> (8-offset%8)) & 255
            q = 17*i % 52 if qp == "vary" else qp
            expected = 1+3*(q-1)+(q-1)**2//25 if q else 0
            assert actual == expected, (i, q, actual, expected)
    raw = stream(samples)
    assert len(native) == count*w*h*3//2
    for decoder in decoders:
        assert decode(raw, decoder) == native, (decoder, w, h, qp, interval, rgba)
    if not rgba and qp == 0:
        assert native == data
    if probe:
        info = json.loads(run("ffprobe", "-v", "error", "-threads", "1", "-f", "obu",
                              "-show_entries", "stream=codec_name,profile,level,width,height,"
                              "pix_fmt,color_range,color_space,color_transfer,color_primaries:"
                              "frame=key_frame,pict_type", "-of", "json", "-", data=raw))
        track, = info["streams"]
        assert (track["codec_name"], track["profile"], track["level"]) == ("av1", "Main", 31)
        assert (track["width"], track["height"], track["pix_fmt"]) == (w, h, "yuv420p")
        assert track["color_range"] == "tv"
        assert all(track[k] == "bt709" for k in ("color_space", "color_transfer", "color_primaries"))
        assert len(info["frames"]) == count
        for i, frame in enumerate(info["frames"]):
            assert bool(frame["key_frame"]) == (i % interval == 0)
            assert frame["pict_type"] == ("P" if i % interval else "I")
    return native, samples


def psnr(a, b):
    assert len(a) == len(b)
    squared = sum((x-y)**2 for x, y in zip(a, b))
    return 10*math.log10(255**2 * len(a)/max(squared, 1))


# Exercise every 4:2:0 crop residue, very narrow pictures, a multi-tile
# picture, saturated samples, dense residuals and both QP endpoints.
for w, h, qp in [(2, 2, 0), (2, 66, 1), (64, 2, 23), (34, 22, 17), (68, 36, 26),
                 (70, 54, 51), (4102, 18, 0)]:
    size = 3*w*h//2
    source = b"".join((bytes(size), b"\xff"*size, b"\0\xff"*(size//2),
                       b"\xff\0"*(size//2), rng.randbytes(size), rng.randbytes(size)))
    encode(w, h, qp, 5, source, probe=(w in (70, 4102)))

# Cross all four coefficient-probability contexts and the lossless
# boundary. Start decoding from a later key with a fresh decoder.
w, h = 74, 46
size = w*h*3//2
source = rng.randbytes(52*size)
native, samples = encode(w, h, "vary", 13, source, probe=True)
assert native[:size] == source[:size]
for decoder in decoders:
    assert decode(stream(samples[26:]), decoder) == native[26*size:]

# A partly changing picture must preserve the untouched areas even when
# only chroma changes. Include odd horizontal and vertical motion.
w, h = 194, 126
size = w*h*3//2
frames = []
for t in range(18):
    y = bytes(18+((x+t*(1 if r < 43 else -2)) % w + r//3) % 212
              for r in range(h) for x in range(w))
    u = bytes(64+(x+3*t) % 128 for _ in range(h//2) for x in range(w//2))
    v = bytes(72+(r+t) % 112 for r in range(h//2) for _ in range(w//2))
    frames.append(y+u+v)
frames.insert(6, frames[5][:w*h]+frames[6][w*h:])
source = b"".join(frames)
native, fine = encode(w, h, 19, 11, source)
coarse, small = encode(w, h, 36, 11, source)
assert len(stream(fine)) < len(source)//10 and psnr(source, native) > 42
assert len(stream(small)) < len(stream(fine)) and psnr(source, coarse) < psnr(source, native)

# A pan over uncorrelated texture tests the transmitted motion vectors.
# A still frame repeated at fixed QP should never change its reconstruction.
w, h = 128, 64
rows = [rng.randbytes(w) for _ in range(h)]
pan = b"".join(b"".join(row[t*4:]+row[:t*4] for row in rows)+bytes([128])*(w*h//2)
               for t in range(12))
motion, pred = encode(w, h, 22, 12, pan)
_, intra = encode(w, h, 22, 1, pan)
assert len(stream(pred))*3 < len(stream(intra)) and psnr(pan, motion) > 38
# A single-tile 128x64 P picture has 48 bits before base_q_idx, then
# 33 bits up to global_motion_params at non-zero QP. The PAN is a LAST
# translation (101), row 0 (0000), column +4 (1110 00000).
for sample in pred[1:]:
    ((_, body),) = obus(sample)
    bits = "".join(f"{b:08b}" for b in body[:13])
    assert bits[81:97] == "1010000111000000"

# Negative and diagonal translations with varying chroma. A changed
# region forces explicit local compensation alongside the pan.
image = rng.randbytes(w*h*3//2)
shifted = bytearray()
for offset, stride, height, div in ((0, w, h, 1), (w*h, w//2, h//2, 2),
                                    (w*h*5//4, w//2, h//2, 2)):
    for row in range(height):
        begin = offset+((row-4//div) % height)*stride
        line = image[begin:begin+stride]
        shifted.extend(line[12//div:]+line[:12//div])
shifted[1024:1120] = rng.randbytes(96)
encode(w, h, 0, 7, (image+shifted)*3)
encode(w, h, 28, 7, (image+shifted)*3)

# Odd motion in both directions selects a four-sample bilinear footprint
# for chroma. Include non-uniform chroma to expose any rounding mismatch.
diagonal = b"".join(
    b"".join(rows[(y-t) % h][3*t:]+rows[(y-t) % h][:3*t] for y in range(h))
    + rng.randbytes(w*h//2) for t in range(8)
)
encode(w, h, 22, 8, diagonal)
still = rng.randbytes(w*h*3//2)
decoded, repeated = encode(w, h, 25, 16, still*8)
assert decoded == decoded[:len(still)]*8 and max(map(len, repeated[1:])) < 64

# Lossless means exact preservation of planar input after RGB conversion.
colors = [(255, 0, 0), (0, 255, 0), (0, 0, 255), (0, 0, 0), (255, 255, 255)]
yuv = [(63, 102, 240), (173, 42, 26), (32, 240, 118), (16, 128, 128), (235, 128, 128)]
rgba = bytearray(b"".join(bytes((*color, i & 255)) for color in colors for i in range(34*30)))
reference = b"".join(bytes([y])*1020 + bytes([u])*255 + bytes([v])*255 for y, u, v in yuv)
converted = encode(34, 30, 0, 3, rgba, rgba=True)
assert converted == encode(34, 30, 0, 3, reference)
rgba[3::4] = rng.randbytes(len(rgba)//4)
assert converted == encode(34, 30, 0, 3, rgba, rgba=True)
# Nonuniform RGBA exercises averaging before chroma rounding.
w, h = 70, 38
rgba = bytearray(rng.randbytes(4*w*h))
yuv = bytearray(w*h*3//2)
for i in range(w*h):
    r, g, b = rgba[4*i:4*i+3]
    yuv[i] = 16 + ((11966*r + 40254*g + 4064*b + 32768) >> 16)
for i in range(w*h//4):
    start = 2*(i % (w//2)) + 2*w*(i//(w//2))
    r, g, b = (sum(rgba[4*(start+delta)+channel] for delta in (0, 1, w, w+1))
               for channel in range(3))
    yuv[w*h+i] = 128 + ((28784*b - 6596*r - 22188*g + 131072) >> 18)
    yuv[5*w*h//4+i] = 128 + ((28784*r - 26145*g - 2639*b + 131072) >> 18)
assert encode(w, h, 0, 1, rgba, rgba=True) == encode(w, h, 0, 1, yuv)
short = subprocess.run([driver, str(w), str(h), "0", "3", "1", "1", records],
                       input=rgba[:-1], capture_output=True)
assert short.returncode and b"truncated AV1 encoder input" in short.stderr
print("Native AV1 packet, motion, QP, colour, crop and random access checks passed with",
      ", ".join(decoders))
