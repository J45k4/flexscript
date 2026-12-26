"""Compare fragmented track indexes, decoded pictures and PCM with FFmpeg."""
from array import array
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

root = Path(sys.argv[1])
check, app = root / "fragments_read", root / "flexvideo"
movie = root / "fragment-test.mp4"
ff = ["ffmpeg", "-v", "error", "-xerror", "-y"]


def run(*args):
    return subprocess.check_output(args, timeout=30)


def index(path, kind):
    raw = run(check, path, kind)
    count, scale, duration = struct.unpack_from("<3q", raw)
    rows = []
    at = 24
    for _ in range(count):
        size, dts, pts, delta, key = struct.unpack_from("<5q", raw, at)
        at += 40
        rows.append((dts, pts, delta, key, raw[at:at+size]))
        at += size
    assert at == len(raw) and sum(row[2] for row in rows) == duration
    return scale, rows


def compare(path, kind):
    scale, rows = index(path, kind)
    probe = json.loads(run("ffprobe", "-v", "error", "-select_streams", kind[0] + ":0",
                           "-show_streams", "-show_packets", "-of", "json", path))
    packets = probe["packets"]
    data = path.read_bytes()
    assert len(rows) == len(packets) and probe["streams"][0]["time_base"] == f"1/{scale}"
    # ffprobe applies edits and may shift all signed composition timestamps.
    # Native values are the original tfdt and trun times before either shift.
    d_shift = packets[0]["dts"] - rows[0][0]
    p_shift = packets[0]["pts"] - rows[0][1]
    for row, packet in zip(rows, packets):
        dts, pts, delta, key, payload = row
        assert (dts + d_shift, pts + p_shift, delta) == (
            packet["dts"], packet["pts"], packet["duration"])
        assert key == ("K" in packet["flags"])
        pos = int(packet["pos"])
        assert payload == data[pos:pos+int(packet["size"])]
    return scale, rows, d_shift


def pictures(path, depth):
    rate, rows, _ = compare(path, "video")
    assert len(rows) == 24 and rows[0][0] == 0 and sum(row[2] for row in rows) == rate
    assert any(a[1] > b[1] for a, b in zip(rows, rows[1:]))
    fmt = "yuv420p10le" if depth == 10 else "yuv420p"
    expected = run(*ff, "-i", path, "-map", "0:v", "-fps_mode", "passthrough",
                   "-pix_fmt", fmt, "-f", "rawvideo", "-")
    stride = 128*96*3 if depth == 10 else 128*96*3//2
    assert len(expected) == 24*stride and run(app, "yuv", path) == expected
    for frame in (0, 7, 11, 12, 17, 23):
        assert run(app, "yuv", path, str(frame)) == expected[frame*stride:(frame+1)*stride]


def sound(path):
    rate, rows, shift = compare(path, "audio")
    # Positive packet duration in excess of one AAC block aligns a delayed
    # video start. It does not create any more samples in that block.
    samples = sum(min(1024, r[2]) for r in rows) + shift
    info = dict(line.split("=") for line in run(app, "info", path).decode().splitlines())
    assert int(info["audio_rate"]) == rate and int(info["audio_samples"]) == samples
    channels = int(info["audio_channels"])
    pcm = array("h", run(app, "pcm", path))
    ref = array("h", run(*ff, "-i", path, "-map", "0:a", "-f", "s16le", "-"))
    assert len(ref) >= len(pcm) == samples*channels
    power = sum(v*v for v in ref[:len(pcm)])
    noise = sum((x-y)**2 for x, y in zip(pcm, ref))
    assert power > 10**9 * noise  # >90 dB
    for start in (7, 1024, samples-1, samples):
        assert run(app, "pcm", path, str(start)) == pcm[start*channels:].tobytes()


def encode(flags, depth=8, audio=True, extra=()):
    args = [*ff]
    if depth:
        args += ["-f", "lavfi", "-i", "testsrc2=size=128x96:rate=24:duration=1"]
    if audio:
        expr = "0.19*sin(2*PI*440*t)|0.13*sin(2*PI*660*t)"
        args += ["-f", "lavfi", "-i", f"aevalsrc={expr}:s=48000:d=1", "-c:a", "aac", "-b:a", "128k"]
    if depth == 8:
        args += ["-c:v", "libx264", "-threads", "1", "-g", "12", "-sc_threshold", "0"]
    elif depth == 10:
        args += ["-c:v", "libx265", "-threads", "1", "-pix_fmt", "yuv420p10le", "-tag:v", "hvc1",
                 "-x265-params", "pools=none:frame-threads=1:log-level=error:keyint=12:open-gop=0"]
    if flags == "segments":
        # A DASH representation has one initialization segment and separate
        # media files. Join them in decode order as a seekable input.
        with tempfile.TemporaryDirectory(dir=root) as folder:
            dest = Path(folder)
            run(*args, "-f", "dash", "-seg_duration", "0.5", dest / "manifest.mpd")
            for track in (0, 1):
                chunks = sorted(dest.glob(f"chunk-stream{track}-*.m4s"))
                assert len(chunks) >= 2
                init = dest / f"init-stream{track}.m4s"
                movie.write_bytes(b"".join(part.read_bytes() for part in [init, *chunks]))
                if track == 0:
                    pictures(movie, depth)
                else:
                    sound(movie)
        return
    run(*args, "-movflags", "+" + flags, *extra, movie)
    assert movie.read_bytes().count(b"moof") >= 2
    if depth:
        pictures(movie, depth)
    if audio:
        sound(movie)


