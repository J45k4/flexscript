"""Cross-check native H.264 and MP4 with FFmpeg as a decoder only."""
import json
import math
import random
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1])
app = root / "flexvideo"
movie = root / "encoded.mp4"


def run(*cmd, data=None):
    return subprocess.run(cmd, input=data, stdout=subprocess.PIPE, check=True).stdout


def compare(path, w, h, frames, keyint):
    result = json.loads(run("ffprobe", "-v", "error", "-show_entries",
                            "stream=codec_name,codec_tag_string,profile,width,height,avg_frame_rate,"
                            "nb_frames,pix_fmt,has_b_frames,color_range,color_space,color_transfer,"
                            "color_primaries,chroma_location:packet=flags,pts,dts,duration,size",
                            "-of", "json", path))
    track, = result["streams"]
    assert (track["codec_name"], track["codec_tag_string"], track["profile"]) == (
        "h264", "avc1", "Constrained Baseline")
    assert (track["width"], track["height"], track["pix_fmt"]) == (w, h, "yuv420p")
    assert track["color_range"] == "tv" and track["chroma_location"] == "center"
    assert all(track[key] == "bt709" for key in ("color_space", "color_transfer", "color_primaries"))
    assert track["avg_frame_rate"] == "24000/1001" and int(track["nb_frames"]) == frames
    assert track["has_b_frames"] == 0 and len(result["packets"]) == frames
    for i, packet in enumerate(result["packets"]):
        assert ("K" in packet["flags"]) == (i % keyint == 0)
        assert packet["pts"] == packet["dts"] == 1001*i and packet["duration"] == 1001
    raw = run("ffmpeg", "-v", "error", "-xerror", "-threads", "1", "-i", path,
              "-threads", "1", "-f", "rawvideo", "-pix_fmt", "yuv420p", "-")
    assert len(raw) == frames*w*h*3//2 and raw == run(app, "yuv", path)
    return raw


def encode(w, h, frames, keyint, source, *extra):
    run(app, "encode", "--output", movie, "--width", str(w), "--height", str(h),
        "--fps", "24000", "--scale", "1001", "--frames", str(frames),
        "--keyint", str(keyint), *extra, data=source)
    return compare(movie, w, h, frames, keyint)


def psnr(a, b):
    assert len(a) == len(b)
    squared = sum((x-y)**2 for x, y in zip(a, b))
    return 10*math.log10(255**2 * len(a)/max(squared, 1))


