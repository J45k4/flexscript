#!/usr/bin/env python3
"""Compare the native raw VP8 decoder with independently decoded WebP pixels."""
import argparse
import io
import os
from pathlib import Path
import random
import subprocess
import tempfile

from PIL import Image, ImageChops

ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / 'build/image-vp8dec'
COMPILER = Path(os.environ.get('FLEX_COMPILER', ROOT / 'build/orbit/flexscript')).resolve()

# External libvpx keyframes from a 19x153 vertical grayscale gradient with
# -qmin 40 -qmax 40, using 2 / 4 / 8 token partitions and profiles 0 / 2 / 1.
# The odd width and ten macroblock rows exercise partition reuse. Both the
# normal and simple filters modify pixels on inner and macroblock edges.
PARTITIONS = [
    'd004009d012a130099000587088585888584885d8219c33a08b00fe8d37e6e8fe0488fabe3b988ca'
    '13a2e228942eb0400f0000fef0b3074fbcc470b66f5e5365b4c0e64408564cc0940ce0880f729900',
    'd404009d012a13009900002f088585888584889d8219c33a08b00fe8d37e6e8fe0488fabe3b988ca'
    '13a2e228942eb0400b00000a0000060000fef0b30743f3cda4a69000e64408564c94a54a9000e644'
    '08564860e64408564860',
    'd204009d012a13009900158708858588858488dd8219c33a08b00fe8d37e6e8fe0488fabe3b988ca'
    '13a2e228942eb040080000070000040000040000040000040000040000fef0b3074fbc9ea0e64407'
    '1c2fae00e643e880e643e880c99a6200e643e880e643e880e643e880',
]

# Hand-built RFC 6386 streams. The first uses all ten subblock modes with
# segmentation enabled but no segment-data update. The second uses signed
# segment levels and reference/mode deltas whose sum must be clamped last.
SEGMENTS = [
    '7004009d012a0d000f0035eb2d632d38783ae88988698a00c453531d400048833d89eefc913eb2e1'
    '5e43750000fc5b8b7b2d4745ad85dd7d6da73f62f319473ffe164bf76dffeb640000',
    'd005009d012a1d001f003a1105874262e7a397acb58de4f060eba220a1a62803114d4c750001220c'
    'f627bbf244facb85790e023cccca0000fc5b8b7b2d4745ad85dd7d6da73f62f319473ffe164bf76d'
    'ffeb751057fef1ff8a7ec321ee3fdf0ee1fe07fc0ffeb0f645ab92bf3857f518aadb9a0b70b86c8'
    '3eb7ebfc8fd5bc17cbdfe29d99573ff7693f63e61be837518c388bfe07f8b21e32d2109de2c86c9'
    '4df17f9d3f8e7269b8fe250ea800',
]


def encode(image, quality, method):
    out = io.BytesIO()
    image.save(out, format='WEBP', lossless=False, quality=quality, method=method)
    data = out.getvalue()
    pos = 12
    while pos + 8 <= len(data):
        size = int.from_bytes(data[pos+4:pos+8], 'little')
        if data[pos:pos+4] == b'VP8 ':
            return data[pos+8:pos+8+size]
        pos += 8 + size + (size & 1)
    raise AssertionError('missing lossy VP8 chunk')


def oracle(frame):
    # Rewrap just the raw chunk, leaving ALPH to the separate container tests.
    body = b'WEBPVP8 ' + len(frame).to_bytes(4, 'little') + frame + b'\0' * (len(frame) & 1)
    data = b'RIFF' + len(body).to_bytes(4, 'little') + body
    return Image.open(io.BytesIO(data)).convert('RGBA')


def cases():
    for hexdata in PARTITIONS + SEGMENTS:
        yield bytes.fromhex(hexdata)
    rng = random.Random(1729)
    sizes = [(1, 1), (2, 1), (1, 17), (7, 8), (16, 16), (17, 15), (32, 33),
             (73, 57), (153, 169), (511, 128), (1, 16383), (16383, 1)]
    for w, h in sizes:
        image = Image.frombytes('RGBA', (w, h), rng.randbytes(w*h*4))
        yield encode(image, 90, 4)
    for method in range(7):
        size = (93, 79)
        image = Image.frombytes('RGB', size, rng.randbytes(size[0]*size[1]*3))
        for quality in (0, 25, 70, 100):
            yield encode(image, quality, method)
        yield encode(Image.new('RGB', size, (50, 75, 125)), 50, method)
        yield encode(Image.linear_gradient('L').resize(size), 50, method)


def invalid():
    raw = bytes.fromhex(SEGMENTS[0])
    # Stop before entropy padding. Shortening a raw partition by just its
    # trailing alignment zeros can leave a complete, decodable symbol stream.
    for cut in range(len(raw) - 4):
        yield raw[:cut]
    for tag in (raw[0] | 1, raw[0] | 8, raw[0] & ~16):
        yield bytes([tag]) + raw[1:]
    yield raw[:3] + b'bad' + raw[6:]
    yield raw[:6] + b'\0\0' + raw[8:]
    yield raw[:6] + b'\xff\x3f' * 2 + raw[10:]
    yield b'\xf0\xff\xff' + raw[3:]
    yield b'\x10\0\0' + raw[3:]
    yield raw[:10] + b'\xff' + raw[11:]
    for parts, hexdata in zip((2, 4, 8), PARTITIONS):
        raw = bytes.fromhex(hexdata)
        start = 10 + (int.from_bytes(raw[:3], 'little') >> 5)
        yield raw[:start + 3*(parts-1) - 1]
        yield raw[:-4]
        for i in range(parts - 1):
            pos = start + i*3
            yield raw[:pos] + b'\xff\xff\xff' + raw[pos+3:]


def check(work, pipeline):
    driver = work / pipeline
    path = work / 'frame.vp8'
    subprocess.run([COMPILER, '--native-pipeline', pipeline, Path(__file__).with_suffix('.flex').resolve(),
                    '-o', driver], check=True)

    def decode(data):
        path.write_bytes(data)
        return subprocess.run([driver, path], capture_output=True, timeout=10)

    valid = rejected = maximum = 0
    outputs = []
    for frame in cases():
        expected = oracle(frame)
        run = decode(frame)
        assert run.returncode == 0, (valid, expected.size, run.returncode, run.stderr)
        assert len(run.stdout) == expected.width*expected.height*4
        got = Image.frombytes('RGBA', expected.size, run.stdout)
        delta = ImageChops.difference(got, expected).getextrema()
        peak = max(high for low, high in delta[:3])
        assert peak <= 2 and delta[3] == (0, 0), (valid, expected.size, delta)
        maximum = max(maximum, peak)
        outputs.append(run.stdout)
        valid += 1
    for frame in invalid():
        run = decode(frame)
        assert run.returncode == 1 and not run.stdout and run.stderr.startswith(b'Invalid'), (
            rejected, len(frame), run.returncode, run.stderr)
        rejected += 1
    print(f'PASS {pipeline} VP8, {valid} frames, max RGB error {maximum}, {rejected} malformed frames rejected')
    return outputs


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--pipeline', choices=['ir', 'direct', 'both'], default='both')
    args = parser.parse_args()
    BUILD.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=BUILD) as directory:
        pipelines = ('ir', 'direct') if args.pipeline == 'both' else (args.pipeline,)
        results = [check(Path(directory), pipeline) for pipeline in pipelines]
        assert results[0] == results[-1], 'VP8 output differs across native pipelines'
