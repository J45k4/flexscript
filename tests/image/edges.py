#!/usr/bin/env python3
"""Exercise the native edge API against independent, standard-library oracles."""
import argparse
from collections import Counter
from io import BytesIO
from itertools import islice
import math
import os
from pathlib import Path
import random
import resource
from statistics import median
import struct
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[2]
COMPILER = Path(os.environ.get("FLEX_COMPILER", ROOT / "build/orbit/flexscript")).resolve()
WORK = ROOT / "build/image-edges"


def luma(rgba):
    return [(77*r + 150*g + 29*b + 128) // 256 for r, g, b, _ in struct.iter_unpack("4B", rgba)]


def gradients(w, h, gray, rgba, low, high):
    # Full matrix convolutions, floating-point direction quantization and
    # graph reachability provide a separate implementation of each stage.
    def at(data, x, y):
        return data[min(h-1, max(y, 0))*w + min(w-1, max(x, 0))]

    def sobel(data, x, y):
        dx = sum(a * (at(data, x+1, y+v) - at(data, x-1, y+v))
                 for v, a in zip((-1, 0, 1), (1, 2, 1)))
        dy = sum(a * (at(data, x+v, y+1) - at(data, x+v, y-1))
                 for v, a in zip((-1, 0, 1), (1, 2, 1)))
        return dx, dy

    def pixels(values):
        return b"".join(bytes((v, v, v, a)) for v, a in zip(values, rgba[3::4]))

    xy = [(x, y) for y in range(h) for x in range(w)]
    raw = [min(255, sum(map(abs, sobel(gray, x, y)))) for x, y in xy]
    weights = (1, 4, 6, 4, 1)
    smooth = [(sum(wx*wy*at(gray, x+i-2, y+j-2)
                   for i, wx in enumerate(weights) for j, wy in enumerate(weights)) + 128) // 256
              for x, y in xy]
    vectors = {p: sobel(smooth, *p) for p in xy}
    lengths = {p: math.hypot(*v) for p, v in vectors.items()}
    candidates = set()
    for (x, y), (dx, dy) in vectors.items():
        angle = math.atan2(dy, dx)
        axis = math.floor(4*angle/math.pi + 0.5) % 4
        u, v = ((1, 0), (1, 1), (0, 1), (-1, 1))[axis]
        m = lengths[x, y]
        if (m >= low and m > lengths.get((x-u, y-v), 0)
                and m >= lengths.get((x+u, y+v), 0)):
            candidates.add((x, y))
    stack = [p for p in candidates if lengths[p] >= high]
    kept = set()
    while stack:
        p = stack.pop()
        if p in candidates and p not in kept:
            kept.add(p)
            stack.extend(neighbors(*p, 8))
    return pixels(raw), pixels([255 if p in kept else 0 for p in xy])


def neighbors(x, y, conn):
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            if (dx or dy) and (conn == 8 or not (dx and dy)):
                yield x+dx, y+dy


def flood(w, h, mask, conn):
    labels = {}
    regions = []
    for y in range(h):
        for x in range(w):
            if (x, y) not in mask or (x, y) in labels:
                continue
            region = set()
            regions.append(region)
            stack = [(x, y)]
            while stack:
                p = stack.pop()
                if p in mask and p not in labels:
                    labels[p] = len(regions)
                    region.add(p)
                    stack.extend(neighbors(*p, conn))
    return tuple(labels.get((x, y), 0) for y in range(h) for x in range(w)), regions


def q16(n, d):
    if d < 0:
        n, d = -n, -d
    return (65536*n + d//2) // d


def check_hull(read, points, area):
    def chain(vertices):
        result = []
        for u, v in vertices:
            while len(result) > 1:
                (x, y), (a, b) = result[-2:]
                if (a-x)*(v-y) > (b-y)*(u-x):
                    break
                result.pop()
            result.append((u, v))
        return result[:-1]

    vertices = sorted(set(points))
    expected = chain(vertices) + chain(reversed(vertices))
    count, twice, perimeter, solidity = read("4q")
    got = [read("2I") for _ in range(count)]
    start = got.index(expected[0])
    assert got[start:] + got[:start] == expected, ("convex hull", points, got, expected)
    segments = list(zip(got, got[1:] + got[:1]))
    assert twice == sum(x*v-y*u for (x, y), (u, v) in segments)
    assert perimeter == sum(round(65536*math.dist(a, b)) for a, b in segments)
    assert solidity == q16(2*abs(area), twice)


def check_shapes(read, w, h, mask, conn, count, loops):
    labels, regions = flood(w, h, mask, conn)
    assert count == len(regions) and read(f"{w*h}I") == labels, "labels"
    bg = {(x, y) for y in range(h) for x in range(w)} - mask
    _, voids = flood(w, h, bg, 12-conn)
    holes = sum(not any(x in (0, w-1) or y in (0, h-1) for x, y in void) for void in voids)
    assert loops == len(regions) + holes, ("loop count", loops, holes)
    boundary = set()
    for label, region in enumerate(regions, 1):
        xs, ys = zip(*region)
        area = len(region)
        perimeter = 0
        for x, y in region:
            vertices = [(x, y), (x+1, y), (x+1, y+1), (x, y+1)]
            for a, b in zip(vertices, vertices[1:] + vertices[:1]):
                if (label, b, a) in boundary:
                    boundary.remove((label, b, a))
                    perimeter -= 1
                else:
                    boundary.add((label, a, b))
                    perimeter += 1
        want = (min(xs), min(ys), max(xs)-min(xs)+1, max(ys)-min(ys)+1,
                area, perimeter, sum(xs), sum(ys), q16(sum(xs), area), q16(sum(ys), area))
        got = read("10q")
        assert got == want, ("stats", label, got, want)
    totals = Counter()
    exteriors = []
    starts = []
    for _ in range(loops):
        label, size, area, length, left, top, width, height, cx, cy = read("10q")
        points = [read("2I") for _ in range(size)]
        assert size >= 4
        xs, ys = zip(*points)
        assert (min(xs), min(ys), max(xs)-min(xs), max(ys)-min(ys)) == (left, top, width, height)
        starts.append((ys[0], xs[0]))
        assert starts[-1] == min(zip(ys, xs)), "loop start"
        area2 = mx = my = steps = 0
        directions = []
        for (x, y), (u, v) in zip(points, points[1:] + points[:1]):
            cross = x*v - y*u
            area2 += cross
            mx += (x+u)*cross
            my += (y+v)*cross
            assert (x == u) != (y == v), "non-axial or empty segment"
            n = abs(u-x) + abs(v-y)
            dx, dy = (u-x)//n, (v-y)//n
            directions.append((dx, dy))
            steps += n
            for _ in range(n):
                boundary.remove((label, (x, y), (x+dx, y+dy)))
                x, y = x+dx, y+dy
        assert all(a != b for a, b in zip(directions, directions[1:] + directions[:1]))
        assert length == steps and 2*area == area2
        assert (cx, cy) == (q16(mx, 3*area2), q16(my, 3*area2)), "centroid"
        check_hull(read, points, area)
        totals[label] += area
        if area > 0:
            exteriors.append(label)
    assert not boundary and starts == sorted(starts)
    assert sorted(exteriors) == list(range(1, count+1))
    assert [totals[k+1] for k in range(count)] == list(map(len, regions))


def hough(mask, votes, limit):
    if len(mask) < votes:
        return []
    bins = Counter()
    for theta in range(180):
        angle = math.radians(theta)
        cs, sn = math.cos(angle), math.sin(angle)
        for x, y in mask:
            dot = x*cs + y*sn
            rho = math.floor(abs(dot) + 0.5 + 1e-10)
            bins[theta, -rho if dot < 0 else rho] += 1

    def rank(angle, distance):
        if not 0 <= angle < 180:
            angle, distance = angle % 180, -distance
        return -bins[angle, distance], angle, distance

    peaks = []
    for (theta, rho), n in bins.items():
        if n >= votes and rank(theta, rho) == min(
            rank(theta+dt, rho+dr) for dt in (-1, 0, 1) for dr in (-1, 0, 1)
        ):
            peaks.append((-n, theta, rho))
    return [(r, t, -v) for v, t, r in sorted(peaks)[:limit]]


def masks(side):
    n = side*side
    for mask in range(1 << n):
        rgba = b"".join(bytes((255*((mask >> k) & 1),)*3 + (17*k,)) for k in range(n))
        for conn in (4, 8):
            yield (side, side, 0, 128, 1, conn, n+1, 4), rgba


def frames():
    # Cover all local border, saddle, bridge and one-cell hole configurations.
    yield from masks(3)
    rng = random.Random(21749)
    sizes = [(1, 1), (1, 47), (41, 1), (2, 19), (17, 2), (31, 29)]
    sizes += [(rng.randrange(1, 22), rng.randrange(1, 19)) for _ in range(80)]
    for w, h in sizes:
        low, high = sorted((rng.randrange(256), rng.randrange(256)))
        yield (w, h, low, high, rng.randrange(256), rng.choice((4, 8)),
               rng.randint(1, 10), rng.choice((1, 2, 5, 23, 1000))), rng.randbytes(w*h*4)


def verify(probe, cases):
    packed = b"".join(struct.pack("<9q", *params, 0) + rgba for params, rgba in cases)
    result = subprocess.run([probe], input=packed, stdout=subprocess.PIPE, check=True, timeout=60)
    output = BytesIO(result.stdout)

    def read(fmt):
        return struct.unpack("<"+fmt, output.read(struct.calcsize("<"+fmt)))

    for index, (params, rgba) in enumerate(cases):
        w, h, low, high, threshold, conn, votes, limit = params
        gray = luma(rgba)
        mask = {(k % w, k // w) for k, v in enumerate(gray) if v >= threshold}
        try:
            sobel, canny = gradients(w, h, gray, rgba, low, high)
            assert output.read(4*w*h) == sobel, "Sobel"
            assert output.read(4*w*h) == canny, "Canny"
            count, loops, nlines = read("3q")
            check_shapes(read, w, h, mask, conn, count, loops)
            lines = [read("3q") for _ in range(nlines)]
            want = hough(mask, votes, limit)
            assert lines == want, ("Hough", lines, want)
        except Exception as error:
            raise AssertionError(f"case {index} {params} mask {sorted(mask)}") from error
    assert output.read() == b""


def benchmark(probe, samples):
    w, h = 1280, 720
    dark, bright = bytes([20]*3 + [255]), bytes([210]*3 + [255])
    stripe = dark*16 + bright*48 + dark*16
    tile = (dark*80*20 + stripe*40 + dark*80*20)
    rgba = b"".join(tile[320*y:320*(y+1)]*16 for y in range(80))*9
    frame = struct.pack("<9q", w, h, 50, 150, 127, 8, 200, 64, 1) + rgba
    result = subprocess.run([probe], input=frame*(samples+1), stdout=subprocess.PIPE,
                            check=True, timeout=120)
    rows = list(struct.iter_unpack("<8q", result.stdout))
    assert len(rows) == samples+1
    assert all(row[5:7] == (144, 144) and row[7] > 0 for row in rows)
    print(f"  1280x720, 144 rectangles, median of {samples} samples after warm-up")
    labels = ("Sobel", "Canny", "components", "contours from labels", "Hough on Canny")
    for name, column in zip(labels, zip(*rows[1:])):
        print(f"  {name:<21} {median(column)/1e6:8.3f} ms")


def limits(test):
    def bound_memory():
        resource.setrlimit(resource.RLIMIT_AS, (64 << 20, 64 << 20))

    subprocess.run([test, "low-memory"], preexec_fn=bound_memory, check=True, timeout=30)
    subprocess.run([test], check=True, timeout=180)
    print("  passed 40 MP axes, allocation caps and 64 MiB address space recovery")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pipeline", choices=("ir", "direct"), default="ir")
    parser.add_argument("--bench", type=int, default=0, metavar="SAMPLES")
    parser.add_argument("--limits", action="store_true", help="also test 40 MP and memory failures")
    parser.add_argument("--exhaustive", action="store_true", help="also check every 4x4 mask")
    args = parser.parse_args()
    if not 0 <= args.bench <= 50:
        parser.error("--bench must be between 0 and 50")
    WORK.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(dir=WORK) as tmp:
        def compile_test(stem):
            binary = Path(tmp)/stem
            subprocess.run([COMPILER, "--native-pipeline", args.pipeline,
                            ROOT/f"tests/image/{stem}.flex", "-o", binary], check=True)
            return binary

        subprocess.run([compile_test("edges")], check=True, timeout=30)
        probe = compile_test("edges-probe")
        cases = list(frames())
        verify(probe, cases)
        print(f"{args.pipeline} passed native fixtures and {len(cases)} independent reference cases")
        if args.bench:
            benchmark(probe, args.bench)
        if args.limits:
            limits(compile_test("edges-limits"))
        if args.exhaustive:
            corpus = masks(4)
            while batch := list(islice(corpus, 2048)):
                verify(probe, batch)
            print("  passed all 65,536 4x4 masks for both connectivities")


if __name__ == "__main__":
    main()
