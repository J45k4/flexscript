"""AAC-LC in audio-only and interleaved MP4 files, including edit trimming."""
from array import array
from pathlib import Path
import math
import struct
import subprocess
import sys

root = Path(sys.argv[1])
app = root / "flexvideo"
ff = ["ffmpeg", "-v", "error", "-xerror", "-y"]


def run(*args):
    return subprocess.check_output(args)


def reject(*args):
    result = subprocess.run(args, capture_output=True, timeout=5)
    assert result.returncode > 0, (args, result.returncode)


for channels, rate in [(1, 44100), (2, 48000)]:
    path = root / ("mono.m4a" if channels == 1 else "stereo.mp4")
    # Independent test tones expose swapped or accidentally duplicated channels.
    expr = "0.19*sin(2*PI*440*t)"
    if channels == 2:
        expr += "|0.13*sin(2*PI*660*t)"
    args = [*ff, "-f", "lavfi", "-i", f"aevalsrc={expr}:s={rate}:d=1"]
    if channels == 2:
        args += ["-f", "lavfi", "-i", "testsrc2=size=64x48:rate=24:duration=1",
                 "-c:v", "libx264", "-threads", "1", "-profile:v", "baseline"]
    run(*args, "-c:a", "aac", "-b:a", "128k", "-movflags", "+faststart", path)
    info = dict(line.split("=") for line in run(app, "info", path).decode().splitlines())
    assert info["audio_codec"] == "aac"
    assert int(info["audio_rate"]) == rate and int(info["audio_channels"]) == channels
    assert int(info["audio_samples"]) == rate
    pcm = array("h", run(app, "pcm", path))
    assert len(pcm) == rate*channels
    for sample in (7, 1024, rate-1, rate):
        assert run(app, "pcm", path, str(sample)) == pcm[sample*channels:].tobytes()
    reject(app, "pcm", path, str(rate+1))
    ref = array("h", run(*ff, "-i", path, "-map", "0:a", "-f", "s16le", "-"))
    assert len(ref) >= len(pcm)
    power = sum(v*v for v in ref[:len(pcm)])
    noise = sum((x-y)**2 for x, y in zip(pcm, ref))
    snr = 10*math.log10(power/max(1, noise))
    print(f"AAC-LC {rate} Hz, {channels} channel(s), {snr:.1f} dB")
    assert snr > 90
    good = path.read_bytes()
    for tag, offset, value in [(b"esds", 9, 255), (b"esds", 8, 0), (b"mp4a", -4, 32)]:
        data = bytearray(good)
        pos = data.index(tag, data.index(b"moov"))+offset
        if offset < 0:
            struct.pack_into(">I", data, pos, value)
        else:
            data[pos] = value
        path.write_bytes(data)
        reject(app, "pcm", path)
        if channels == 2:
            assert len(run(app, "decode", path, "0")) == 64*48*4
    path.write_bytes(good)
