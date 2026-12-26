"""Cross-check native timed export, replay and streaming through the CLI."""
import array
import json
import random
import struct
import subprocess as sp
import sys
from pathlib import Path


root = Path(sys.argv[1])
app = root / "flexvideo"
standalone = root / "flexvideo-static"
movie = root / "timed.mp4"
clip = root / "tail.mp4"
wav = root / "sync.wav"


def run(*args, data=None):
    return sp.check_output(list(map(str, args)), input=data, timeout=90)


def failure(*args, data=b"", timeout=10):
    r = sp.run(list(map(str, args)), input=data, capture_output=True, timeout=timeout)
    assert r.returncode == 1, (args, r.returncode, r.stderr)


def chunk(tag, payload):
    return tag + struct.pack("<I", len(payload)) + payload + bytes(len(payload) % 2)


def wave(bits, channels, hz, frames, extended=False, extension=b""):
    stride = bits*channels//8
    fmt = struct.pack("<HHIIHH", 65534 if extended else 1, channels, hz, hz*stride, stride, bits)
    if extended:
        guid = bytes.fromhex("0100000000001000800000aa00389b71")
        fmt += struct.pack("<HHI", 22, bits, 3 if channels == 2 else 4) + guid
    samples = bytearray()
    for i in range(frames):
        for lane in range(channels):
            value = (i*(1+lane*2) % 191)-95
            if bits == 8:
                samples.append(value+128)
            else:
                samples.extend((value << (bits-8)).to_bytes(bits//8, "little", signed=True))
    return chunk(b"RIFF", b"WAVE" + chunk(b"JUNK", b"odd") + chunk(b"fmt ", fmt+extension)
                 + chunk(b"data", samples))


def probe(path):
    return json.loads(run("ffprobe", "-v", "error", "-show_entries",
                          "stream=codec_name,profile,level,time_base,channels,start_time,duration_ts:"
                          "packet=stream_index,pts,dts,size,duration,flags", "-of", "json", path))


def external(path, kind):
    args = ("-map", "0:a", "-f", "s16le") if kind == "pcm" else (
        "-map", "0:v", "-fps_mode", "passthrough", "-pix_fmt", "yuv420p", "-f", "rawvideo")
    return run("ffmpeg", "-v", "error", "-xerror", "-threads", 1, "-i", path, *args, "-")


def compare_pcm(path, samples, channels, fragmented=False):
    pcm = run(app, "pcm", path)
    assert len(pcm) == samples*channels*2
    oracle = external(path, "pcm")
    # FFmpeg can emit the entire final transform block for fMP4. The last
    # packet's PTS + duration, checked below, defines the valid sample count.
    if fragmented:
        assert len(pcm) <= len(oracle) < len(pcm)+channels*2048
        oracle = oracle[:len(pcm)]
    assert len(oracle) == len(pcm)
    assert max(abs(a-b) for a, b in zip(array.array("h", pcm), array.array("h", oracle))) <= 1
    return pcm


def samples_at(i):
    return (i*1001*44100+12000)//24000


w, h, count, gop = 194, 110, 79, 17
size = w*h*3//2
source = run("ffmpeg", "-v", "error", "-f", "lavfi", "-i", f"testsrc2=size={w}x{h}:rate=24000/1001",
             "-frames:v", count, "-threads", 1, "-f", "rawvideo", "-")
wav.write_bytes(wave(24, 2, 44100, samples_at(count)+1400, extended=True))
base = [app, "encode", "--width", w, "--height", h, "--fps", 24000, "--scale", 1001,
        "--keyint", gop, "--input", "yuv420p"]
# Check the freestanding Linux target directly. It needs neither a dynamic
# section nor an interpreter, including when encoding both tracks.
elf = standalone.read_bytes()
assert elf[:6] == b"\x7fELF\x02\x01"
offset, = struct.unpack_from("<Q", elf, 32)
stride, headers = struct.unpack_from("<HH", elf, 54)
assert all(struct.unpack_from("<I", elf, offset+i*stride)[0] not in (2, 3) for i in range(headers))
audio = ["--audio", wav, "--audio-bitrate", 192000]
for codec, profile in [("h264", "Constrained Baseline"), ("high", "High"), ("hevc", "Main")]:
    options = [*base, "--codec", codec]
    if codec == "high":
        options += ["--bframes", 4]
    for target in (150000, 360000):
        opts = [*options, "--bitrate", target, *audio, "--frames", count]
        run(*opts, "--output", movie, "--async", 3, "--replay", 30, "--replay-output", clip, data=source)
        report = probe(movie)
        v, a = report["streams"]
        assert v["profile"] == profile and v["time_base"] == "1/24000" and v["duration_ts"] == 1001*count
        assert a["codec_name"] == "aac" and a["channels"] == 2 and a["duration_ts"] == samples_at(count)
        assert v["start_time"] == a["start_time"] == "0.000000"
        packets = [p for p in report["packets"] if not p["stream_index"]]
        assert sorted(p["pts"] for p in packets) == [1001*i for i in range(count)]
        assert [p["dts"] for p in packets] == [1001*(i-(codec=="high")) for i in range(count)]
        assert [i for i, p in enumerate(packets) if "K" in p["flags"]] == list(range(0, count, gop))
        bps = sum(int(p["size"]) for p in packets)*8*24000/(1001*count)
        assert 0.88 <= bps/target <= 1.12, (codec, target, bps)
    good = movie.read_bytes()
    assert good.index(b"moov") < good.index(b"mdat")
    yuv = run(app, "yuv", movie)
    assert yuv == external(movie, "yuv") and len(yuv) == count*size
    pcm = compare_pcm(movie, samples_at(count), 2)
    # First IDR in the final 30 pictures starts at index 51. The audio cut
    # lands inside an AAC block. Include an overlap block for reconstruction.
    start = 3*gop
    assert yuv[start*size:] == run(app, "yuv", clip) == external(clip, "yuv")
    assert pcm[4*samples_at(start):] == compare_pcm(clip, samples_at(count)-samples_at(start), 2)
    saved = clip.read_bytes()
    run(*opts, "--replay", 30, "--replay-output", clip, data=source)
    assert clip.read_bytes() == saved
    run(*opts, "--output", movie, data=source)
    assert movie.read_bytes() == good, "queued export changed bytes"
    run(standalone, *opts[1:], "--output", movie, "--async", 2, data=source)
    assert movie.read_bytes() == good, "standalone CLI changed bytes"
    run(*options, "--bitrate", target, *audio, "--output", movie, data=source)
    trailer = movie.read_bytes()
    assert trailer.index(b"mdat") < trailer.index(b"moov")
    assert run(app, "yuv", movie) == yuv and run(app, "pcm", movie) == pcm
    # A 2-frame fragment cuts across B groups. Contents are the same in
    # fixed and unbounded mode, including the audio-only tail at close.
    for extra in ([], ["--frames", count]):
        stream = run(*options, "--bitrate", target, *audio, *extra, "--fragment", 2,
                     "--output", "-", "--async", 2, data=source)
        assert stream.count(b"moof") >= count//2
        movie.write_bytes(stream)
        assert run(app, "live", "yuv", data=stream) == run(app, "yuv", movie) == yuv
        assert run(app, "live", "pcm", data=stream) == run(app, "pcm", movie) == pcm
    assert run(app, "live", "decode", data=stream) == run(app, "decode", movie)
    assert external(movie, "yuv") == yuv
    assert compare_pcm(movie, samples_at(count), 2, True) == pcm
    packets = probe(movie)["packets"]
    sound = [p for p in packets if p["stream_index"]]
    assert sound[0]["pts"] == -1024 and sound[-1]["pts"]+sound[-1]["duration"] == samples_at(count)
    assert sorted(p["pts"] for p in packets if not p["stream_index"]) == [1001*i for i in range(count)]
    raw = root / ("elementary.hevc" if codec == "hevc" else "elementary.h264")
    run(*options, "--bitrate", target, "--output", raw, "--async", 1, data=source)
    assert external(raw, "yuv") == yuv
    # The truncated final picture is detected after encoding the rest of
    # the clip. Allow the same wall time as a successful full encode.
    failure(*options, "--bitrate", target, "--output", raw, "--async", 2,
            data=source[:-1], timeout=90)
    assert external(raw, "yuv") == yuv
    print(f"{profile} MP4, bitrate, AAC, fragmented pipe, replay and Annex B passed")

# All four integer WAV formats describe the same mono input. Check roundoff,
# odd chunk padding, silence on underrun and in-place narrowing of RGBA64LE.
rgba = bytes(range(256))*16*5
params = [app, "encode", "--width", 32, "--height", 32, "--fps", 25, "--frames", 5,
          "--codec", "high", "--output", movie, "--audio", wav]
selection = [*params[1:-2], "--encoder", "cpu"]
run(standalone, *selection, data=rgba)
selected = movie.read_bytes()
run(app, *selection, data=rgba)
assert movie.read_bytes() == selected
for tool, args in [(standalone, ["--encoder", "rdna"]), (app, ["--encoder", "absent"]),
                   (app, ["--encoder", "cpu", "--rdna", "missing"])]:
    failure(tool, *params[1:-2], *args, data=rgba)
    assert movie.read_bytes() == selected
for bits in (8, 16, 24, 32):
    wav.write_bytes(wave(bits, 1, 32000, 3001, extended=bits==32))
    run(*params, data=rgba)
    if bits == 8:
        good = movie.read_bytes()
        sound = compare_pcm(movie, 6400, 1)
        assert any(sound[:6002]) and not any(sound[-1024:])
    assert movie.read_bytes() == good
run(*params, "--input", "rgba64le", data=b"".join(bytes((v, v)) for v in rgba))
assert movie.read_bytes() == good
for bad in (b"", wav.read_bytes()[:-1], wave(16, 3, 48000, 48), wave(16, 1, 32000, 2, extension=b"x"),
            wave(16, 1, 32000, 2, extension=b"\x12\0"), wave(16, 1, 32000, 2, True)[:-8]):
    wav.write_bytes(bad)
    failure(*params, data=rgba)
    assert movie.read_bytes() == good
wav.write_bytes(wave(16, 1, 32000, 3001))
# The source file must survive aliases, including a snapshot taken after
# the encoder has drained and closed its input. Keep the primary usable.
alias = str(wav.parent) + "/./" + wav.name
wave_bytes = wav.read_bytes()
failure(*params, "--output", alias, data=rgba)
failure(*params, "--replay", 5, "--replay-output", alias, data=rgba)
assert wav.read_bytes() == wave_bytes and movie.read_bytes() == good
alias = str(movie.parent) + "/./" + movie.name
failure(*params, "--replay", 5, "--replay-output", alias, data=rgba)
assert movie.read_bytes() == good
for extra in (["--async", 65], ["--bitrate", 999], ["--bframes", 9], ["--rdna", "missing"],
              ["--audio-bitrate", 9999999], ["--replay", 2], ["--replay", 3, "--replay-output", movie],
              ["--output", wav], ["--output", raw], ["--connect", "localhost", "--port", 65536]):
    failure(*params, *extra, data=rgba)
    assert movie.read_bytes() == good
failure(*params, "--async", 4, data=rgba[:-1])
assert movie.read_bytes() == good and not list(root.glob("timed.mp4.part-*"))
# Failure to save an orphaned suffix must preserve the previous clip without
# aborting a complete primary export. Use a distinct QP to observe publication.
failure(*params, "--qp", 32, "--replay", 2, "--replay-output", clip, data=rgba)
assert clip.read_bytes() == saved and movie.read_bytes() != good and run(app, "yuv", movie)
print("Integer WAV, RGBA64LE, incomplete sources and atomic publication passed")

# Exercise all AudioSpecificConfig frequency indices through the mux too.
# The two highest rates cannot fit in mp4a's 16.16 sample-rate field.
# GOP 2 has no B pictures, so High should emit an unshifted timeline.
for hz in (96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350):
    samples = (7*1001*hz + 15000)//30000
    for channels in (1, 2):
        wav.write_bytes(wave(16, channels, hz, samples))
        opts = [standalone, "encode", "--codec", "high", "--width", 18, "--height", 18,
                "--fps", 30000, "--scale", 1001, "--frames", 7, "--keyint", 2, "--async", 3, "--audio", wav]
        blank = bytes(18*18*4*7)
        run(*opts, "--output", movie, data=blank)
        report = probe(movie)
        sound = report["streams"][1]
        assert sound["time_base"] == f"1/{hz}" and sound["channels"] == channels
        assert sound["duration_ts"] == samples
        video = [p for p in report["packets"] if p["stream_index"] == 0]
        assert [p["dts"] for p in video] == [1001*i for i in range(7)]
        pcm = compare_pcm(movie, samples, channels)
        stream = run(*opts, "--output", "-", "--fragment", 1, data=blank)
        assert run(standalone, "live", "pcm", data=stream) == pcm
print("Timed mono and stereo MP4 and live AAC passed at all 13 sample rates")

# A single dense IDR at the end of an otherwise flat movie needs a higher
# signalled rate when the replay consists only of that picture. Check both
# the container configuration and the independently parsed sequence headers.
pixels = 240 * 144 * 3 // 2
source = bytes(14 * pixels) + random.Random(1).randbytes(pixels)
for codec in ("h264", "high", "hevc"):
    run(standalone, "encode", "--codec", codec, "--qp", 6, "--input", "yuv420p",
        "--width", 240, "--height", 144, "--fps", 60, "--keyint", 7,
        "--output", movie, "--replay", 1, "--replay-output", clip, data=source)
    levels = []
    for file in (movie, clip):
        blob = file.read_bytes()
        offset = blob.index(b"hvcC") + 16 if codec == "hevc" else blob.index(b"avcC") + 7
        level = probe(file)["streams"][0]["level"]
        assert blob[offset] == level
        levels.append(level)
    assert levels[0] == (90 if codec == "hevc" else 30) and levels[1] > levels[0]
    assert external(clip, "yuv") == run(standalone, "yuv", movie, 14)
print("MP4 and short replay levels follow their own AVC and HEVC rates")
