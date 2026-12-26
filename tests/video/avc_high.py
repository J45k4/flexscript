"""Verify the native High Profile encoder with ffprobe and FFmpeg."""
import json
import math
import random
import re
import struct
import subprocess
import sys
import tempfile
from pathlib import Path


app = Path(sys.argv[1]).resolve()
start_code = b"\0\0\0\1"


def decode(stream):
    return subprocess.run(
        ["ffmpeg", "-v", "error", "-xerror", "-threads", "1", "-f", "h264", "-i", "-",
         "-threads", "1", "-fps_mode", "passthrough", "-f", "rawvideo", "-pix_fmt", "yuv420p", "-"],
        input=stream, stdout=subprocess.PIPE, check=True).stdout


def order(count, keyint, bs):
    # Each GOP's last real picture is an anchor, even at early EOF.
    for base in range(0, count, keyint):
        yield base
        end = min(base + keyint, count) - 1
        while base < end:
            anchor = min(base + bs + 1, end)
            yield anchor
            yield from range(base + 1, anchor)
            base = anchor


def inspect(stream, w, h, keyint, bs, picture_types):
    fields = ("stream=codec_name,profile,width,height,pix_fmt,has_b_frames,color_range,"
              "color_space,color_transfer,color_primaries,chroma_location:frame=key_frame,pict_type")
    probe = json.loads(subprocess.run(
        ["ffprobe", "-v", "error", "-f", "h264", "-show_entries", fields, "-of", "json", "-"],
        input=stream, stdout=subprocess.PIPE, check=True).stdout)
    track, = probe["streams"]
    assert (track["codec_name"], track["profile"], track["width"], track["height"],
            track["pix_fmt"]) == ("h264", "High", w, h, "yuv420p")
    assert track["color_range"] == "tv" and track["chroma_location"] == "center"
    assert all(track[k] == "bt709" for k in ("color_space", "color_transfer", "color_primaries"))
    assert track["has_b_frames"] == int(bs > 0 and keyint > 2)
    assert [f["pict_type"] for f in probe["frames"]] == picture_types
    assert [bool(f["key_frame"]) for f in probe["frames"]] == [
        i % keyint == 0 for i in range(len(picture_types))]


def encode(w, h, source, keyint, qp, bs, *, rgba=False, threads=0, probe=False, cycle=False):
    size = 3*w*h//2
    count, rem = divmod(len(source), 4*w*h if rgba else size)
    assert count and not rem
    with tempfile.TemporaryDirectory(dir=app.parent) as tmp:
        path = Path(tmp) / "high.264"
        args = [app, *map(str, (w, h, count, keyint, qp, bs, int(rgba), threads)), path]
        if cycle:
            args.append("cycle")
        data = subprocess.run(args, input=source, stdout=subprocess.PIPE, check=True).stdout
        stream = path.read_bytes()
    assert len(data) == count*(size+32) and stream.startswith(start_code)
    units = iter(stream.split(start_code)[1:])
    frames, types, records = [None]*count, [None]*count, []
    for dts, pts in enumerate(order(count, keyint, bs)):
        off = dts*(size+32)
        row = struct.unpack_from(">8I", data, off)
        records.append(row)
        key = pts % keyint == 0
        assert row[:2] == (pts, dts) and row[3] == key
        if key:
            assert next(units)[:3] == b"\x67\x64\x00" and next(units)[0] == 0x68
        nal = next(units)
        assert row[2] == len(nal)+4 and nal[0] == (0x65 if key else 1 if pts < dts else 0x41)
        types[pts] = "I" if key else "B" if pts < dts else "P"
        frames[pts] = data[off+32:off+32+size]
    assert next(units, None) is None
    native = b"".join(frames)
    assert decode(stream) == native, (w, h, count, keyint, qp, bs)
    if probe:
        inspect(stream, w, h, keyint, bs, types)
    return stream, native, records


def psnr(a, b):
    assert len(a) == len(b)
    return 10*math.log10(255**2 * len(a)/max(1, sum((x-y)**2 for x, y in zip(a, b))))