encode("dash")
encode("segments")
encode("empty_moov+frag_keyframe")  # explicit tfhd base
encode("empty_moov+frag_keyframe+omit_tfhd_offset")  # implicit second-track base
encode("empty_moov+frag_keyframe+default_base_moof", extra=("-frag_interleave", "2"))
encode("dash+delay_moov")  # zero-span v0 priming edit
encode("empty_moov+default_base_moof+frag_keyframe+negative_cts_offsets+separate_moof", depth=10)
assert any(pts < dts for dts, pts, *_ in index(movie, "video")[1])
encode("empty_moov+default_base_moof+frag_every_frame", audio=False)
encode("empty_moov+default_base_moof", depth=0, extra=("-frag_duration", "100000"))
print("Fragmented AVC, HEVC Main 10, AAC, interleaved runs, packets and seeking passed")


# Use the known, independently assembled native fixture for structural checks.
native = root / "fragment-structure.mp4"
run(check, native)
compare(native, "video")
compare(native, "audio")
good = native.read_bytes()


def box(tag, number=0):
    at = -1
    for _ in range(number+1):
        at = good.index(tag.encode(), at+1)
    return at - 4


def changed(at, value, fmt="I"):
    data = bytearray(good)
    struct.pack_into(">" + fmt, data, at, value)
    return data


def reject(data, kind="video"):
    movie.write_bytes(data)
    bad = subprocess.run([check, movie, kind], capture_output=True, timeout=5)
    assert bad.returncode == 1 and b"open fragments" in bad.stderr, (bad.returncode, bad.stderr)


moof, tail = box("moof"), box("moof", 1)
run1, run2 = box("trun"), box("trun", 1)
# The same offset is unsigned in v0 and sign-extended in v1.
for flags, cts in [(0xa01, 2**31), (0x01000a01, -(2**31))]:
    data = changed(run2+8, flags)
    struct.pack_into(">I", data, run2+24, 2**31)
    movie.write_bytes(data)
    dts, pts, *_ = index(movie, "video")[1][1]
    assert pts - dts == cts

# Address the final audio run backwards from the end of the mdat. The
# former durations become a signed data offset and first-sample flags.
data = changed(box("tfhd", 3)+16, len(good), "Q")
struct.pack_into(">IIiI", data, box("trun", 5)+8, 5, 2, -12, 0x02000000)
movie.write_bytes(data)
assert [row[4] for row in index(movie, "audio")[1]] == [good[-6:]]*4

for at, value in [
    (box("mvex")+4, 0), (box("trex")+12, 7), (box("trex", 1)+16, 2),
    (box("trex", 1)+20, 0), (box("trex", 1)+24, 0),
    (box("tkhd")+28, 21), (box("stsz")+16, 1), (box("stco")+12, 1),
    (box("stsc")+12, 1), (box("stts")+12, 1), (box("mfhd")+8, 1),
    (box("tfhd")+8, 0x20001), (box("tfhd")+8, 0x20008), (box("tfhd")+12, 100),
    (box("tfhd", 1)+12, 7), (box("tfdt")+4, 0), (box("tfdt")+8, 0x02000000),
    (box("tfdt", 2)+16, 4999), (run1+8, 0x405), (run1+8, 0x02000005),
    (run1+12, 0xffffffff), (run1+16, 0xffffffff), (run1+16, box("mdat")-moof+8),
    (run1+20, 0xf0000000),
    (run1+16, box("mdat", 1)-moof+8), (run2+16, box("mdat")-moof+16),
    (run2+20, 0), (run2+20, 67108865), (run2+20, 1024), (run2, 12),
    (tail, 7), (box("mdat", 1), 0x7fffffff),
]:
    reject(changed(at, value))
for value in (2**63-1, 2**63, 2**64-1):
    reject(changed(box("tfdt")+12, value, "Q"))
reject(changed(box("mdat")+8, 15, "Q"))
reject(changed(box("tfhd", 1)+16, 2**64-1, "Q"), "audio")
reject(changed(box("tfhd", 1)+24, 2), "audio")
reject(changed(box("trun", 5)+20, 1025), "audio")
reject(changed(box("elst")+24, 2**64-1, "Q"), "audio")
reject(changed(box("elst")+32, 0), "audio")
reject(good[:moof])
reject(good[moof:])
reject(good[:moof] + good[box("mdat"):])
reject(good[:tail] + good[moof:])
reject(good[:box("mdat", 1)])
reject(good[:-1], "audio")
print("Fragment metadata, overflow, data range and truncated-input rejection passed")
