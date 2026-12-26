"""Compare native MP4 HEVC output with an independent decoder."""
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1])
app, movie = root / "flexvideo", root / "test-hevc.mp4"
ff = ["ffmpeg", "-v", "error", "-xerror", "-y"]


def run(*args):
    return subprocess.check_output(args)


for depth, size in [(8, (128, 96)), (10, (192, 108))]:
    w, h = size
    fmt = "yuv420p" if depth == 8 else "yuv420p10le"
    run(*ff, "-f", "lavfi", "-i", f"testsrc2=size={w}x{h}:rate=24:duration=1",
        "-c:v", "libx265", "-threads", "1", "-pix_fmt", fmt, "-tag:v", "hvc1",
        "-x265-params", "pools=none:frame-threads=1:log-level=error:keyint=12:open-gop=0",
        "-colorspace", "bt709", movie)
    info = dict(line.split("=") for line in run(app, "info", movie).decode().splitlines())
    assert info["codec"] == "hevc" and info["decoder_ready"] == "1"
    assert int(info["bit_depth"]) == depth and int(info["frames"]) == 24
    reference = run(*ff, "-i", movie, "-pix_fmt", fmt, "-f", "rawvideo", "-")
    actual = run(app, "yuv", movie)
    stride = w*h*3//2 if depth == 8 else w*h*3
    assert len(actual) == stride*24 and actual == reference
    for i in (0, 7, 12, 19, 23):
        assert run(app, "yuv", movie, str(i)) == reference[i*stride:(i+1)*stride]
    rgba = run(app, "decode", movie, "7")
    assert len(rgba) == w*h*4 and rgba[3::4] == b"\xff"*(w*h)
    # Check that the packed 10-bit and byte planes use the same BT.709 conversion.
    frame = memoryview(reference)[7*stride:8*stride].cast("H" if depth == 10 else "B")
    shift = depth-8
    for y in range(0, h, 5):
        for x in range(0, w, 7):
            i = y*w+x
            j = w*h+(y//2)*(w//2)+x//2
            luma = 298*(frame[i]-(16 << shift))+(128 << shift)
            u, v = frame[j]-(128 << shift), frame[j+w*h//4]-(128 << shift)
            rgb = [luma+459*v, luma-55*u-136*v, luma+541*u]
            assert rgba[4*i:4*i+3] == bytes(max(0, min(255, c >> depth)) for c in rgb)
    print(f"HEVC {depth}-bit frames and seeks passed")

# Open GOPs can mark a non-IDR I picture as a sync sample. Pictures
# displayed before that sample can follow it on disk and need older refs.
for encoder in ("libx264", "libx265"):
    params = "open-gop=1:keyint=12:scenecut=0:bframes=4:b-adapt=0"
    if encoder == "libx265":
        params += ":pools=none:frame-threads=1:log-level=error"
    run(*ff, "-f", "lavfi", "-i", "testsrc2=size=128x96:rate=24:duration=2",
        "-c:v", encoder, "-threads", "1", "-pix_fmt", "yuv420p",
        f"-{encoder[-4:]}-params", params, movie)
    reference = run(*ff, "-i", movie, "-f", "rawvideo", "-")
    stride = 128*96*3//2
    for i in (11, 12, 13, 25, 47):
        assert run(app, "yuv", movie, str(i)) == reference[i*stride:(i+1)*stride]
print("AVC and HEVC open-GOP seeking passed")
