#!/usr/bin/env python3
"""Independent checks for the native commands. Pillow and FFmpeg are test tools only."""
from fractions import Fraction
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

from PIL import Image, ImageChops, ImageDraw


WORK = Path(sys.argv[1]).resolve()
PHOTO = Path(__file__).parent / "restore-data" / "chelsea.png"


def native(command, *args, fail=False):
    p = subprocess.run([WORK / command, *map(str, args)], capture_output=True, timeout=60,
                       env={**os.environ, "PATH": ""})
    assert (p.returncode > 0 and p.stderr) if fail else p.returncode == 0, (args, p.returncode, p.stderr)
    return p.stdout


def cli(*args, **kwargs):
    return native("fleximage", *args, **kwargs)


def pictures():
    original = Image.open(PHOTO).convert("RGBA")
    moved = WORK / "translated.png"
    ImageChops.offset(original, 5, -2).save(moved)
    info = json.loads(cli("info", PHOTO))
    assert (info["width"], info["height"]) == original.size
    assert info["features"] > 25 and sum(info["luma"]) == 128 * 128
    corners = [json.loads(row) for row in cli("features", PHOTO).splitlines()]
    assert len(corners) == info["features"] and all(c["score"] >= 64 for c in corners)
    test = WORK / "ring.png"
    ring = Image.new("L", (32, 24))
    draw = ImageDraw.Draw(ring)
    draw.rectangle((4, 5, 24, 19), fill=255)
    draw.rectangle((8, 8, 15, 16), fill=0)
    ring.save(test)
    loops = [json.loads(row) for row in cli("contours", test, 128, 8).splitlines()]
    assert [l["area"] for l in loops] == [315, -72] and loops[1]["hole"]
    assert all(len(loop["points"]) == 4 for loop in loops)
    ring = Image.new("L", (32, 24))
    ImageDraw.Draw(ring).line((14, 0, 14, 23), fill=255)
    ring.save(test)
    assert json.loads(cli("lines", test, 255, 24, 1)) == {"rho": 14, "theta": 0, "votes": 24}
    cli("contours", test, 127, 6, fail=True)
    match = json.loads(cli("match", PHOTO, moved))
    assert match["inliers"] >= 30 and (match["tx_q16"], match["ty_q16"]) == (5 << 16, -2 << 16)
    flow = json.loads(cli("flow", PHOTO, moved, 64, 54))
    assert (flow["cut"], flow["dx_q16"], flow["dy_q16"]) == (0, 5 << 16, -2 << 16)
    assert flow["confidence"] > 0
    track = [json.loads(row) for row in cli("track", PHOTO, 22, 19, 89, 79, moved, PHOTO).splitlines()]
    assert [(f["x"], f["y"], f["lost"]) for f in track] == [(27, 17, 0), (22, 19, 0)]

    dst = WORK / "result.png"
    cli(PHOTO, dst, "--interpolate", moved, 65536)
    assert Image.open(dst).convert("RGBA").tobytes() == Image.open(moved).tobytes()
    cli(PHOTO, dst, "--segment", 22, 19, 89, 79)
    binary = Image.open(dst).convert("L")
    assert set(binary.tobytes()) == {0, 255}
    out = WORK / "cutout.webp"
    cli(PHOTO, out, "--mask", dst)
    assert Image.open(out).convert("RGBA").getchannel("A").tobytes() == binary.tobytes()
    assert Image.open(out).convert("RGBA").tobytes() == Image.open(WORK / "eye.webp").convert("RGBA").tobytes()
    cli(out, out, "--quality", 81)
    assert Image.open(out).convert("RGBA").getchannel("A").tobytes() == binary.tobytes()
    labels = Image.new("RGBA", (128, 128))
    draw = ImageDraw.Draw(labels)
    draw.line((10, 15, 117, 15), fill="black")
    draw.line((40, 55, 94, 55), fill="white")
    labels.save(dst)
    cli(PHOTO, dst, "--scribbles", dst)
    mask = Image.open(dst).convert("L")
    assert mask.getpixel((50, 15)) == 0 and mask.getpixel((50, 55)) == 255

    # Check option parsing, operation ordering, range checks and in-place save.
    cli(PHOTO, dst, "--fit", 90, "--resize", 76, 48, "--orient", 6,
        "--convolve", 3, 1, 0, 0, -1, 0, -1, 5, -1, 0, -1, 0,
        "--unsharp", 3, 128, 2, "--equalize", "--bilateral", 2, 3, 40,
        "--box", 3, "--median", 1, "--gaussian", 2, "--grayscale",
        "--adaptive", 4, -5, "--erode", 1, "--dilate", 1, "--close", 1,
        "--open", 1, "--sobel", "--canny", 12, 72, "--otsu", "--threshold", 64)
    img = Image.open(dst)
    assert img.size == (48, 76) and set(img.convert("L").tobytes()) <= {0, 255}
    cli(dst, dst, "--super")
    assert Image.open(dst).size == (96, 152)
    jpg = WORK / "result.JPEG"
    cli(PHOTO, jpg, "--quality", 81)
    assert Image.open(jpg).size == (128, 128)
    prior = jpg.read_bytes()
    for opts in (["--quality", 0], ["--resize", 0, 1], ["--adaptive", 1, -256],
                 ["--blur"], ["--denoise", 101], ["--convolve", 3, 1, 0, 1],
                 ["--threshold", "9223372036854775808"], ["--mask", dst]):
        cli(PHOTO, jpg, *opts, fail=True)
        assert jpg.read_bytes() == prior
    cli("flow", PHOTO, moved, 128, 0, fail=True)
    assert not list(WORK.glob("*.part-*"))
    print("PASS image CLI conversions, matching, flow, tracking, segmentation, alpha and failed saves")


