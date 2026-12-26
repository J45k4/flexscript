"""Decode-order interoperability for the binary built from tests/video/avc.flex.

Run python3 tests/video/avc.py path/to/avc [extra.mp4 ...] to also verify
local 8-bit 4:2:0 AVC movies. FFmpeg and ffprobe are test oracles only.
"""

import json
import subprocess
import sys
import tempfile
from pathlib import Path


def compare(app, movie):
    metadata = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
        "packet=pts:stream=width,height,pix_fmt", "-of", "json", movie,
    ]))
    stream = metadata["streams"][0]
    assert stream["pix_fmt"] == "yuv420p"
    w, h = stream["width"], stream["height"]
    stride = w*h*3//2
    pts = [packet["pts"] for packet in metadata["packets"]]
    order = sorted(range(len(pts)), key=pts.__getitem__)
    # Compare one picture per packet while keeping only the small set of
    # native B-frame dependencies still waiting for their display position.
    reference = ["ffmpeg", "-v", "error", "-xerror", "-i", movie, "-map", "0:v:0",
                 "-fps_mode", "passthrough", "-pix_fmt", "yuv420p", "-f", "rawvideo", "-"]
    with subprocess.Popen([app, movie], stdout=subprocess.PIPE, env={"PATH": ""}) as native, \
         subprocess.Popen(reference, stdout=subprocess.PIPE) as oracle:
        held = {}
        next_sample = 0
        for sample in order:
            while next_sample <= sample:
                frame = native.stdout.read(stride)
                assert len(frame) == stride, (movie, "missing sample", next_sample)
                held[next_sample] = frame
                next_sample += 1
            got, want = held.pop(sample), oracle.stdout.read(stride)
            assert len(want) == stride, (movie, "reference picture", sample)
            if got != want:
                pos = next(i for i, (a, b) in enumerate(zip(got, want)) if a != b)
                raise AssertionError((movie, "packet", sample, "byte", pos, got[pos], want[pos]))
        assert not held and not native.stdout.read(1) and not oracle.stdout.read(1)
        assert native.wait() == oracle.wait() == 0
    print(f"{movie.name} passed {len(order)} decode-order pictures at {w}x{h}")


def main():
    app = Path(sys.argv[1]).resolve()
    # Cover wrap-around, list reordering and 8x8 transforms with both
    # entropy modes. Slice boundaries deliberately fall inside MB rows.
    cases = {
        "high": "ref=5:direct=spatial",
        "temporal": "direct=temporal:ref=6:bframes=4:cabac-idc=1",
        "slices": "slice-max-mbs=13:cabac-idc=2:repeat-headers=1:keyint=20",
        "cavlc": "cabac=0:direct=temporal:slices=3:cqm=jvt",
        "scaling": "cqm4=" + ",".join(str(8+i) for i in range(16)),
    }
    with tempfile.TemporaryDirectory(dir=app.parent) as tmp:
        for name, options in cases.items():
            movie = Path(tmp) / (name + ".mp4")
            subprocess.run([
                "ffmpeg", "-v", "error", "-f", "lavfi", "-i",
                "testsrc2=size=254x146:rate=24:duration=2", "-vf", "fade=in:0:14",
                "-c:v", "libx264", "-threads", "1", "-profile:v", "high",
                "-x264-params", options, movie,
            ], check=True)
            compare(app, movie)
    for path in sys.argv[2:]:
        compare(app, Path(path))


if __name__ == "__main__":
    main()
