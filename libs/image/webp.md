# WebP in Flexscript

Import [webp.flex](webp.flex) on its own or use the image library for
format detection and orientation. The codec uses integer Flexscript and
works with `image_context_scalar()`. It needs no runtime codec libraries
or external processes.

## Decode

`im_decode_webp(c,p,n)` borrows a complete RIFF WebP byte span and returns
an owned, straight-alpha RGBA8 image. Release it with `image_free`. The
reader checks parent chunk bounds, padding, frame geometry and the coded
dimensions before decoding. It ignores bytes beyond the declared RIFF
size. EXIF orientation is a separate image operation.

The VP8L reader implements all four inverse transforms and all 14
predictors, packed palettes, spatial Huffman groups, the color cache and
overlapping LZ77 copies. It decodes the alpha samples even if the lossless
header's alpha hint is clear. VP8 frames can carry raw or VP8L-compressed
`ALPH` data with any of the four filters.

For animation, the result is the first displayed canvas. The decoder
positions the first `ANMF` rectangle on black, treating the optional
background color as a display hint. Uncovered pixels are transparent
for animations with alpha and opaque for RGB-only animations. Source-over
and replacement give the same visible result on this initial canvas.
Later frames receive structural checks only. The API does not provide
playback or ICC color conversion.

## Encode

`image_encode_webp(c,image,quality)` borrows the image and returns an
independently owned RIFF WebP blob. It retains the source dimensions and
requested quality. Release it with `image_blob_free`. A failed operation
returns zero and sets `image_error(c)`.

- **Quality 0** writes a lossless VP8L still. All four bytes survive,
  including RGB under zero alpha. The encoder can pack a small palette or
  use spatial prediction and green subtraction. Two deterministic LZ77
  passes collect symbol frequencies and then emit canonical Huffman codes
  using one prefix group and an optional color cache.
- **Quality 1 through 100** writes a lossy VP8 still. Nonopaque pixels
  trigger an extended header and a separate lossless alpha plane. The
  encoder samples all four alpha filters and uses raw alpha when the
  compressed representation would be at least as large.

Both entry points enforce 40 million pixels and 64 MiB of encoded data.
VP8L permits up to 16384 pixels per side, VP8 up to 16383. VP8L decoding
uses the output plane for inverse transforms and limits auxiliary tables
and subimages to 128 MiB. Compressed alpha decoding needs a temporary
four-byte plane. The lossless encoder uses four bytes per pixel plus
640 KiB of scratch, in addition to the input and encoded buffers.

## Verification

```sh
python3 tests/image/webp.py --large
```

The suite builds both native pipelines using `build/orbit/flexscript`
or `FLEX_COMPILER`. Pillow serves as an independent test oracle. Hand-built
[RFC 9649](https://www.rfc-editor.org/rfc/rfc9649) streams exercise rare
prefix codes, cache and distance boundaries, transforms, alpha filtering
and animation offsets. The test driver places borrowed input immediately
before an inaccessible page and checks output after releasing the input
and context. Omit `--large` to skip the memory-intensive limit checks.
Use `--lowering-mode reference` to test the portable byte primitives.