def ffmpeg(*args):
    return subprocess.check_output(["ffmpeg", "-nostdin", "-v", "error", "-xerror", "-y",
                                    *map(str, args)], timeout=60)


def streams(path):
    data = subprocess.check_output(["ffprobe", "-v", "error", "-show_streams", "-of", "json", path])
    return {s["codec_type"]: s for s in json.loads(data)["streams"]}


def duration(track):
    return int(track["duration_ts"]) * Fraction(track["time_base"])


def movies():
    if not shutil.which("ffmpeg") or not shutil.which("ffprobe"):
        print("SKIP optional FFmpeg movie oracle")
        return
    ffmpeg("-i", WORK / "cli.mp4", "-f", "null", "-")
    encoders = ffmpeg("-encoders")
    if b"libx264 " not in encoders or b" aac " not in encoders:
        print("SKIP FFmpeg source generation without libx264 and AAC")
        return
    src = WORK / "oracle.mp4"
    dst = WORK / "enhanced.mp4"
    # An external 24000/1001 source with B pictures and an AAC edit list.
    ffmpeg("-f", "lavfi", "-i", "testsrc2=s=194x114:r=24000/1001:d=1.001",
           "-f", "lavfi", "-i", "anoisesrc=r=48000:d=1.001:seed=127:amplitude=0.1",
           "-c:v", "libx264", "-bf", 2, "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "96k", src)
    native("enhance", src, dst, 2, 1, 0)
    before, after = streams(src), streams(dst)
    assert before["video"]["has_b_frames"] and int(after["video"]["nb_frames"]) == 48
    assert Fraction(after["video"]["avg_frame_rate"]) == Fraction(48000, 1001)
    assert all(duration(before[k]) == duration(after[k]) for k in ("video", "audio"))
    def audio(path):
        return ffmpeg("-i", path, "-map", "0:a", "-c:a", "copy", "-f", "adts", "-")
    assert audio(src) == audio(dst)
    ffmpeg("-i", dst, "-f", "null", "-")
    # The VFR input has a pair of long exposures. The last duration is one tick.
    vfr = WORK / "vfr.mp4"
    ffmpeg("-f", "lavfi", "-i", "testsrc2=s=130x74:r=24:d=0.5",
           "-vf", "setpts=PTS+2*gte(N\\,3)+gte(N\\,9)", "-fps_mode", "vfr",
           "-c:v", "libx264", "-bf", 0, "-an", vfr)
    native("enhance", vfr, dst, 2)
    before, after = streams(vfr)["video"], streams(dst)["video"]
    assert duration(before) == duration(after) == Fraction(15, 24)
    assert int(after["nb_frames"]) == 24 and Fraction(after["avg_frame_rate"]) == Fraction(192, 5)
    ffmpeg("-i", dst, "-f", "null", "-")
    # Unsupported audio must not become an apparently successful silent movie.
    bad = WORK / "pcm.mov"
    ffmpeg("-i", src, "-c:v", "copy", "-c:a", "pcm_s16le", bad)
    previous = dst.read_bytes()
    native("enhance", bad, dst, 2, fail=True)
    assert dst.read_bytes() == previous and not list(WORK.glob("*.part-*"))
    print("PASS FFmpeg playback, reordered AVC, AAC packet copy, VFR and unsupported audio")


if __name__ == "__main__":
    pictures()
    movies()
