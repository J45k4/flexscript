"""Cross-check native AV1 decoding. External tools are test-only."""
import json
import random
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1]).resolve()
packets = root / "av1-decoder-input.bin"
rng = random.Random(261226)


def run(*args, data=None):
    return subprocess.run(args, input=data, stdout=subprocess.PIPE, check=True).stdout


available = run("ffmpeg", "-hide_banner", "-decoders").decode()
oracles = [name for name in ("libdav1d", "libaom-av1") if f" {name} " in available]
assert oracles, "FFmpeg needs an independent AV1 software decoder"


def unpack(raw):
    parts = []
    while raw:
        assert len(raw) >= 4
        n = int.from_bytes(raw[:4], "big")
        assert 0 < n <= len(raw) - 4
        parts.append(raw[4:4+n])
        raw = raw[4+n:]
    return parts


def decode(w, h, parts):
    packets.write_bytes(b"".join(len(p).to_bytes(4, "big") + p for p in parts))
    return run(root / "av1_decode", str(w), str(h), packets)


def check_reference(samples, expected):
    stream = b"".join(b"\x12\0" + p for p in samples)
    for decoder in oracles:
        actual = run("ffmpeg", "-v", "error", "-xerror", "-err_detect", "explode",
                     "-threads", "1", "-f", "obu", "-c:v", decoder, "-i", "-",
                     "-threads", "1", "-pix_fmt", "yuv420p", "-f", "rawvideo", "-", data=stream)
        assert actual == expected, decoder


def check(w, h, qp, interval, data):
    size = 3*w*h//2
    count, remainder = divmod(len(data), size)
    assert count and not remainder
    recon = run(root / "av1_encode", str(w), str(h), str(qp), str(interval),
                str(count), "0", packets, data=data)
    config, *samples = unpack(packets.read_bytes())
    assert len(samples) == count and len(recon) == size*count
    native = decode(w, h, [config, *samples])
    assert native == recon, (w, h, qp, interval)
    check_reference(samples, native)
    if qp == 0:
        assert native == data
    # Seek directly to a later key with a fresh decoder and exercise
    # temporal delimiters, absent from the MP4 samples.
    if count > interval:
        tail = [b"\x12\0" + p for p in samples[interval:]]
        assert decode(w, h, [config, *tail]) == native[interval*size:]
    return config, samples, native


def use_previous_translation(sample):
    # This fixture has a 13-byte uncompressed header. Select LAST as the
    # primary reference, then code two zero deltas from its (0, +4) pan.
    # Both forms finish at the same byte boundary. The primary snapshot
    # has the same default CDFs because this encoder disables frame updates.
    assert sample[0] == 0x32
    start = 1
    while sample[start] & 128:
        start += 1
    start += 1
    bits = "".join(f"{v:08b}" for v in sample[start:start+13])
    assert bits[7:10] == "111" and bits[81:] == "1010000111000000" + "0"*7
    bits = bits[:7] + "000" + bits[10:84] + "0"*20
    return sample[:start] + int(bits, 2).to_bytes(13, "big") + sample[start+13:]


def warped_pan(sample, model, predict):
    # Keep the first pan's tile payload. Rewrite the LAST global model
    # at bit 81, then use zero deltas from that model in a second frame.
    # The preceding bit is reduced_tx_set, included in each suffix.
    assert sample[0] == 0x32 and sample[1] >= 128 > sample[2]
    assert sample[13:16] == bytes.fromhex("d0e000")
    header = bytearray(sample[3:13])
    if predict:
        header[0] &= 0xfe
        header[1] &= 0x3f  # primary_ref_frame = LAST
    body = header + bytes.fromhex(model) + sample[16:]
    assert 128 <= len(body) < 16384
    return bytes([0x32, 128 | (len(body) & 127), len(body) >> 7]) + body


