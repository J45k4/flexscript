#!/usr/bin/env python3
"""Compare native RGBA8 filters with independent Python standard-library oracles."""
import argparse
from collections import Counter
from fractions import Fraction
from math import comb, exp, floor, prod
import os
from pathlib import Path
import random
from statistics import median
import struct
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / "build/image-filters"
SOURCE = ROOT / "tests/image/filters.flex"


def clamp(v, end=255):
    return min(end, max(0, v))


def nearest(x):
    return (1 if x >= 0 else -1) * floor(abs(x) + Fraction(1, 2))


def luma(p):
    return (77 * p[0] + 150 * p[1] + 29 * p[2] + 128) // 256


def gray(value, pixel):
    return (value, value, value, pixel[3])


def ranks(center, taps, offsets):
    return [median(c) for c in list(zip(*taps))[:3]]


def otsu(pixels):
    # Minimize within-class squared error over every legal partition.
    ys = list(map(luma, pixels))
    scores = []
    for level in range(1, 256):
        dark = [y for y in ys if y < level]
        light = [y for y in ys if y >= level]
        if dark and light:
            error = sum(sum(x*x for x in group) - Fraction(sum(group)**2, len(group))
                        for group in (dark, light))
            scores.append((error, level))
    return min(scores)[1] if scores else 128


def equalize(pixels):
    ys = sorted(map(luma, pixels))
    low = ys.count(ys[0])
    if low == len(ys):
        return pixels
    out = []
    for p in pixels:
        count = sum(y <= luma(p) for y in ys)
        target = nearest(Fraction(255 * (count - low), len(ys) - low))
        rgb = tuple(x + target - luma(p) for x in p[:3])
        if min(rgb) < 0 or max(rgb) > 255:
            # Interpolate from black or white to retain the hue. Compare with
            # exact rational arithmetic, including the direction of half ties.
            edge = 0 if min(rgb) < 0 else 255
            anchor = min(p[:3]) if edge == 0 else max(p[:3])
            weighted = sum(Fraction(c * x, 256) for c, x in zip((77, 150, 29), p))
            amount = (target - edge) / (weighted - anchor)
            rgb = tuple(edge + nearest(amount * (x - anchor)) for x in p[:3])
        assert luma(rgb) == target
        out.append((*rgb, p[3]))
    return out