# The independent decoder also checks the fixture written via the library.
compare(root / "mp4_encode.mp4", 82, 46, 36, 17)
rng = random.Random(72)
for w, h, qp in [(2, 2, 0), (2, 62, 1), (80, 2, 8), (34, 30, 0), (32, 32, 13),
                 (82, 34, 21), (130, 102, 29), (66, 64, 37), (96, 48, 51)]:
    size = 3*w*h//2
    source = b"".join([bytes(size), b"\xff"*size, b"\0\xff"*(size//2),
                       b"\xff\0"*(size//2), rng.randbytes(size), rng.randbytes(size)])
    encode(w, h, 6, 5, source, "--input", "yuv420p", "--qp", str(qp))

# Crop into partial macroblocks on both axes. Multiple regions move in
# different directions. Test an extended GOP, exact seeks and size/quality.
w, h, count = 194, 126, 37
size = 3*w*h//2
frames = []
for t in range(count):
    y = bytes(18+((x+t*(1 if r < 43 else -2)) % w + r//3) % 212
              for r in range(h) for x in range(w))
    u = bytes(64+(x+3*t) % 128 for _ in range(h//2) for x in range(w//2))
    v = bytes(72+(r+t) % 112 for r in range(h//2) for _ in range(w//2))
    frames.append(y+u+v)
source = b"".join(frames)
native = encode(w, h, count, 19, source, "--codec", "h264", "--input", "yuv420p", "--qp", "19")
good = movie.read_bytes()
assert good.index(b"ftyp") < good.index(b"moov") < good.index(b"mdat")
assert len(good) < len(source)//5 and psnr(source, native) > 40
for i in [0, 15, 16, 18, 19, 20, count-1]:
    assert run(app, "yuv", movie, str(i)) == native[i*size:(i+1)*size]
    packet = run(app, "packet", movie, str(i))
    assert int.from_bytes(packet[:4], "big") == len(packet)-4
    assert packet[4] & 31 == (5 if i % 19 == 0 else 1)
encode(w, h, count, 19, source, "--input", "yuv420p", "--qp", "19", "--threads", "1")
assert movie.read_bytes() == good
# Without a frame count, a clean EOF commits the trailing index. Empty
# input and EOF in the middle of a frame both preserve the previous file.
recording = root / "recording.MP4"
record = [app, "encode", "--output", recording, "--width", str(w), "--height", str(h),
          "--fps", "24000", "--scale", "1001", "--input", "yuv420p", "--qp", "19", "--keyint", "19"]
run(*record, data=source)
recorded = recording.read_bytes()
assert recorded.index(b"mdat") < recorded.index(b"moov") and len(recorded) == len(good)
assert compare(recording, w, h, count, 19) == native
for bad in (b"", source[:size+2]):
    assert subprocess.run(record, input=bad, capture_output=True).returncode > 0
    assert recording.read_bytes() == recorded and not list(root.glob(recording.name + ".part-*"))
# Elementary output repeats parameter sets on every IDR. Verify that a
# fresh decoder can start in the middle and recover the same pictures.
stream = root / "encoded.h264"
annex = [app, "encode", "--output", stream, "--input", "yuv420p", "--qp", "19",
         "--width", str(w), "--height", str(h), "--fps", "24000", "--scale", "1001",
         "--frames", str(count), "--keyint", "19"]
run(*annex, data=source)
bytestream = stream.read_bytes()
start_code = b"\0\0\0\1"
assert bytestream.startswith(start_code + b"\x67")
assert [nal[0] & 31 for nal in bytestream.split(start_code)[1:]] == (
    [7, 8, 5] + [1]*18 + [7, 8, 5] + [1]*17)
for i, offset in [(0, 0), (19, bytestream.index(start_code + b"\x67", 4))]:
    raw = run("ffmpeg", "-v", "error", "-xerror", "-threads", "1", "-f", "h264", "-i", "-",
              "-f", "rawvideo", "-", data=bytestream[offset:])
    assert raw == native[i*size:]
assert subprocess.run(annex, input=source[:-1], capture_output=True).returncode > 0
assert stream.read_bytes() == bytestream and not list(root.glob(stream.name + ".part-*"))
coarse = encode(w, h, count, 19, source, "--input", "yuv420p", "--qp", "36")
assert movie.stat().st_size < len(good) and psnr(source, coarse) < psnr(source, native)

# The default RGBA input ignores alpha, uses limited-range BT.709 and
# permits an IDR for every picture. Protect a completed destination on error.
colors = [(255, 0, 0), (0, 255, 0), (0, 0, 255), (0, 0, 0), (255, 255, 255)]
rgba = b"".join(bytes((*rgb, i % 256)) for rgb in colors for i in range(32*32))
raw = encode(32, 32, len(colors), 1, rgba)
expected = [(63, 102, 240), (173, 42, 26), (32, 240, 118), (16, 128, 128), (235, 128, 128)]
for i, triplet in enumerate(expected):
    frame = raw[i*1536:(i+1)*1536]
    for plane, value in zip([frame[:1024], frame[1024:1280], frame[1280:]], triplet):
        assert max(abs(p-value) for p in plane) <= 2
good = movie.read_bytes()
opts = [app, "encode", "--output", movie, "--width", "32", "--height", "32", "--frames", "5"]
for args in ([], ["--qp", "52"], ["--width", "31"], ["--height", "33"],
             ["--codec", "rpza"], ["--input", "bogus"], ["--keyint", "0"], ["--fps", "0"],
             ["--threads", "13"]):
    data = rgba if args else rgba[:-1]
    result = subprocess.run(opts+args, input=data, capture_output=True)
    assert result.returncode > 0 and movie.read_bytes() == good
assert not list(root.glob(movie.name + ".part-*"))

# Small high-entropy pictures fit Level 3 by dimensions alone. At 60 fps
# the actual stream needs 4.1. Check both out-of-band copies of level_idc
# and both movie layouts, including the native and independent decoders.
noise = rng.randbytes(256*160*3//2*3)
levels = [app, "encode", "--width", "256", "--height", "160", "--fps", "60",
          "--output", movie, "--input", "yuv420p", "--qp", "0"]
for extra in ([], ["--frames", "3"]):
    run(*levels, *extra, data=noise)
    encoded = movie.read_bytes()
    config = encoded.index(b"avcC")+4
    assert encoded[config+3] == encoded[config+11] == 41
    assert b"avc_level_idc=41\n" in run(app, "info", movie)
    assert run("ffprobe", "-v", "error", "-show_entries", "stream=level",
               "-of", "csv=p=0", movie).strip() == b"41"
    assert run("ffmpeg", "-v", "error", "-xerror", "-i", movie,
               "-f", "rawvideo", "-") == run(app, "yuv", movie)
print("Native H.264/MP4 interop, motion, compression, colour and seek checks passed")
