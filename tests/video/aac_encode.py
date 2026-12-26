"""Independent raw AAC-LC encoding checks. Optionally measure a local PCM WAV."""
from array import array
import argparse
import json
import math
from pathlib import Path
import random
import struct
import subprocess
import tempfile
import wave


rates = (96000, 88200, 64000, 48000, 44100, 32000, 24000,
         22050, 16000, 12000, 11025, 8000, 7350)


def run(*args, data=b""):
    return subprocess.check_output(args, input=data, timeout=60)


def adts_header(index, channels, size):
    # Test wrapper only. The encoder emits the bare MPEG-4 access unit.
    return bytes([255, 241, 64 | index << 2, channels << 6 | size >> 11,
                  size >> 3 & 255, (size & 7) << 5 | 31, 252])


def snr(reference, actual):
    energy = sum(x*x for x in reference)
    error = sum((x-y)**2 for x, y in zip(reference, actual))
    if not error:
        return math.inf
    assert energy, "nonzero decoded silence"
    return 10*math.log10(energy/error)


def check(root, pcm, rate, channels, bps, probe=False):
    with tempfile.NamedTemporaryFile(dir=root) as f:
        f.write(pcm.tobytes())
        f.flush()
        stream = run(root/"aac_encode", str(rate), str(channels), str(bps), f.name)
    delay, = struct.unpack_from("<I", stream)
    index = rates.index(rate)
    assert delay == 1024
    assert stream[4:6] == struct.pack(">H", 2 << 11 | index << 7 | channels << 3)
    pos = 6
    native = bytearray()
    adts = bytearray()
    windows = []
    ms = set()
    bits = 0
    while pos < len(stream):
        size, = struct.unpack_from("<I", stream, pos)
        pos += 4
        assert 0 < size <= 768*channels
        packet = stream[pos:pos+size]
        assert len(packet) == size and packet[0] >> 5 == channels-1
        if channels == 2:
            assert packet[0] & 1  # common_window
            seq = packet[1] >> 5 & 3
            shift = 7 if seq == 2 else 11
            ms.add(int.from_bytes(packet[:4], "big") >> shift & 3)
        else:
            seq = packet[2] >> 6
        prev = windows[-1] if windows else 0
        assert seq in ((0, 1), (2,), (2, 3), (0, 1))[prev], (prev, seq)
        windows.append(seq)
        adts += adts_header(index, channels, size+7) + packet
        bits += size*8
        pos += size
        native += stream[pos:pos+2048*channels]
        pos += 2048*channels
    assert pos == len(stream)
    frames = len(windows)
    assert frames == math.ceil(len(pcm)/(1024*channels)) + 1
    if probe:
        info = run("ffprobe", "-v", "error", "-f", "aac", "-i", "-",
                   "-show_entries", "stream=codec_name,profile,sample_rate,channels",
                   "-of", "json", data=adts)
        track, = json.loads(info)["streams"]
        assert track["codec_name"] == "aac" and track["profile"] == "LC"
        assert int(track["sample_rate"]) == rate and track["channels"] == channels
    ffmpeg = run("ffmpeg", "-v", "error", "-xerror", "-f", "aac", "-i", "-",
                 "-f", "s16le", "-", data=adts)
    assert len(ffmpeg) == len(native) == 2048*channels*frames
    decoded = array("h", ffmpeg)
    # FFmpeg's float path can round to the other side of a PCM step.
    peak = max(abs(x-y) for x, y in zip(decoded, array("h", native)))
    assert peak <= 1, (rate, channels, bps, peak)
    cropped = decoded[delay*channels:delay*channels+len(pcm)]
    assert len(cropped) == len(pcm)
    return cropped, snr(pcm, cropped), bits*rate/(frames*1024), set(windows), ms