def check_libaom(w, h, count, speed, rate, *options):
    # Use the MP4 packet boundaries verbatim, including any hidden frames.
    movie = root / "av1-decoder-libaom.mp4"
    cpu = [] if speed is None else ["-cpu-used", str(speed)]
    run("ffmpeg", "-v", "error", "-f", "lavfi", "-i", f"testsrc2=s={w}x{h}:r={rate}",
        "-frames:v", str(count), "-c:v", "libaom-av1", *cpu,
        "-threads", "1", *options, "-y", movie)
    raw = movie.read_bytes()
    pos = raw.rindex(b"av1C") - 4
    config = raw[pos+8:pos+int.from_bytes(raw[pos:pos+4], "big")]
    entries = json.loads(run("ffprobe", "-v", "error", "-show_entries",
                             "packet=pos,size,flags", "-of", "json", movie))["packets"]
    assert len(entries) == count
    samples = [raw[int(e["pos"]):int(e["pos"])+int(e["size"])] for e in entries]
    native = decode(w, h, [config, *samples])
    size = w*h*3//2
    assert len(native) == size*count
    for decoder in oracles:
        expected = run("ffmpeg", "-v", "error", "-xerror", "-threads", "1",
                       "-c:v", decoder, "-i", movie, "-fps_mode", "passthrough",
                       "-pix_fmt", "yuv420p", "-threads", "1", "-f", "rawvideo", "-")
        assert native == expected, (decoder, w, h, speed)
    for i, entry in enumerate(entries[1:], 1):
        if "K" in entry["flags"]:
            assert decode(w, h, [config, *samples[i:]]) == native[i*size:]


for width, height, qp in [(2, 2, 0), (2, 74, 1), (64, 2, 10), (34, 30, 0),
                          (70, 52, 29), (128, 72, 39), (130, 102, 51),
                          (4098, 16, 24), (18, 4098, 0)]:
    size = width * height * 3 // 2
    noise = rng.randbytes(size)
    pictures = [bytes(size), b"\xff" * size, noise, noise,
                b"\x00\xff" * (size // 2), rng.randbytes(size)]
    check(width, height, qp, 4, b"".join(pictures))

# Moving textured regions exercise spatial MV prediction, odd luma
# displacements, chroma interpolation and per-frame quantizer changes.
w, h = 98, 74
planes = [(w, h), (w//2, h//2), (w//2, h//2)]
backgrounds = [rng.randbytes(width*height) for width, height in planes]
moving = bytearray()
for t in range(52):
    for (width, height), plane in zip(planes, backgrounds):
        for y in range(height):
            shift = (t if y < height//2 else -3*t) % width
            row = plane[y*width:(y+1)*width]
            moving.extend(row[shift:] + row[:shift])
check(w, h, "vary", 17, moving)

# TRANSLATION transmits row before column. Exercise both absolute and
# previous-parameter prediction and require the very same decoded frames.
w, h = 128, 64
rows = [rng.randbytes(w) for _ in range(h)]
pan = b"".join(b"".join(row[t*4:] + row[:t*4] for row in rows) + bytes([128])*(w*h//2)
               for t in range(6))
config, samples, reference = check(w, h, 22, 9, pan)
predicted = samples[:2] + [use_previous_translation(p) for p in samples[2:]]
assert decode(w, h, [config, *predicted]) == reference
check_reference(predicted, reference)

# ROTZOOM and AFFINE with the same translations and distinct linear
# terms. The transformed pixels must match the independent decoders.
for model, delta in [("ffdffff181dffc9000", "e0000000"),
                     ("cfeffff8c0fbfff163bff92000", "c000000000")]:
    warped = [samples[0], warped_pan(samples[1], model, False), warped_pan(samples[1], delta, True)]
    native = decode(w, h, [config, *warped])
    assert native != reference[:len(native)]
    check_reference(warped, native)

if " libaom-av1 " in run("ffmpeg", "-hide_banner", "-encoders").decode():
    # Default lookahead and GOP, plus one explicit second random access point.
    check_libaom(320, 240, 16, None, 25)
    check_libaom(64, 48, 16, 8, 12)
    check_libaom(256, 144, 24, 7, 25, "-tiles", "2x2")
    check_libaom(320, 180, 64, 5, 12)
    check_libaom(512, 288, 48, 4, 30, "-crf", "36")
    check_libaom(640, 360, 32, 6, 30, "-crf", "28")
    check_libaom(192, 108, 64, 4, 25, "-crf", "32", "-g", "32")
    check_libaom(192, 128, 36, 6, 24, "-error-resilience", "default", "-g", "24")
    print("Native AV1 reordered MP4 decode matched", ", ".join(oracles))
print("Native AV1 lossless, lossy, motion and tiled decode matched", ", ".join(oracles))
