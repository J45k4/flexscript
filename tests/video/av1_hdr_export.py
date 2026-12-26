"""Cross-codec container, colour and seek checks. FFmpeg is an oracle only."""
import json
import os
from pathlib import Path
import random
import struct
import subprocess as sp
import sys
import wave

root = Path(sys.argv[1])
tool = root / "flexvideo"
static = root / "flexvideo-static"


def run(*args, data=b""):
    return sp.check_output(list(map(str, args)), input=data, timeout=90, env={**os.environ, "SVT_LOG": "0"})


def reject(*args, data=b""):
    result = sp.run(list(map(str, args)), input=data, capture_output=True, timeout=15)
    assert result.returncode == 1, (args, result.returncode, result.stderr)


def pq(nits):
    x = (nits / 10000) ** (2610 / 16384)
    return ((3424 / 4096 + (2413 / 128) * x) / (1 + (2392 / 128) * x)) ** (2523 / 32)


def srgb(code):
    return code / 12.92 if code <= 0.04045 else ((code + 0.055) / 1.055) ** 2.4


def reference(pixel, mode, peak):
    if mode == 0:
        top = max(pixel) / 4096
        gain = 203
        if top > 1:
            t = top - 1
            gain = (203 + 797 * 203 * 15 * t / (797 * 15 + (203 * 15 - 797) * t)) / top
        r, g, b = [v * gain / 4096 for v in pixel]
    elif mode == 1:
        r, g, b = [v * peak / 65535 for v in pixel]
    else:
        r, g, b = [srgb(v / (255 if mode == 2 else 65535)) * 203 for v in pixel]
    red = pq(0.627404 * r + 0.329283 * g + 0.043313 * b)
    green = pq(0.069097 * r + 0.919540 * g + 0.011362 * b)
    blue = pq(0.016391 * r + 0.088013 * g + 0.895595 * b)
    y = 0.2627 * red + 0.6780 * green + 0.0593 * blue
    return (64 + 876 * y, 512 + 448 * (blue - y) / (1 - 0.0593),
            512 + 448 * (red - y) / (1 - 0.2627))


