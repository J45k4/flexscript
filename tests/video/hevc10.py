"""Verify native Main 10 pictures and HDR10 signaling with FFmpeg."""
import json
import random
import struct
import subprocess
import sys
from array import array
from fractions import Fraction
from pathlib import Path

root = Path(sys.argv[1])
driver = root / "hevc10"
stream = root / "main10.hevc"
start = b"\0\0\0\1"


def run(*args, data=None):
    return subprocess.run(args, input=data, stdout=subprocess.PIPE, check=True).stdout


def words(values):
    samples = array("H", values)
    if sys.byteorder != "little":
        samples.byteswap()
    return samples.tobytes()


def decode(raw):
    return run("ffmpeg", "-v", "error", "-xerror", "-err_detect", "explode", "-threads", "1",
               "-f", "hevc", "-i", "-", "-threads", "1", "-f", "rawvideo", "-pix_fmt",
               "yuv420p10le", "-", data=raw)


def squared_error(source, decoded):
    a = struct.iter_unpack("<H", source)
    b = struct.iter_unpack("<H", decoded)
    return sum((x-y)**2 for (x,), (y,) in zip(a, b))


def probe(raw, w, h, count, interval):
    info = json.loads(run("ffprobe", "-v", "error", "-show_entries",
                          "stream=codec_name,profile,width,height,coded_width,coded_height,"
                          "pix_fmt,has_b_frames,color_range,color_space,color_transfer,"
                          "color_primaries,chroma_location,r_frame_rate:frame=key_frame,pict_type:"
                          "frame_side_data", "-of", "json", "-f", "hevc", "-", data=raw))
    track, = info["streams"]
    assert (track["codec_name"], track["profile"], track["pix_fmt"]) == ("hevc", "Main 10", "yuv420p10le")
    assert (track["width"], track["height"]) == (w, h)
    assert (track["coded_width"], track["coded_height"]) == ((w+7)&-8, (h+7)&-8)
    assert not track["has_b_frames"] and track["r_frame_rate"] == "24000/1001"
    assert track["color_range"] == "tv" and track["chroma_location"] == "center"
    assert track["color_primaries"] == "bt2020" and track["color_space"] == "bt2020nc"
    assert track["color_transfer"] == "smpte2084"
    assert len(info["frames"]) == count
    for i, frame in enumerate(info["frames"]):
        assert bool(frame["key_frame"]) == (i % interval == 0)
        assert frame["pict_type"] == ("P" if i % interval else "I")
        if i % interval:
            continue
        meta = {data["side_data_type"]: data for data in frame["side_data_list"]}
        display = meta["Mastering display metadata"]
        for channel, x, y in (("red", 34000, 16000), ("green", 13250, 34500),
                              ("blue", 7500, 3000), ("white_point", 15635, 16450)):
            assert Fraction(display[channel+"_x"]) == Fraction(x, 50000)
            assert Fraction(display[channel+"_y"]) == Fraction(y, 50000)
        assert Fraction(display["max_luminance"]) == 1000
        assert Fraction(display["min_luminance"]) == Fraction(5, 1000)
        light = meta["Content light level metadata"]
        assert (light["max_content"], light["max_average"]) == (1000, 400)


def encode(w, h, qp, interval, data, check_meta=False):
    count, remainder = divmod(len(data), w*h*3)
    assert count and not remainder
    native = run(driver, str(w), str(h), str(qp), str(interval), str(count), stream, data=data)
    raw = stream.read_bytes()
    units = raw.split(start)
    assert units.pop(0) == b""
    expected = []
    for i in range(count):
        expected.extend([1] if i % interval else [32, 33, 34, 39, 20])
    assert [unit[0] >> 1 for unit in units] == expected
    for unit in units:
        assert unit[1] == 1 and not (unit[0] & 1) and b"\0\0\1" not in unit
        if unit[0] >> 1 == 39:
            # Inspect each IDR in isolation. Metadata persisting from an
            # earlier keyframe could otherwise hide a missing SEI message.
            rbsp = unit[2:].replace(b"\0\0\3", b"\0\0")
            assert rbsp == struct.pack(">BB8H2IBB2HB", 137, 24, 13250, 34500, 7500, 3000,
                                       34000, 16000, 15635, 16450, 10000000, 50, 144, 4, 1000, 400, 128)
    assert len(native) == len(data)
    assert decode(raw) == native, (w, h, qp, interval)
    if check_meta:
        probe(raw, w, h, count, interval)
    return native, raw


# Within each plane the four moving stripes differ only in the two least
# significant bits. They survive both intra and inter coding exactly.
w, h = 128, 64
planes = [(w, h, 512), (w//2, h//2, 500), (w//2, h//2, 704)]
stripes = b"".join(words(base+((4*x//width+t+c)&3) for x in range(width))*rows
                   for t in range(10) for c, (width, rows, base) in enumerate(planes))
native, raw = encode(w, h, 0, 5, stripes, True)
assert native == stripes
second = raw.index(start+b"\x40\x01", 4)
assert decode(raw[second:]) == stripes[5*3*w*h:]
probe(raw[second:], w, h, 5, 5)

# Cropped and single-axis pictures, full-range excursions and dense AC.
rng = random.Random(8192)
for w, h, qp in [(2, 2, 0), (2, 74, 1), (64, 2, 9), (34, 30, 0), (36, 24, 21),
                 (70, 52, 29), (130, 102, 51)]:
    size = 3*w*h//2
    source = words([0]*size+[1023]*size+[0, 1023]*(size//2)+[1023, 0]*(size//2))
    source += words(rng.randrange(1024) for _ in range(2*size))
    encode(w, h, qp, 5, source, True)

# Every slice QP, a partial WPP row and POC wrap without an IDR.
for w, h, count in [(66, 42, 52), (386, 226, 7)]:
    source = words(rng.randrange(1024) for _ in range(3*w*h//2*count))
    encode(w, h, "vary", 5, source, True)
encode(18, 12, 22, 261, words([511])*(18*12*3//2*263))

# Moving texture exercises reference prediction and fractional interpolation.
# A smaller QP should preserve more of the source at a higher bit cost.
w, h = 194, 126
frames = []
for t in range(17):
    y = words(64+(4*((x+t*(3 if r < 43 else -2)) % w)+r//3) % 877
              for r in range(h) for x in range(w))
    u = words(256+3*(x+3*t) % 512 for _ in range(h//2) for x in range(w//2))
    v = words(288+4*(r+t) % 448 for r in range(h//2) for _ in range(w//2))
    frames.append(y+u+v)
source = b"".join(frames)
fine, large = encode(w, h, 19, 9, source, True)
coarse, small = encode(w, h, 36, 9, source)
assert len(small) < len(large) < len(source)//10
assert squared_error(source, fine) < min(16*len(source)//2, squared_error(source, coarse))
print("HEVC Main 10/FFmpeg precision, pictures, HDR10 metadata and random access checks passed")