class Reference:
    def __init__(self, width, pixels):
        self.w = width
        self.h = len(pixels) // width
        self.pixels = pixels

    def at(self, x, y):
        return self.pixels[clamp(x, self.w - 1) + self.w * clamp(y, self.h - 1)]

    def filtered(self, radius, apply, axis=None):
        # A literal neighbourhood per pixel, including every repeated edge tap.
        offsets = [(dx, dy) for dy in range(-radius, radius+1)
                   for dx in range(-radius, radius+1)
                   if axis is None or (dy if axis == 0 else dx) == 0]
        result = []
        for n, center in enumerate(self.pixels):
            y, x = divmod(n, self.w)
            taps = [self.at(x+dx, y+dy) for dx, dy in offsets]
            result.append((*apply(center, taps, offsets), center[3]))
        return result

    def convolution(self, kernel, divisor, bias):
        side = int(len(kernel)**0.5)

        def correlate(center, taps, offsets):
            for ch in range(3):
                total = sum(v * p[ch] for v, p in zip(kernel, taps))
                yield clamp(nearest(Fraction(total, divisor)) + bias)

        return self.filtered(side // 2, correlate)

    def smooth(self, radius):
        weights = [comb(2 * radius, t) for t in range(2 * radius + 1)]

        def response(center, taps, offsets):
            for ch in range(3):
                total = sum(v*p[ch] for v, p in zip(weights, taps))
                yield nearest(Fraction(total, sum(weights)))

        rows = self.filtered(radius, response, 0)
        return Reference(self.w, rows).filtered(radius, response, 1)

    def box(self, radius, offset=None):
        def sums(center, taps, offsets):
            return [sum(channel) for channel in list(zip(*taps))[:3]]

        source = self if offset is None else Reference(
            self.w, [gray(luma(p), p) for p in self.pixels])
        rows = source.filtered(radius, sums, 0)
        total = Reference(self.w, rows).filtered(radius, sums, 1)
        area = (2 * radius + 1)**2
        if offset is not None:
            return [gray(255 * (luma(p) >= Fraction(t[0], area) - offset), p)
                    for p, t in zip(self.pixels, total)]
        return [(*(nearest(Fraction(x, area)) for x in t[:3]), t[3]) for t in total]

    def unsharp(self, radius, amount, threshold):
        result = []
        for p, smooth in zip(self.pixels, self.smooth(radius)):
            if abs(luma(p) - luma(smooth)) < threshold:
                result.append(p)
            else:
                rgb = (clamp(q + nearest(Fraction(amount*(q-v), 256)))
                       for q, v in zip(p[:3], smooth))
                result.append((*rgb, p[3]))
        return result

    def extrema(self, radius, op):
        # Repeated boundary samples don't change minima or maxima.
        pixels = self.pixels
        for reduce in ((min,), (max,), (min, max), (max, min))[op]:
            result = []
            for n, p in enumerate(pixels):
                y, x = divmod(n, self.w)
                values = [pixels[t*self.w+s]
                          for t in range(max(y-radius, 0), min(y+radius+1, self.h))
                          for s in range(max(x-radius, 0), min(x+radius+1, self.w))]
                result.append((*(reduce(c) for c in list(zip(*values))[:3]), p[3]))
            pixels = result
        return pixels

    def bilateral(self, radius, space, color):
        def weight(d2, sigma):
            return exp(-d2 / (2 * sigma**2))

        def q20(x):
            return floor((1 << 20) * x + 0.5)

        def response(center, taps, offsets):
            exact, quantized = [], []
            for p, (dx, dy) in zip(taps, offsets):
                distances = [(u-v)**2 for u, v in zip(center[:3], p)]
                spatial = weight(dx*dx + dy*dy, space)
                exact.append(spatial * weight(sum(distances), color))
                components = prod(q20(weight(d, color)) for d in distances)
                quantized.append(q20(spatial) * nearest(Fraction(components, 1 << 34)))
            for ch in range(3):
                ideal = sum(p[ch]*v for p, v in zip(taps, exact)) / sum(exact)
                value = nearest(Fraction(sum(p[ch]*v for p, v in zip(taps, quantized)),
                                         sum(quantized)))
                assert abs(ideal-value) <= 0.501, (ideal, value)
                yield value

        return self.filtered(radius, response)


def run_suite(driver, work):
    count = 0
    rng = random.Random(56789)
    raw = work / "pixels.rgba"

    def check(op, expected, *args, kernel=()):
        nonlocal count
        args = (*args, *([0] * (3-len(args))))
        alpha = int(any(p[3] != 255 for p in ref.pixels))
        raw.write_bytes(b"".join(map(bytes, ref.pixels)) + struct.pack(f"<{len(kernel)}q", *kernel))
        result = subprocess.run([driver, op, str(ref.w), str(ref.h), str(alpha),
                                 *map(str, args), raw], stdout=subprocess.PIPE,
                                check=True, timeout=10)
        if isinstance(expected, bytes):
            assert result.stdout == expected, (op, args, result.stdout, expected)
        else:
            actual = list(struct.iter_unpack("4B", result.stdout))
            assert len(actual) == len(expected), (op, args, len(actual), len(expected))
            for n, (got, want) in enumerate(zip(actual, expected)):
                assert got == want, (driver.name, op, args, ref.w, ref.h, n, got, want)
        count += 1

    def random_image(w, h, opaque=False):
        return Reference(w, [(rng.randrange(256), rng.randrange(256), rng.randrange(256),
                              255 if opaque else rng.randrange(256)) for _ in range(w*h)])

    for ref in (Reference(1, [(255, 255, 255, 255)]),
                Reference(3, [(0, 0, 0, 0), (64, 64, 64, 0), (128, 128, 128, 255)]),
                Reference(3, [(255, 0, 0, 0), (0, 255, 0, 255), (0, 0, 255, 128),
                              (0, 131, 0, 42), (10, 10, 10, 10), (250, 250, 250, 20)]),
                random_image(1, 27), random_image(29, 1), random_image(2, 3),
                random_image(5, 5), random_image(6, 8), random_image(17, 19, True)):
        pixels = ref.pixels
        check("grayscale", [gray(luma(p), p) for p in pixels])
        for t in (0, 77, 128, 255):
            check("threshold", [gray(255 * (luma(p) >= t), p) for p in pixels], t)
        level = otsu(pixels)
        check("level", struct.pack("<q", level))
        check("otsu", [gray(255 * (luma(p) >= level), p) for p in pixels])
        check("equalize", equalize(pixels))
        for ch in range(5):
            bins = Counter(luma(p) if ch == 4 else p[ch] for p in pixels)
            check("histogram", struct.pack("<256q", *(bins[j] for j in range(256))), ch)
        for side in range(1, 16, 2):
            kernel = [rng.randint(-19, 20) for _ in range(side*side)]
            divisor = side*17
            check("convolve", ref.convolution(kernel, divisor, 37), side, divisor, 37,
                  kernel=kernel)
        for amount in (0, 1, 128, 256):
            a = -amount
            kernel = [0, a, 0, a, 256-4*a, a, 0, a, 0]
            check("sharpen", ref.convolution(kernel, 256, 0), amount)
        for r in (0, 1, 3, 7):
            check("median", ref.filtered(r, ranks), r)
        for r in (0, 1, 2, 6, 11):
            check("gaussian", ref.smooth(r), r)
        for r in (0, 1, 7, 63):
            check("box", ref.box(r), r)
        for r, offset in ((1, 0), (3, -11), (7, 23), (63, 255), (63, -255)):
            check("adaptive", ref.box(r, offset), r, offset)
        for params in ((1, 128, 0), (3, 320, 36), (11, 1024, 255)):
            check("unsharp", ref.unsharp(*params), *params)
        for r in (0, 1, 3, 63):
            for op in range(4):
                check("morphology", ref.extrema(r, op), op, r)
        for params in ((0, 1, 1), (1, 1, 1), (2, 2, 45), (7, 255, 255)):
            check("bilateral", ref.bilateral(*params), *params)

    # Reach both extremes of the signed accumulator and the public bias limits.
    ref = Reference(1, [(255, 255, 255, 1)])
    for coeff, divisor, bias in ((32768, 1 << 24, 0), (-32768, 1 << 24, 255),
                                 (32768, 1, -65535), (-32768, 1, 65535), (0, 1, 55)):
        kernel = [coeff]*225
        check("convolve", ref.convolution(kernel, divisor, bias), 15, divisor, bias,
              kernel=kernel)
    # Force queue wrap with long monotone runs along both axes.
    ramp = [(v, 255-v, v//5, v) for v in [*range(256), *range(255, -1, -1)]]
    for width in (1, len(ramp)):
        ref = Reference(width, ramp)
        for op in range(4):
            check("morphology", ref.extrema(63, op), op, 63)
    # Every binary 3x3 neighbourhood occurs at a tile centre. Mixed green
    # and blue values exercise the lane boundaries of the packed selector.
    ref = Reference(3*512, [(255*((pattern >> (3*y+x)) & 1), pattern % 256,
                              (17*pattern + 3*x + y) % 256, 200)
                             for y in range(3) for pattern in range(512) for x in range(3)])
    check("median", ref.filtered(1, ranks), 1)
    for op in range(4):
        check("morphology", ref.extrema(1, op), op, 1)
    # Cross the bounded box workspace's transpose point. Every horizontal
    # window contains one red and two blue samples, even at the clamped edges.
    ref = Reference(32769, [(255*(x % 3 == 1), 255*y, 255*(x % 3 != 1), x % 256)
                            for y in range(2) for x in range(32769)])
    check("box", [(85, 85 + p[1]//3, 170, p[3]) for p in ref.pixels], 1)
    check("adaptive", [gray(p[1], p) for p in ref.pixels], 1, 0)
    # Remove low-amplitude sensor noise while preserving a sharp step.
    clean = [35 if x < 10 else 220 for _ in range(8) for x in range(20)]
    noisy = [gray(v+rng.randint(-9, 9), (0, 0, 0, 255)) for v in clean]
    ref = Reference(20, noisy)
    smooth = ref.bilateral(3, 2, 32)
    check("bilateral", smooth, 3, 2, 32)
    assert sum((p[0]-v)**2 for p, v in zip(smooth, clean)) * 4 < sum(
        (p[0]-v)**2 for p, v in zip(noisy, clean))
    print(f"PASS {count} independent image filter comparisons on {driver.name}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pipeline", choices=("ir", "direct", "both"), default="both")
    parser.add_argument("--large", action="store_true", help="also test 40 MP, about 480 MB peak")
    args = parser.parse_args()
    compiler = os.environ.get("FLEX_COMPILER", ROOT / "build/orbit/flexscript")
    BUILD.mkdir(parents=True, exist_ok=True)
    pipelines = ("ir", "direct") if args.pipeline == "both" else (args.pipeline,)
    with tempfile.TemporaryDirectory(dir=BUILD) as directory:
        work = Path(directory)
        for pipeline in pipelines:
            driver = work / f"filters-{pipeline}"
            subprocess.run([compiler, "--native-pipeline", pipeline, SOURCE, "-o", driver],
                           check=True)
            subprocess.run([driver], check=True, timeout=10)
            subprocess.run([driver, "--memory"], check=True, timeout=10)
            if args.large:
                subprocess.run([driver, "--large"], check=True, timeout=60)
            run_suite(driver, work)


if __name__ == "__main__":
    main()
