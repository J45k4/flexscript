#!/usr/bin/env python3
"""Check raw Flexscript VP8 key frames with independent image and video decoders."""
import argparse
import io
import math
import os
from pathlib import Path
import random
import shutil
import struct
import subprocess
import tempfile

from PIL import Image, ImageChops, ImageStat

ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / 'build/image-vp8enc'
COMPILER = Path(os.environ.get('FLEX_COMPILER', ROOT / 'build/orbit/flexscript')).resolve()


def wrap(frame):
    body = b'WEBPVP8 ' + struct.pack('<I', len(frame)) + frame + bytes(len(frame) & 1)
    return b'RIFF' + struct.pack('<I', len(body)) + body


def video_decoders(frame, size):
    """Compare I420 directly to avoid differences in chroma upsampling and RGB conversion."""
    w, h = size
    planes = {}
    if shutil.which('ffmpeg'):
        cmd = ['ffmpeg', '-v', 'error', '-i', '-', '-frames:v', '1',
               '-f', 'rawvideo', '-pix_fmt', 'yuv420p', '-']
        planes['ffmpeg'] = subprocess.run(cmd, input=wrap(frame), capture_output=True,
                                          check=True, timeout=15).stdout
    if shutil.which('vpxdec'):
        ivf = struct.pack('<4sHH4sHHIIII', b'DKIF', 0, 32, b'VP80', w, h, 1, 1, 1, 0)
        ivf += struct.pack('<IQ', len(frame), 0) + frame
        cmd = ['vpxdec', '--codec=vp8', '--i420', '--rawvideo', '-o', '-', '-']
        planes['vpxdec'] = subprocess.run(cmd, input=ivf, capture_output=True,
                                          check=True, timeout=15).stdout
    for decoder, data in planes.items():
        assert len(data) == w*h + 2*((w+1)//2)*((h+1)//2), (decoder, size, len(data))
    if planes:
        assert len(set(planes.values())) == 1, ('I420 mismatch', size)
    return set(planes)


def check(work, pipeline, lowering_mode, large):
    driver = work / 'encoder'
    subprocess.run([COMPILER, '--native-pipeline', pipeline, '--lowering-mode', lowering_mode,
                    Path(__file__).with_suffix('.flex').resolve(), '-o', driver], check=True)
    subprocess.run([driver, '--arithmetic'], check=True, timeout=10)
    total = guarded = video_checks = 0
    decoders = set()
    outputs = []

    def run(image, quality, padded=False):
        flags = int(image.mode == 'RGBA') + 2*int(padded)
        header = struct.pack('<IIiI', *image.size, quality, flags)
        return subprocess.run([driver], input=header + image.convert('RGBA').tobytes(),
                              capture_output=True, timeout=15)

    def encode(image, quality, guard=False, video=False):
        nonlocal total, guarded, video_checks
        result = run(image, quality)
        assert result.returncode == 0, (image.size, quality, result.returncode, result.stderr)
        frame = result.stdout
        outputs.append(frame)
        tag = int.from_bytes(frame[:3], 'little')
        assert (tag & 25) == 16 and frame[3:6] == b'\x9d\x01\x2a'
        assert struct.unpack_from('<HH', frame, 6) == image.size
        assert 0 < (tag >> 5) < len(frame) - 10
        if guard:
            other = run(image, quality, padded=True)
            assert other.returncode == 0 and other.stdout == frame, (image.size, quality, other.stderr)
            guarded += 1
        decoded = Image.open(io.BytesIO(wrap(frame))).convert('RGB')
        assert decoded.size == image.size
        if video:
            decoders.update(video_decoders(frame, image.size))
            video_checks += 1
        total += 1
        return decoded, len(frame)

    # Uniform luma 128 and neutral chroma yield a fully skipped frame.
    for color in ('black', 'white', 'red', 'lime', 'blue', (130, 130, 130)):
        size = (127, 97) if isinstance(color, tuple) else (1, 1)
        image = Image.new('RGB', size, color)
        decoded, length = encode(image, 100, guard=True, video=isinstance(color, tuple))
        delta = ImageChops.difference(image, decoded)
        assert max(hi for lo, hi in delta.getextrema()) <= 3 and length < 128, (color, length)

    # A single opaque red pixel shares a 2x2 chroma sample with three
    # transparent blue pixels. The alpha plane is outside the raw frame.
    image = Image.new('RGBA', (2, 2), (0, 0, 255, 0))
    image.putpixel((0, 0), (255, 0, 0, 255))
    decoded, _ = encode(image, 100, guard=True)
    r, g, b = decoded.getpixel((0, 0))
    assert r >= 250 and max(g, b) <= 5, (r, g, b)
    image.putalpha(0)
    encode(image, 75, guard=True)

    rng = random.Random(938)
    sizes = [(1, 2), (2, 1), (3, 5), (7, 9), (8, 8), (15, 17), (16, 16),
             (17, 15), (31, 31), (32, 33), (73, 57), (1, 16383), (16383, 1)]
    for w, h in sizes:
        image = Image.frombytes('RGBA', (w, h), rng.randbytes(w*h*4))
        for quality in (1, 76, 100):
            encode(image, quality, guard=True, video=(w, h) == (73, 57))

    # Mixed diagonal edges and ramps exercise predictors, runs of zero
    # coefficients and all four rows of subblocks on a partial final MB.
    w, h = 165, 119
    image = Image.frombytes('L', (w, h), bytes(
        ((x*5 + y*9) ^ (7*(x//4))) & 255 for y in range(h) for x in range(w)))
    for quality in range(1, 101):
        decoded, _ = encode(image, quality, video=quality in (1, 50, 100))
        if quality == 100:
            assert ImageChops.difference(image, decoded.convert('L')).getextrema()[1] <= 6

    # Compare quality settings on high-entropy monochrome data, isolating
    # transform error from the unavoidable loss of 4:2:0 color detail.
    image = Image.frombytes('L', (257, 193), rng.randbytes(257*193))
    last_size = last_psnr = 0
    for quality, minimum in [(1, 17), (25, 25), (50, 29), (75, 32), (90, 38), (100, 45)]:
        decoded, length = encode(image, quality, guard=True)
        error = ImageStat.Stat(ImageChops.difference(image, decoded.convert('L'))).rms[0]
        psnr = 20 * math.log10(255/error)
        assert length > last_size and psnr > max(minimum, last_psnr), (quality, length, psnr)
        last_size, last_psnr = length, psnr

    w, h = 257, 193
    gradient = Image.frombytes('RGB', (w, h), bytes(
        v for y in range(h) for x in range(w)
        for v in (x*255//w, y*255//h, (x*255//w + y*255//h)//2)))
    decoded, length = encode(gradient, 85, guard=True, video=True)
    errors = ImageStat.Stat(ImageChops.difference(gradient, decoded)).rms
    assert max(errors) < 3 and length < w*h//16, (errors, length)

    invalid = [(1, 1, -1), (1, 1, 0), (1, 1, 101), (16384, 1, 75), (1, 16384, 75)]
    for w, h, quality in invalid:
        bad = run(Image.new('RGB', (w, h)), quality)
        assert bad.returncode == 5 and not bad.stdout, (w, h, quality, bad.returncode)
    print(f'PASS {pipeline} VP8 encode, {total} frames via Pillow, '
          f'{guarded} guarded padded inputs, {len(invalid)} invalid requests rejected')
    if decoders:
        print(f'PASS {video_checks} I420 decodes via {", ".join(sorted(decoders))}')
    if large:
        frame = subprocess.run([driver, '--large'], check=True, capture_output=True, timeout=90).stdout
        first = int.from_bytes(frame[:3], 'little') >> 5
        assert 0 < first < min(1 << 19, len(frame)-10) and len(frame) <= 67108864
        with Image.open(io.BytesIO(wrap(frame))) as decoded:
            assert decoded.size == (8000, 5000)
            decoded.load()
            for x, y in ((0, 0), (4127, 3710), (7999, 4999)):
                expected = ((x*5 + y*9) ^ ((x >> 2)*7)) & 255
                assert max(abs(v - expected) for v in decoded.getpixel((x, y))[:3]) <= 40
        outputs.append(frame)
        print(f'PASS {pipeline} 40 MP key frame, {first} bytes in the prediction partition')
    return outputs


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--pipeline', choices=['ir', 'direct', 'both'], default='both')
    parser.add_argument('--lowering-mode', choices=['hardware', 'reference'], default='hardware')
    parser.add_argument('--large', action='store_true', help='Also exercise the 40 MP limit')
    args = parser.parse_args()
    BUILD.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=BUILD) as directory:
        pipelines = ('ir', 'direct') if args.pipeline == 'both' else (args.pipeline,)
        results = [check(Path(directory), pipeline, args.lowering_mode, args.large)
                   for pipeline in pipelines]
        assert results[0] == results[-1], 'VP8 output differs across native pipelines'
