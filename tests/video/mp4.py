"""Independent MP4 packet, timing, pixel and random-access checks."""
import json
import struct
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1])
app, check, movie = root / "flexvideo", root / "mp4", root / "test.mp4"
ff = ["ffmpeg", "-v", "error", "-xerror", "-y"]


def run(*args):
    return subprocess.check_output(args)


def reject(*args):
    result = subprocess.run(args, capture_output=True, timeout=5)
    assert result.returncode > 0, (args, result.returncode)


def encode(size, refs, high=False, fast=False, audio=False):
    args = [*ff, "-f", "lavfi", "-i", f"testsrc2=size={size}:rate=24:duration=1"]
    if audio:
        args += ["-f", "lavfi", "-i", "anullsrc=d=1", "-map", "1:a", "-map", "0:v", "-c:a", "aac"]
    args += ["-c:v", "libx264", "-profile:v", "high" if high else "baseline",
             "-refs", str(refs), "-threads", "1", "-g", "10"]
    if fast:
        args += ["-movflags", "+faststart"]
    run(*args, movie)


def verify_index():
    info = dict(line.split("=") for line in run(app, "info", movie).decode().splitlines())
    assert info["codec"] == "h264" and info["frames"] == "24"
    packets = json.loads(run("ffprobe", "-v", "error", "-select_streams", "v:0",
                             "-show_packets", "-of", "json", movie))["packets"]
    rows = list(struct.iter_unpack("<5q", run(check, movie)))
    assert len(rows) == len(packets) == 24
    data = movie.read_bytes()
    for i, (row, packet) in enumerate(zip(rows, packets)):
        size, dts, pts, duration, key = row
        # The reader returns media times before movie edit-list shifts.
        shift = int(packets[0]["dts"])
        assert (dts + shift, pts + shift) == (packet["dts"], packet["pts"])
        assert size == int(packet["size"]) and duration == packet["duration"]
        assert key == ("K" in packet["flags"])
        if i in (0, 9, 10, 23):
            pos = int(packet["pos"])
            assert run(app, "packet", movie, str(i)) == data[pos:pos+size]
    assert int(info["duration_ticks"]) == int(info["timescale"]) == sum(r[3] for r in rows)
    reject(app, "packet", movie, "24")
    return info


for w, h, refs in [(16, 16, 1), (126, 90, 3), (320, 180, 5)]:
    encode(f"{w}x{h}", refs, fast=refs == 3, audio=refs > 1)
    info = verify_index()
    assert info["decoder_ready"] == "1"
    assert (int(info["width"]), int(info["height"])) == (w, h)
    reference = run(*ff, "-i", movie, "-pix_fmt", "yuv420p", "-f", "rawvideo", "-")
    assert run(app, "yuv", movie) == reference
    rgba = run(app, "decode", movie)
    stride = 4*w*h
    assert len(rgba) == 24*stride and rgba[3::4] == b"\xff" * (24*w*h)
    assert run(check, movie, "17") == rgba[17*stride:18*stride] + rgba[:stride]
    # Compare against a separate integer BT.601 conversion for the first frame.
    for y in range(0, h, 5):
        for x in range(0, w, 7):
            i = y*w+x
            j = w*h+(y//2)*(w//2)+x//2
            luma = 298*(reference[i]-16)+128
            u, v = reference[j]-128, reference[j+w*h//4]-128
            rgb = [luma+409*v, luma-100*u-208*v, luma+516*u]
            assert rgba[4*i:4*i+3] == bytes(max(0, min(255, c >> 8)) for c in rgb)

# Construct signed composition offsets on a Baseline stream so timing
# and buffering are tested independently of B-picture reconstruction.
encode("96x64", 1)
original = run(app, "decode", movie)
data = bytearray(movie.read_bytes())
order = list(range(24))
for start in (1, 5, 11, 15, 21):
    order[start:start+3] = [start+1, start+2, start]
ctts = bytearray(struct.pack(">I4sII", 16+8*24, b"ctts", 1 << 24, 24))
for i in range(24):
    ctts += struct.pack(">Ii", 1, (order.index(i)-i)*512)
for tag in (b"moov", b"trak", b"mdia", b"minf", b"stbl"):
    at = data.index(tag, data.index(b"moov")) - 4
    size = struct.unpack_from(">I", data, at)[0]
    struct.pack_into(">I", data, at, size+len(ctts))
data[at+size:at+size] = ctts
movie.write_bytes(data)
stride = 96*64*4
expected = b"".join(original[i*stride:(i+1)*stride] for i in order)
assert run(app, "decode", movie) == expected
for i in (0, 1, 2, 3, 10, 11, 17, 23):
    assert run(check, movie, str(i)) == expected[i*stride:(i+1)*stride] + expected[:stride]

# Widen the offsets of a single-track, moov-last file. Media offsets
# remain valid because only the trailing metadata grows.
encode("64x48", 1)
data = bytearray(movie.read_bytes())
box = data.index(b"stco") - 4
count = struct.unpack_from(">I", data, box+12)[0]
offsets = struct.unpack_from(f">{count}I", data, box+16)
for tag in (b"moov", b"trak", b"mdia", b"minf", b"stbl", b"stco"):
    at = data.index(tag, data.index(b"moov")) - 4
    size = struct.unpack_from(">I", data, at)[0]
    struct.pack_into(">I", data, at, size + 4*count)
data[box+4:box+8] = b"co64"
data[box+16:box+16+4*count] = struct.pack(f">{count}Q", *offsets)
movie.write_bytes(data)
verify_index()
encode("128x96", 3, audio=True)
good = movie.read_bytes()
for tag, offset, value in [(b"stts", 12, 0), (b"stsc", 12, 2), (b"stss", 12, 0),
                           (b"avcC", -4, 8), (b"stco", 12, 0xffffffff)]:
    data = bytearray(good)
    pos = data.index(tag, data.index(b"avc1", data.index(b"moov"))) + offset
    data[pos:pos+4] = struct.pack(">I", value)
    movie.write_bytes(data)
    reject(app, "info", movie)

encode("128x96", 3, high=True, fast=True, audio=True)
assert verify_index()["decoder_ready"] == "1"
reference = run(*ff, "-i", movie, "-pix_fmt", "yuv420p", "-f", "rawvideo", "-")
assert run(app, "yuv", movie) == reference
stride = 128*96*3//2
for i in (0, 1, 7, 10, 17, 23):
    assert run(app, "yuv", movie, str(i)) == reference[i*stride:(i+1)*stride]
reject(app, "decode", movie, "24")
print("MP4 timing, interleaved audio, AVC packets, YUV, RGBA and seeking passed")

# A non-row-aligned second slice exercises prediction and filter boundaries.
run(*ff, "-f", "lavfi", "-i", "testsrc2=size=176x144:rate=12:duration=1",
    "-c:v", "libx264", "-threads", "1", "-profile:v", "high",
    "-x264-params", "slice-max-mbs=13", movie)
assert run(app, "yuv", movie) == run(*ff, "-i", movie, "-f", "rawvideo", "-")
print("High Profile multi-slice pictures passed")

run(*ff, "-f", "lavfi", "-i", "testsrc2=size=128x96:rate=12:duration=1",
    "-c:v", "libx264", "-threads", "1", "-profile:v", "high",
    "-x264-params", "cqm=jvt:repeat-headers=1:keyint=6", movie)
assert run(app, "yuv", movie) == run(*ff, "-i", movie, "-f", "rawvideo", "-")
print("High Profile scaling matrices and repeated headers passed")
