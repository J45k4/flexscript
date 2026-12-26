"""Compare both encoding directions with independent QuickTime implementations."""
import json
import random
import subprocess
import sys
from pathlib import Path

app = sys.argv[1]
movie = Path(sys.argv[2])
ffmpeg = ["ffmpeg", "-v", "error", "-xerror", "-threads", "1", "-y"]
rng = random.Random(72)


def run(args, data=None):
    return subprocess.run(args, input=data, stdout=subprocess.PIPE, check=True).stdout


def reject(args, data=None):
    result = subprocess.run(args, input=data, capture_output=True)
    assert result.returncode > 0, (args, result.returncode)


def sequence(pixels):
    buf = bytearray(rng.randbytes(4 * pixels))
    for j in range(13):
        if j == 3:
            buf = bytearray([128, 131, 12, 164] * pixels)
        if j == 7:
            buf = bytearray([0, 5, 7, 130, 255, 255, 221, 89] * ((pixels + 1) // 2))[:4*pixels]
        if j % 3 == 2:
            for i in range(0, pixels, 97):
                buf[4*i:4*i+4] = rng.randbytes(4)
        if j == 10:
            buf[-4:] = b"abcD"
        yield bytes(buf)


def metadata(codec, w, h):
    probe = json.loads(run(["ffprobe", "-v", "error", "-show_entries",
                            "stream=codec_name,width,height,avg_frame_rate,nb_frames:packet=flags",
                            "-of", "json", movie]))
    stream, = probe["streams"]
    assert stream["codec_name"] == codec
    assert (stream["width"], stream["height"]) == (w, h)
    assert stream["avg_frame_rate"] == "24000/1001" and stream["nb_frames"] == "13"
    assert [i for i, p in enumerate(probe["packets"]) if "K" in p["flags"]] == [0, 7]


def compare(raw, codec):
    native = run([app, "decode", movie])
    reference = run(ffmpeg + ["-i", movie, "-f", "rawvideo", "-pix_fmt", "rgba", "-"])
    assert len(native) == len(raw) and native == reference
    if codec == "qtrle":
        assert native == raw
    else:
        assert native[3::4] == b"\xff" * (len(raw) // 4)


encode = [app, "encode", "--output", movie, "--fps", "24000", "--scale", "1001", "--keyint", "7"]
for width, height in [(1, 1), (3, 3), (4, 4), (8, 4), (17, 11), (64, 44),
                      (257, 7), (524, 31), (16, 16), (1920, 12), (2, 200)]:
    source = b"".join(sequence(width * height))
    for name, fmt in [("qtrle", "argb"), ("rpza", "rgb555le")]:
        run(encode + ["--codec", name, "--width", str(width), "--height", str(height),
                      "--frames", "13"], source)
        metadata(name, width, height)
        compare(source, name)
        # Only use complete blocks as input to the reference RPZA encoder.
        if name == "rpza" and (width % 4 or height % 4):
            continue
        run(ffmpeg + ["-f", "rawvideo", "-pix_fmt", "rgba", "-s", f"{width}x{height}",
                      "-i", "-", "-c:v", name, "-pix_fmt", fmt, "-movflags", "+faststart", movie],
            source)
        compare(source, name)

args = encode + ["--width", "4", "--height", "4", "--frames", "2"]
run(args, bytes(128))
good = movie.read_bytes()
reject(args, bytes(127))
reject(args + ["--codec", "unknown"], bytes(128))
reject(args + ["--typo", "1"], bytes(128))
assert movie.read_bytes() == good and not list(movie.parent.glob(movie.name + ".part-*"))
for tag, offset, value in [(b"stsz", 16, 0xffffffff), (b"stco", 12, 0),
                           (b"trak", -4, 7), (b"stsc", 16, 3)]:
    bad = bytearray(good)
    pos = bad.index(tag) + offset
    bad[pos:pos+4] = value.to_bytes(4, "big")
    movie.write_bytes(bad)
    reject([app, "decode", movie])
for size in [0, 7, 27, len(good) - 1]:
    movie.write_bytes(good[:size])
    reject([app, "decode", movie])
print("FFmpeg interoperability, timing, sync samples and invalid MOV tests passed")