def check_conversion(mode, peak, name):
    rng = random.Random(127)
    hi = 255 if mode == 2 else 65535
    pixels = [(0, 0, 0), (hi, hi, hi), (hi, 0, 0), (0, hi, 0), (0, 0, hi),
              (1, 1, 1), (10, 5, 1), (hi // 2, 1, hi)]
    pixels += [(round(hi * (i / 255) ** 2),) * 3 for i in range(256)]
    pixels += [tuple(rng.randint(0, hi) for _ in range(3)) for _ in range(w * h - len(pixels))]
    raw = b"".join(struct.pack("<4B" if mode == 2 else "<4H", *rgb, rng.randint(0, hi))
                   for rgb in pixels)
    path = root / "transfer.rgba"
    path.write_bytes(raw)
    actual = run(root / "hdr10", w, h, mode, peak, path)
    yuv = [reference(pixel, mode, peak) for pixel in pixels]
    expected = [round(y[0]) for y in yuv]
    for plane in (1, 2):
        for row in range(0, h, 2):
            for col in range(0, w, 2):
                k = row * w + col
                expected.append(round(sum(yuv[k + j][plane] for j in (0, 1, w, w+1)) / 4))
    values = struct.unpack(f"<{len(expected)}H", actual)
    error = max(abs(a - b) for a, b in zip(values, expected))
    assert error <= 1, (mode, peak, error)
    if name:
        movie = root / "transfer.mp4"
        args = ["encode", "--width", w, "--height", h, "--codec", "hevc10", "--output", movie]
        flags = ["--peak-nits", peak] if mode == 1 else []
        run(static, *args, "--input", name, *flags, data=raw)
        first = movie.read_bytes()
        run(tool, *args, "--input", "yuv420p10le", data=actual)
        assert movie.read_bytes() == first
    return actual


def decode(path, fmt):
    return run("ffmpeg", "-v", "error", "-xerror", "-threads", 1, "-i", path, "-map", "0:v",
               "-fps_mode", "passthrough", "-pix_fmt", fmt, "-threads", 1, "-f", "rawvideo", "-")


def check_tags(path, hdr, count, audio=False, light=(1000, 400)):
    meta = json.loads(run("ffprobe", "-v", "error", "-of", "json", "-show_streams", path))
    s = meta["streams"][0]
    assert (s["width"], s["height"], s["color_range"]) == (w, h, "tv")
    assert s["profile"] == ("Main 10" if hdr else "Main")
    assert s["codec_tag_string"] == ("hvc1" if hdr else "av01")
    assert s["pix_fmt"] == ("yuv420p10le" if hdr else "yuv420p")
    color = (s["color_primaries"], s["color_transfer"], s["color_space"])
    assert color == (("bt2020", "smpte2084", "bt2020nc") if hdr else ("bt709",) * 3)
    assert s["time_base"] == "1/24000" and s["duration_ts"] == 1001 * count
    if audio:
        a = meta["streams"][1]
        assert a["codec_name"] == "aac" and a["channels"] == 2
        assert a["time_base"] == "1/48000" and a["duration_ts"] == count * 2002
    if hdr:
        frame = json.loads(run("ffprobe", "-v", "error", "-select_streams", "v",
                               "-read_intervals", "%+#1", "-show_frames", "-of", "json", path))["frames"][0]
        side = {x["side_data_type"]: x for x in frame["side_data_list"]}
        mastering = side["Mastering display metadata"]
        assert (mastering["max_luminance"], mastering["min_luminance"]) == ("10000000/10000", "50/10000")
        assert (mastering["white_point_x"], mastering["white_point_y"]) == ("15635/50000", "16450/50000")
        levels = side["Content light level metadata"]
        assert (levels["max_content"], levels["max_average"]) == light


def light_levels(decoded):
    """Reference ST 2084 EOTF on nearest-neighbour BT.2020 NCL maxRGB."""
    pixels = w * h
    peaks, means = [], []
    for frame in struct.iter_unpack(f"<{pixels*3//2}H", decoded):
        lights = []
        for i, y in enumerate(frame[:pixels]):
            c = pixels + (i // w // 2) * (w // 2) + (i % w // 2)
            y = (y - 64) / 876
            red = y + (frame[c + pixels//4] - 512) * (1 - 0.2627) / 448
            blue = y + (frame[c] - 512) * (1 - 0.0593) / 448
            green = (y - 0.2627 * red - 0.0593 * blue) / 0.6780
            p = min(1, max(0, red, green, blue)) ** (32 / 2523)
            linear = (max(0, p - 3424/4096) / (2413/128 - 2392/128 * p)) ** (16384/2610)
            lights.append(10000 * linear)
        peaks.append(max(lights))
        means.append(sum(lights) / pixels)
    return dict(max_cll=round(max(peaks)), max_fall=round(max(means)),
                max_cll_frame=peaks.index(max(peaks)), max_fall_frame=means.index(max(means)))


def packets(path):
    blob = path.read_bytes()
    entries = json.loads(run("ffprobe", "-v", "error", "-show_packets", "-of", "json", path))["packets"]
    for p in entries:
        start = int(p["pos"])
        data = blob[start:start+int(p["size"])]
        if p["stream_index"] == 0 and "K" in p["flags"]:
            assert data[4:6] == b"\x4e\x01"
            data = data[4 + int.from_bytes(data[:4], "big"):]
        yield p["stream_index"], p["pts"], p["dts"], p["duration"], "K" in p["flags"], data


def check_master(path, decoded, audio):
    out = root / "mastered.mp4"
    expected = light_levels(decoded)
    result = run(static, "master", path)
    assert result == run(tool, "master", path, out)
    measured = {k: int(v) for k, v in (line.split("=") for line in result.decode().splitlines())}
    assert measured == expected, (measured, expected)
    check_tags(out, True, len(decoded) // (3*w*h), audio, (measured["max_cll"], measured["max_fall"]))
    assert list(packets(out)) == list(packets(path))
    assert run(tool, "yuv", out) == decoded == decode(out, "yuv420p10le")
    if audio:
        assert run(static, "pcm", out) == run(static, "pcm", path)
    return out


w, h = 98, 66
for mode, peak, name in [(0, 0, "scene-rgba64le"), (1, 1000, "linear-rgba64le"), (1, 317, "linear-rgba64le"),
                         (2, 0, "rgba"), (3, 0, "rgba64le")]:
    check_conversion(mode, peak, name)

count = 12
audio = root / "avhdr.wav"
with wave.open(str(audio), "wb") as stream:
    stream.setparams((2, 2, 48000, 0, "NONE", "not compressed"))
    stream.writeframes(b"".join(struct.pack("<hh", (i % 383 - 191) * 71, (i % 187 - 93) * 64)
                               for i in range(count * 2002)))

base = ["encode", "--width", w, "--height", h, "--fps", 24000, "--scale", 1001, "--keyint", 4]
for codec, fmt in (("av1", "yuv420p"), ("hevc10", "yuv420p10le")):
    hdr = codec == "hevc10"
    size = w * h * 3 // (1 if hdr else 2)
    src = run("ffmpeg", "-v", "error", "-f", "lavfi", "-i", f"testsrc2=s={w}x{h}:r=24000/1001",
              "-frames:v", count, "-pix_fmt", fmt, "-threads", 1, "-f", "rawvideo", "-")
    common = [*base, "--input", fmt, "--codec", codec, "--bitrate", 180000, "--frames", count]
    movie = root / f"{codec}-full.mp4"
    tail = root / f"{codec}-tail.mp4"
    frag = root / f"{codec}-frag.mp4"
    run(static, *common, "--audio", audio, "--output", movie, data=src)
    check_tags(movie, hdr, count, True)
    decoded = decode(movie, fmt)
    assert len(decoded) == size * count and run(tool, "yuv", movie) == decoded
    assert len(run(tool, "pcm", movie)) == count * 2002 * 4
    info = dict(line.split("=") for line in run(static, "info", movie).decode().splitlines())
    assert info["bit_depth"] == ("10" if hdr else "8") and ("hdr10" in info) == hdr
    assert info["codec"] == ("hevc" if hdr else "av1") and info["decoder_ready"] == "1"
    for i in (0, 3, 4, 9, 11):
        assert run(static, "yuv", movie, i) == decoded[i*size:(i+1)*size]
    run(tool, *common, "--audio", audio, "--async", 2, "--fragment", 3, "--output", frag,
        "--replay", 8, "--replay-output", tail, data=src)
    check_tags(tail, hdr, 8, True)
    assert run(static, "yuv", tail) == decoded[-8*size:] == decode(tail, fmt)
    assert run(static, "yuv", frag) == decoded == decode(frag, fmt)
    assert run(static, "live", "yuv", data=frag.read_bytes()) == decoded
    assert run(static, "live", "pcm", data=frag.read_bytes()) == run(static, "pcm", movie)
    live = run(static, *common, "--async", 1, "--fragment", 3, "--output", "-", data=src)
    assert run(tool, "live", "decode", data=live) == run(static, "decode", movie)
    assert run(tool, "live", "yuv", data=live) == decoded
    original = movie.read_bytes()
    reject(static, *common, "--output", movie, "--async", 2, data=src[:-1])
    reject(static, *common, "--output", movie, "--input", "yuv420p" if hdr else "yuv420p10le", data=src)
    reject(tool, *common, "--output", movie, "--encoder", "rdna", "--kernels", root, data=src)
    assert movie.read_bytes() == original
    if hdr:
        check_master(movie, decoded, True)
        check_master(frag, decoded, True)
        dark = root / "dark.mp4"
        run(tool, *base, "--input", "linear-rgba64le", "--codec", codec, "--output", dark,
            data=bytes(w*h*8*2))
        out = check_master(dark, decode(dark, fmt), False)
        prior = out.read_bytes()
        reject(tool, "master", movie, movie)
        alias = root / "alias.mp4"
        alias.unlink(missing_ok=True)
        alias.hardlink_to(movie)
        reject(static, "master", movie, alias)
        # A broken metadata message at the final IDR must abort publication
        # after several successful writes, preserving the previous master.
        bad = root / "bad-hdr.mp4"
        data = bytearray(original)
        data[data.rindex(b"\x4e\x01\x89\x18") + 2] ^= 1
        bad.write_bytes(data)
        reject(tool, "master", bad, out)
        bad.write_bytes(original[:-1])
        reject(tool, "master", bad, out)
        assert prior == out.read_bytes() and alias.read_bytes() == original
        raw = root / "hdr10.hevc"
        run(static, *common, "--output", raw, data=src)
        assert decode(raw, fmt) == decoded
        reject(static, *common, "--output", movie, data=b"\xff\xff" + src[2:])
        assert movie.read_bytes() == original
        continue

    reject(tool, "master", movie)
    # av1C may omit the configOBUs when sync samples carry the sequence.
    # Replace them by a free box, retaining every sample offset.
    short = root / "in-band.mp4"
    data = bytearray(original)
    at = data.index(b"av1C") - 4
    old, = struct.unpack_from(">I", data, at)
    assert old >= 20
    struct.pack_into(">I", data, at, 12)
    struct.pack_into(">I4s", data, at + 12, old - 12, b"free")
    short.write_bytes(data)
    assert run(static, "yuv", short) == decoded
    assert run(tool, "yuv", short, 9) == decoded[9*size:10*size]
    data[at + 9] ^= 1  # av1C level contradicts the in-band sequence.
    short.write_bytes(data)
    reject(tool, "yuv", short)

    ivf = root / "roundtrip.ivf"
    run(static, *base, "--input", fmt, "--qp", 0, "--async", 3, "--output", ivf, data=src)
    blob = ivf.read_bytes()
    assert struct.unpack_from("<4sHH4sHHIIII", blob) == (b"DKIF", 0, 32, b"AV01", w, h, 24000, 1001, count, 0)
    assert run(static, "yuv", ivf) == src == decode(ivf, fmt)
    assert run(tool, "yuv", ivf, 10) == src[10*size:11*size]
    other = root / "other.ivf"
    run("ffmpeg", "-v", "error", "-i", movie, "-map", "0:v", "-c", "copy", "-y", other)
    assert run(tool, "yuv", other) == decoded
    assert run(tool, "yuv", other, 9) == decoded[9*size:10*size]
    assert b"duration_ticks=12012\n" in run(tool, "info", other)
    # The reader builds its own seek table and rejects malformed boundaries.
    second = 44 + struct.unpack_from("<I", blob, 32)[0]
    for pos, value in ((4, 1), (8, 0), (12, 0), (16, 0), (20, 0), (24, count+1),
                       (32, 0xffffffff), (36, 1), (second+4, 0), (second+4, 2), (second+4, 0xffffffff)):
        damaged = bytearray(blob)
        struct.pack_into("<I", damaged, pos, value)
        other.write_bytes(damaged)
        reject(tool, "info", other)
    other.write_bytes(blob[:-1])
    reject(tool, "info", other)
    for extra in (["--codec", "hevc"], ["--audio", audio], ["--fragment", 1],
                  ["--replay", 4, "--replay-output", tail]):
        reject(static, *base, "--output", ivf, *extra, data=src)
    assert ivf.read_bytes() == blob

# Normal lookahead can emit hidden pictures and show_existing_frame
# packets. Error resilience adds frame IDs. Each temporal unit still
# advances the display clock once, including after random access.
encoders = run("ffmpeg", "-hide_banner", "-encoders").decode().split()
if "libaom-av1" in encoders:
    source = root / "av1-temporal.mp4"
    for settings in ([], ["-error-resilience", "default"]):
        run("ffmpeg", "-v", "error", "-f", "lavfi", "-i", "testsrc2=s=192x130:r=24000/1001",
            "-frames:v", 32, "-g", 16, "-c:v", "libaom-av1", "-cpu-used", 6, "-threads", 2,
            "-crf", 30, *settings, "-y", source)
        plain = decode(source, "yuv420p")
        size = 192 * 130 * 3 // 2
        assert len(plain) == size * 32
        fragments = ["-movflags", "+default_base_moof+empty_moov+frag_keyframe"]
        for target, flags in [(source, []), (root / "av1-temporal.ivf", []),
                              (root / "av1-temporal-frag.mp4", fragments)]:
            if source != target:
                run("ffmpeg", "-v", "error", "-i", source, "-c", "copy", *flags, "-y", target)
            assert run(static, "yuv", target) == plain
            for i in (3, 19, 1, 31, 16, 22):
                assert run(tool, "yuv", target, i) == plain[i*size:(i+1)*size]

# rav1e uses per-segment quantizers. Some SVT encodes finalize enabled
# sequence tools at the first keyframe, after producing their av1C.
for encoder, settings in [("librav1e", ["-speed", 6, "-qp", 82]),
                          ("libsvtav1", ["-preset", 8, "-svtav1-params", "lp=3:pin=0"])]:
    if encoder not in encoders:
        continue
    for pattern in ("testsrc2", "smptebars"):
        external = root / f"{encoder}-{pattern}.mp4"
        run("ffmpeg", "-v", "error", "-f", "lavfi", "-i", f"{pattern}=s=192x128:r=24",
            "-frames:v", 24, "-g", 16, "-c:v", encoder, *settings, "-threads", 3, "-y", external)
        reference = decode(external, "yuv420p")
        assert run(static, "yuv", external) == reference
        assert run(tool, "yuv", external, 23) == reference[-192*128*3//2:]

print("AV1 and HDR10 colour, tracks, streaming, replay, seek and malformed input checks passed")