def moving(w, h, t):
    # Moving edges, regions moving in opposite directions and a temporal
    # luma ramp exercise all three list choices and 8x8 transforms.
    y = bytearray()
    for r in range(h):
        for x in range(w):
            z = x + (t if r < h//2 else -2*t)
            v = 24 + ((z + 2*r + t//2) % 192)
            if 12 < r < h-12 and (x-3*t) % w < 32:
                v = 226 - ((z ^ r) & 31)
            y.append(v)
    u = bytes(64+(x+3*t) % 128 for _ in range(h//2) for x in range(w//2))
    v = bytes(72+(r+t) % 112 for r in range(h//2) for _ in range(w//2))
    return y+u+v


w, h, n, keyint = 194, 126, 28, 17
source = b"".join(moving(w, h, i) for i in range(n))
stream, native, records = encode(w, h, source, keyint, 19, 2, probe=True)
assert sum(row[4] for row in records) > 0  # actual 8x8 transform blocks
assert sum(row[6] for row in records) > 0  # explicit bidirectional MVD syntax
assert len(stream) < len(source)//5 and psnr(source, native) > 40
offset = stream.index(start_code+b"\x67", 4)
assert decode(stream[offset:]) == native[3*w*h*keyint//2:]
assert encode(w, h, source, keyint, 19, 2, threads=1)[0] == stream
coarse, blurred, _ = encode(w, h, source, keyint, 36, 2)
assert len(coarse) < len(stream) and psnr(source, blurred) < psnr(source, native)

# Independently inspect coding tools and the rational timing in the SPS.
trace = subprocess.run(
    ["ffmpeg", "-v", "info", "-f", "h264", "-i", "-", "-frames:v", "1", "-map", "0:v",
     "-c:v", "copy", "-bsf:v", "trace_headers", "-f", "null", "-"],
    input=stream, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, check=True).stderr.decode()
for field, value in {"entropy_coding_mode_flag": 1, "weighted_bipred_idc": 2,
                     "transform_8x8_mode_flag": 1, "max_num_ref_frames": 2,
                     "max_num_reorder_frames": 1, "pic_order_cnt_type": 0,
                     "num_units_in_tick": 1001, "time_scale": 48000}.items():
    assert re.search(rf"\b{field}\s+[01]+ = {value}\b", trace), field

# Three distance-weighted B-skips per group between distinct anchors.
fade = b"".join(bytes([40+8*t])*4096 + bytes([50+4*t])*1024 + bytes([210-3*t])*1024
                for t in range(13))
bs_stream, result, stats = encode(64, 64, fade, 30, 0, 3, probe=True)
assert result == fade
for pts, dts, size, _, _, bi, _, skipped in stats:
    if pts < dts:
        assert bi == skipped == 16 and size < 20
assert len(bs_stream) < len(encode(64, 64, fade, 30, 0, 0, probe=True)[0])

# QP follows the submitted display frame even when its packet is held for
# a later P anchor. Inspect the QP syntax independently in decode order.
cycled, _, stats = encode(64, 64, fade, 11, 5, 4, cycle=True)
headers = subprocess.run(
    ["ffmpeg", "-v", "info", "-f", "h264", "-i", "-", "-map", "0:v", "-c:v", "copy",
     "-bsf:v", "trace_headers", "-f", "null", "-"],
    input=cycled, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, check=True).stderr.decode()
qps = [26+int(value) for value in re.findall(r"\bslice_qp_delta\s+[01]+ = (-?\d+)", headers)]
assert qps == [(row[0]*17+5) % 52 for row in stats]

# A repetitive high-frequency tile codes many bins with very few bits.
# Exercise real cabac_zero_word padding both before a start code and at EOF.
axis = (1, -2, 2, -1)
tile = bytes(128+round(axis[x&3]*axis[y&3]*37/4) for y in range(64) for x in range(64))
padded, _, _ = encode(64, 64, (tile + b"\x80"*2048)*2, 1, 30, 0)
assert padded.endswith(b"\0\0\3") and b"\0\0\3"+start_code+b"\x67" in padded

# Cropping, I_PCM arithmetic restarts, very coarse levels and the largest
# B group. Both frame_num and pic_order_cnt_lsb wrap within the long GOP.
rng = random.Random(935)
for w, h, q, bs in [(2, 2, 0, 8), (2, 62, 1, 0), (34, 30, 0, 2), (64, 48, 10, 1),
                     (82, 34, 24, 4), (130, 102, 39, 3), (96, 48, 51, 8)]:
    size = 3*w*h//2
    raw = b"".join([bytes(size), b"\xff"*size, b"\0\xff"*(size//2), b"\xff\0"*(size//2),
                    rng.randbytes(size), rng.randbytes(size), rng.randbytes(size)])
    encode(w, h, raw, 6, q, bs)
raw = b"".join(bytes([i % 219 + 16])*480 for i in range(280))
encode(20, 16, raw, 275, 21, 8, probe=True)

colors = [(255, 0, 0), (0, 255, 0), (0, 0, 255), (0, 0, 0), (255, 255, 255)]
rgba = b"".join(bytes((*rgb, i % 256)) for rgb in colors for i in range(32*32))
_, result, _ = encode(32, 32, rgba, 1, 18, 8, rgba=True, probe=True)
for i, triplet in enumerate([(63, 102, 240), (173, 42, 26), (32, 240, 118),
                             (16, 128, 128), (235, 128, 128)]):
    yuv = result[1536*i:1536*(i+1)]
    for plane, value in zip([yuv[:1024], yuv[1024:1280], yuv[1280:]], triplet):
        assert max(abs(p-value) for p in plane) <= 2
print("Native AVC High Profile, CABAC, bidirectional prediction and FFmpeg interop passed")
