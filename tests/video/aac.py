"""AAC-LC packet interoperability, independent of the MP4 reader and edit lists."""
from array import array
from pathlib import Path
import math
import random
import struct
import subprocess
import sys

root = Path(sys.argv[1])
driver = root / "aac"
fixture = root / "aac-packets.bin"
ff = ["ffmpeg", "-v", "error", "-xerror"]
rates = [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050,
         16000, 12000, 11025, 8000, 7350]


def run(*args, data=b""):
    return subprocess.check_output(args, input=data, timeout=15)


def adts_header(index, channels, size):
    # MPEG-4 LC, CRC absent, one raw_data_block, variable bitrate.
    return bytes([255, 241, 64 | index << 2, channels << 6 | size >> 11,
                  size >> 3 & 255, (size & 7) << 5 | 31, 252])


def packetized(blob):
    return struct.pack("<I", len(blob)) + blob


def compare(adts, index, channels):
    # Feed the exact same packets to both decoders, including priming.
    asc = struct.pack(">H", 2 << 11 | index << 7 | channels << 3)
    packets = bytearray(packetized(asc))
    pos = count = 0
    while pos < len(adts):
        header = adts[pos:pos+7]
        size = int.from_bytes(header[3:6], "big") >> 5 & 8191
        assert header == adts_header(index, channels, size)
        assert 7 < size <= len(adts)-pos
        packets += packetized(adts[pos+7:pos+size])
        pos += size
        count += 1
    fixture.write_bytes(packets)
    actual = array("h", run(driver, fixture))
    expected = array("h", run(*ff, "-f", "aac", "-i", "-", "-f", "s16le", "-", data=adts))
    assert len(actual) == len(expected) == count*1024*channels
    # Binary64 and FFmpeg's float path can round either side of an S16 step.
    peak = max(abs(a-b) for a, b in zip(actual, expected))
    assert peak <= 1, (rates[index], channels, peak)
    return count


def signal(rate, channels):
    # Transients force block switching. Shared tones and independent noise
    # exercise stereo coding and perceptual noise substitution.
    rng = random.Random(420)
    samples = array("f")
    for i in range(12997):
        tone = 0.3*math.sin(2*math.pi*719*i/rate)
        for channel in range(channels):
            v = tone + rng.uniform(-0.2, 0.2)
            if 3000 <= i < 6100:
                v = 0
            elif 6100 <= i < 6120:
                v = 0.9 - 0.2*channel
            samples.append(v)
    return samples.tobytes()


def huffman_packets():
    # One long 48 kHz frame per spectral book. Band 42 ends at line
    # 736, enough for all 289 pairs of the largest book. A section
    # length of 42 is coded with a 31-band escape and an increment of 11.
    def frame(book, gain, scales, spectrum):
        bits = ("0000000" + f"{gain:08b}" + "0000" + f"{42:06b}" + "0"
                + f"{book:04b}" + "1111101011" + scales + "000" + spectrum + "111")
        bits += "0" * (-len(bits) % 8)
        return int(bits, 2).to_bytes(len(bits)//8, "big")

    raw = run(driver, "--codewords")
    words = iter(f"{v:b}"[1:] for v, in struct.iter_unpack("<Q", raw))
    sf = [next(words) for _ in range(121)]
    for book, radix in enumerate([3, 3, 3, 3, 9, 9, 8, 8, 13, 13, 17], 1):
        dim = 4 if book <= 4 else 2
        codes = [next(words) for _ in range(radix**dim)]
        if book == 1:
            unit = codes[67]  # (+1, 0, 0, 0)
        spectrum = ""
        for i in range(736//dim):
            sym = i % len(codes)
            spectrum += codes[sym]
            if book in (1, 2, 5, 6):
                continue  # signed tuple
            values = [sym // radix**j % radix for j in reversed(range(dim))]
            spectrum += "".join(str((i+j) % 2) for j, v in enumerate(values) if v)
            spectrum += ("0" + f"{i%16:04b}") * values.count(16)
        yield frame(book, 166 if dim == 4 else 149, sf[60]*42, spectrum)
    assert next(words, None) is None
    # Pair negative and positive deltas to keep the gain in range.
    indices = [i for j in range(60) for i in (j, 120-j)] + [60]*6
    for start in range(0, 126, 42):
        scales = "".join(sf[i] for i in indices[start:start+42])
        yield frame(1, 163, scales, unit*(736//4))


# Explicit side information rarely exercised by encoders. One signed
# quadruple, a pulse, both signs before a pair of escape extensions,
# one first-order TNS filter, PNS, then long-start/short/long-stop.
manual = [
    "01600084210e", "0140008428001c87", "012000ac2044620e",
    "0160008425621121c0", "014c00b43001c0", "00004007",
    "0138a3fc48421084210870", "0000c007", "00000007",
]
packets = list(huffman_packets()) + list(map(bytes.fromhex, manual))
frames = b"".join(adts_header(3, 1, len(p)+7) + p for p in packets)
total = compare(frames, 3, 1)
for index, rate in enumerate(rates):
    channels = 1 + index % 2
    options = ["-aac_coder", "twoloop", "-aac_pns", "1"] if rate == 48000 else []
    encoded = run(*ff, "-f", "f32le", "-ar", str(rate), "-ac", str(channels), "-i", "-",
                  "-c:a", "aac", "-profile:a", "aac_low", "-b:a", str(2*channels*rate),
                  *options, "-f", "adts", "-", data=signal(rate, channels))
    total += compare(encoded, index, channels)
print(f"AAC-LC raw packets passed for {len(rates)} rates and {total} frames")
