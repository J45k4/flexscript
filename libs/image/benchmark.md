# Native image preview benchmark

On 2026-12-26 the complete Flexscript preview ran at **0.79× the speed of
GDK Pixbuf 2.44.8** across eight matched successful cases (geometric mean).
Flexscript won one case, the 64×64 pattern. Resizing large images was
2.19–2.68× as fast in the matched set. Decoding those inputs took longer
and accounted for much of the full-preview difference.

This measures the Linux x86-64 CPU implementation with native Flexscript
PNG, JPEG and WebP codecs and the optional x86 resize and orientation
kernels. Earlier measurements using external codec adapters describe a
different implementation and fixture set. The test machine used an Intel
Core i7-8700K at a nominal 3.70 GHz. The [raw report](benchmark-results.json)
includes platform details, compiler and driver hashes, fixture hashes,
individual samples, sizes, quality settings and errors.

| Input | Flexscript preview ms | GDK preview ms | Preview ratio | Resize ratio | Decode ratio |
| --- | ---: | ---: | ---: | ---: | ---: |
| Procedural texture PNG | 223.85 | 124.24 | 0.56× | 2.61× | 0.46× |
| Procedural texture JPEG | 173.08 | 89.32 | 0.52× | 2.62× | 0.36× |
| Procedural texture WebP | 364.05 | 207.34 | 0.57× | 2.66× | 0.52× |
| Procedural desktop RGBA PNG | 64.54 | 52.12 | 0.81× | 2.19× | 0.44× |
| Portrait JPEG with EXIF 6 | 206.74 | 118.52 | 0.57× | 2.68× | 0.36× |
| Small transparent PNG | 20.64 | 12.31 | 0.60× | 0.39× | 0.76× |
| Small JPEG | 13.37 | 6.92 | 0.52× | 0.84× | 0.66× |
| RGBA test pattern PNG | 0.24 | 1.57 | 6.59× | 0.27× | 7.18× |

Ratios divide GDK time by Flexscript time, so values above one favor
Flexscript. The resize stage includes allocation, output RGBA conversion
and release. Inputs that already fit measure an owned copy in the resize
test. The complete preview skips resizing for those images.

## Reproduce

From the repository root with a local compiler, Python, Pillow, a C
compiler, pkg-config and GDK Pixbuf development files, run the following
command. The comparison adapter and reference libraries are benchmark-only.

```sh
nice -n 15 python3 scripts/benchmark-image.py --compiler build/orbit/flexscript \
    --samples 5 --rounds 5 --report build/image/benchmark-results.json
```

The [benchmark](../../scripts/benchmark-image.py) builds both paths, pins
execution to one CPU, feeds the same bytes to both in the same process,
warms each path and alternates backend order across five paired samples of
five operations. Medians include allocation and release. Fixture generation
and disk reads are outside the timed regions. The optimized GDK
[adapter](../../tests/image/reference.c) uses an in-memory JPEG encoder
and counts the cost of packing RGB to preserve colors.

Both paths decode, apply EXIF orientation, fit within 1536 pixels and try
JPEG qualities 85, 70 and 50 under a 512 KiB limit. Only successful pairs
with the same quality enter the aggregate. Decoded matched previews
differed by at most 1.74 RGB RMSE on a 0–255 scale. The deterministic
textures, geometry, text, small images, transparency, rotated portrait
and noise cases cover specific operations. Results may differ on other
workloads, hardware and codec builds.

## Byte budget

The 2048×1536 incompressible image fit at quality 50 with Flexscript and
exceeded the budget with GDK. The resize filters give different
high-frequency results. The 1536×1536 noise image needed no resize and
both paths rejected it after three attempts. The raw report includes both
cases and excludes them from the aggregate.
