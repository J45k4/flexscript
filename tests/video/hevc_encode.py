"""Independent HEVC elementary-stream checks for the native packet encoder."""
import json
import math
import random
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1])
driver = root / "hevc_encode"
stream = root / "native-encoder.hevc"
start = b"\0\0\0\1"


def run(*args, data=None):
    return subprocess.run(args, input=data, stdout=subprocess.PIPE, check=True).stdout


def decode(raw):
    return run("ffmpeg", "-v", "error", "-xerror", "-err_detect", "explode", "-threads", "1",
               "-f", "hevc", "-i", "-", "-threads", "1", "-f", "rawvideo", "-pix_fmt",
               "yuv420p", "-", data=raw)


def encode(w, h, qp, interval, data, rgba=False, probe=False):
    count, remainder = divmod(len(data), w*h*4 if rgba else w*h*3//2)
    assert count and not remainder
    native = run(driver, str(w), str(h), str(qp), str(interval), str(count), str(int(rgba)),
                 stream, data=data)
    raw = stream.read_bytes()
    units = raw.split(start)
    assert units.pop(0) == b""
    expected = []
    for i in range(count):
        expected.extend([1] if i % interval else [32, 33, 34, 20])
    assert [unit[0] >> 1 for unit in units] == expected
    assert all(unit[1] == 1 and not (unit[0] & 1) and b"\0\0\1" not in unit for unit in units)
    assert len(native) == count*w*h*3//2
    assert decode(raw) == native, (w, h, qp, interval, rgba)
    if probe:
        info = json.loads(run("ffprobe", "-v", "error", "-show_entries",
                              "stream=codec_name,profile,width,height,coded_width,coded_height,"
                              "pix_fmt,has_b_frames,color_range,color_space,color_transfer,"
                              "color_primaries,chroma_location,r_frame_rate:frame=key_frame,pict_type",
                              "-of", "json", stream))
        track, = info["streams"]
        assert (track["codec_name"], track["profile"], track["pix_fmt"]) == ("hevc", "Main", "yuv420p")
        assert (track["width"], track["height"]) == (w, h)
        assert (track["coded_width"], track["coded_height"]) == ((w+7)&-8, (h+7)&-8)
        assert not track["has_b_frames"] and track["r_frame_rate"] == "24000/1001"
        assert track["color_range"] == "tv" and track["chroma_location"] == "center"
        assert all(track[k] == "bt709" for k in ("color_space", "color_transfer", "color_primaries"))
        assert len(info["frames"]) == count
        for i, frame in enumerate(info["frames"]):
            assert bool(frame["key_frame"]) == (i % interval == 0)
            assert frame["pict_type"] == ("P" if i % interval else "I")
    return native, raw


def psnr(a, b):
    assert len(a) == len(b)
    squared = sum((x-y)**2 for x, y in zip(a, b))
    return 10*math.log10(255**2 * len(a)/max(squared, 1))


# Exercise every 4:2:0 crop residue, single-column and single-row trees,
# high-contrast signals and dense coefficient groups at the QP limits.
rng = random.Random(927)
for w, h, qp in [(2, 2, 0), (2, 74, 1), (64, 2, 9), (34, 30, 0), (32, 32, 16),
                 (36, 24, 21), (70, 52, 29), (128, 72, 39), (130, 102, 51)]:
    size = 3*w*h//2
    source = b"".join([bytes(size), b"\xff"*size, b"\0\xff"*(size//2),
                       b"\xff\0"*(size//2), rng.randbytes(size), rng.randbytes(size)])
    encode(w, h, qp, 5, source, probe=True)

# The QP changes every picture, covering 0..51 and crossing several IDRs.
# The driver also checks each parsed slice QP and the padded reference.
encode(66, 42, "vary", 17, rng.randbytes(66*42*3//2*52), probe=True)
# A partial final CTU row, wavefront entry points, and large QP changes.
encode(386, 226, "vary", 5, rng.randbytes(386*226*3//2*7), probe=True)
# The sequence continues across a POC LSB wrap without an IDR.
encode(18, 12, 22, 261, bytes([128])*(18*12*3//2*263))

# Two independently moving regions with different chroma motion. Start a
# fresh decoder at the second random access point and verify its output.
w, h, count, interval = 194, 126, 37, 19
size = 3*w*h//2
frames = []
for t in range(count):
    y = bytes(18+((x+t*(1 if r < 43 else -2)) % w + r//3) % 212
              for r in range(h) for x in range(w))
    u = bytes(64+(x+3*t) % 128 for _ in range(h//2) for x in range(w//2))
    v = bytes(72+(r+t) % 112 for r in range(h//2) for _ in range(w//2))
    frames.append(y+u+v)
source = b"".join(frames)
native, raw = encode(w, h, 19, interval, source, probe=True)
second = raw.index(start+b"\x40\x01", 4)
assert decode(raw[second:]) == native[interval*size:]
assert len(raw) < len(source)//10 and psnr(source, native) > 42
coarse, small = encode(w, h, 36, interval, source)
assert len(small) < len(raw) and psnr(source, coarse) < psnr(source, native)

# A panning texture cannot be reconstructed cheaply by spatial prediction.
# Compare the size against the same source encoded with IDR every frame.
w, h = 128, 64
rows = [rng.randbytes(w) for _ in range(h)]
pan = b"".join(b"".join(row[t*4:]+row[:t*4] for row in rows)+bytes([128])*(w*h//2)
               for t in range(12))
motion, pred = encode(w, h, 22, 12, pan)
_, intra = encode(w, h, 22, 1, pan)
assert len(pred)*3 < len(intra) and psnr(pan, motion) > 38

# RGBA and planar input agree exactly on BT.709 primaries. Alpha varies
# per pixel. An independent input with different alpha must encode identically.
rgb = [(255, 0, 0), (0, 255, 0), (0, 0, 255), (0, 0, 0), (255, 255, 255)]
yuv = [(63, 102, 240), (173, 42, 26), (32, 240, 118), (16, 128, 128), (235, 128, 128)]
rgba = bytearray(b"".join(bytes((*color, i & 255)) for color in rgb for i in range(34*30)))
reference = b"".join(bytes([y])*1020 + bytes([u])*255 + bytes([v])*255 for y, u, v in yuv)
converted = encode(34, 30, 19, 1, rgba, rgba=True)
assert converted == encode(34, 30, 19, 1, reference)
assert max(abs(a-b) for a, b in zip(converted[0], reference)) <= 2
rgba[3::4] = rng.randbytes(len(rgba)//4)
assert converted == encode(34, 30, 19, 1, rgba, rgba=True)
print("Native HEVC/FFmpeg motion, QP, colour, crop and random access checks passed")