def signals(root):
    # Every explicit sample-rate index and both channel configurations.
    # Include a partial final hop and several exact frame boundaries.
    for i, rate in enumerate(rates):
        channels = 1 + i % 2
        pcm = array("h", (round(15000*math.sin(0.13*j)) for j in range(3069*channels)))
        _, score, *_ = check(root, pcm, rate, channels, 2*rate*channels)
        assert score > 30, (rate, channels, score)
    for rate, channels, length in ((44100, 1, 1), (48000, 2, 1024), (44100, 2, 1025)):
        pcm = array("h", [0])*(length*channels)
        out, _, actual, *_ = check(root, pcm, rate, channels, 96000*channels)
        assert out == pcm and actual <= 3000
    out, *_ = check(root, array("h", [0, -24000]), 48000, 2, 256000)
    assert out[0] == 0 and out[1] < -21000

    for rate, channels in ((44100, 1), (48000, 2), (44100, 2), (48000, 1)):
        pcm = array("h")
        for i in range(29137):
            t = math.tau*i/rate
            pcm.append(round(23000*math.sin(441*t)))
            if channels == 2:
                pcm.append(round(15000*math.sin(712*t) + 6000*math.sin(14237*t)))
        _, score, *_ = check(root, pcm, rate, channels, 96000*channels, True)
        assert score > 55, (rate, channels, score)

    # Pure side and pure mid, then isolated attacks in early and late
    # positions, including a nonzero final sample in a partial hop.
    for sign in (-1, 1):
        pcm = array("h")
        for i in range(8192):
            x = round(19000*math.sin(0.081*i))
            pcm.extend((x, sign*x))
        out, score, _, _, ms = check(root, pcm, 48000, 2, 192000)
        assert 2 in ms and score > 65
        assert all(abs(a-sign*b) <= 1 for a, b in zip(out[::2], out[1::2]))
    pcm = array("h", [0])*15991
    clicks = (75, 1002, 4320, 6901, 10007, 13067, len(pcm)-1)
    for i in clicks:
        pcm[i] = 24100
    out, score, _, seq, _ = check(root, pcm, 48000, 1, 128000)
    assert seq == {0, 1, 2, 3} and score > 22, (seq, score)
    for i in clicks:
        assert out[i] > 21000 and out[i] == max(out[i-20:i+21])

    # Broad, decorrelated spectra are intentionally difficult. Ensure
    # the extra bits improve the waveform, without sizing from ADTS.
    random_source = random.Random(8903)
    dense = array("h", (random_source.randint(-11500, 11500) for _ in range(90114)))
    scores = []
    for bps in (192000, 256000):
        _, score, actual, *_ = check(root, dense, 48000, 2, bps, True)
        assert 0.94*bps < actual < 1.06*bps, (bps, actual)
        scores.append(score)
    assert scores[0] > 8 and scores[1] > 11.5 and scores[1] > scores[0]+2, scores

    # Signed extrema, DC changes, sparse edges and both rate limits.
    # These can drive a poorly conditioned temporal predictor into
    # amplifying small differences between decoder implementations.
    stress = array("h", [0])*(12*1024+313)
    stress[53:56] = array("h", [32767])*3
    stress[540:561] = array("h", [-32768])*21
    stress[1024:2048] = array("h", [32767])*1024
    stress[2048:3072] = array("h", [-32768])*1024
    stress[4096:5120] = array("h", [32767, -32768])*512
    for i in range(5120, len(stress), 887):
        stress[i] = -32768
    for rate, bps in ((96000, 8000), (11025, 8000), (22050, 132300), (44100, 264600)):
        check(root, stress, rate, 1, bps)

    # Repeated bursts must repay the borrowed bits. Account for the
    # bounded credit and one extra frame for the final packet.
    levels = array("h")
    for _ in range(10):
        levels.extend(x//100 for x in dense[:12288])
        levels.extend(dense[12288:24576])
    _, score, actual, *_ = check(root, levels, 48000, 2, 192000)
    assert 0.92 < actual/192000 < 1.08 and score > 8, (actual, score)
    print(f"AAC-LC encoder passed all {len(rates)} rates, stereo, transients, silence "
          f"and dense PCM ({scores[0]:.1f}/{scores[1]:.1f} dB)")


def measure_wav(root, path):
    with wave.open(str(path), "rb") as wav:
        channels, width, rate, samples, *_ = wav.getparams()
        assert channels in (1, 2) and width in (2, 3)
        data = wav.readframes(samples)
    if width == 2:
        pcm = array("h", data)
    else:
        pcm = array("h")
        for i in range(0, len(data), 3):
            x = int.from_bytes(data[i:i+3], "little", signed=True)
            pcm.append(min(32767, (x+128) >> 8))
    assert len(pcm) == samples*channels
    for bps in (96000*channels, 128000*channels):
        _, score, actual, *_ = check(root, pcm, rate, channels, bps, True)
        print(f"{path.name}  {samples} samples/channel  {bps/1000:.0f} kb/s target  "
              f"{actual/1000:.1f} kb/s raw  {score:.2f} dB SNR against S16")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path, help="directory containing the compiled aac_encode test")
    parser.add_argument("--wav", type=Path, help="optional existing 16/24-bit input")
    args = parser.parse_args()
    signals(args.root)
    if args.wav:
        measure_wav(args.root, args.wav)
