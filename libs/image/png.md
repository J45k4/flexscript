# PNG

The native PNG codec is ordinary Flexscript. For PNG alone, import
[png.flex](png.flex) with a path relative to the importing file. The image
library also exposes `image_decode` and `image_encode_png`. Both operations
work with `image_context_scalar()`.

## Decode

`im_decode_png(c,p,n)` borrows the encoded bytes and returns an owned,
straight-alpha RGBA8 image. Release it with `image_free`. On failure the
return value is zero and `image_error(c)` describes the error.

The reader handles all PNG color and depth combinations, including packed
grayscale and indexed samples, partial palette alpha, grayscale and truecolor
transparency keys, 16-bit channels, all five filters and Adam7. It compares
transparency keys at the source precision and rounds 16-bit samples to the
nearest 8-bit value. RGB values survive even when alpha is zero.

The reader decodes the default image. It skips unrelated ancillary data,
including animation frames and color profiles. It applies no gamma or ICC
transforms. Use the separate orientation API to inspect or apply EXIF.

The decoder checks chunk bounds and CRCs, critical chunk and transparency
ordering, zlib headers, stored and Huffman-coded DEFLATE blocks, distance
history and Adler-32. The pass geometry
determines the exact inflate size before decompression. Each nonempty pass
starts with a fresh filter history. Extra compressed data, scanline bytes
or trailing data after IEND are errors.

## Encode

`image_encode_png(c,image)` borrows the image and returns an independent,
non-interlaced RGBA8 PNG blob with dimensions and length. Release it with
`image_blob_free`. The encoder selects row filters by signed residual cost,
then searches a 32 KiB LZ77 history. It prices fixed and dynamic Huffman
codes and stored blocks, including the tree or padding overhead, and writes
the smallest option per block. It emits IHDR, IDAT and IEND only.

Both entry points enforce 40 million pixels and 64 MiB of encoded data.
The decoder holds at most nine filtered bytes per pixel and joins fragmented
IDAT data in a separate buffer. The encoder holds at most five filtered bytes
per pixel plus a bounded compressed buffer. All scratch space is per call.

## Verification

```sh
python3 tests/image/png.py --large
```

The suite builds both native pipelines under `build/image-png/`, using
`build/orbit/flexscript` or `FLEX_COMPILER`. Python zlib and Pillow serve
as independent test oracles. The driver places input at a read-only page
boundary and checks ownership after releasing the source. Omit `--large`
to skip the memory-intensive limit checks, or pass `--pipeline ir` or
`--pipeline direct` to test one pipeline. Use `--lowering-mode reference`
to run the portable Flexscript bodies of the byte primitives.
