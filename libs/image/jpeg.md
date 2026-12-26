# JPEG in Flexscript

Import `jpeg.flex` for the standalone codec or `image` for format detection,
orientation, resizing and previews. The codec uses integer Flexscript
operations and owns its working memory for the duration of a call.
`image_context_scalar()` suffices for both encoding and decoding.

- `im_decode_jpeg(c,p,n)` reads a borrowed byte span. It returns an opaque
  RGBA8 image with the stored dimensions. Release it with `image_free`.
- `image_encode_jpeg(c,image,quality)` accepts integer quality 1 through 100.
  It reads RGB even when alpha is zero and returns a baseline JFIF blob with
  4:2:0 sampling. Release it with `image_blob_free`. The blob retains its
  width, height, quality and encoded byte count.
- A failed call returns zero and sets `image_error(c)`. Successful results
  remain valid after freeing the input and context.

## Supported streams

The decoder reads Huffman-coded 8-bit sequential and progressive DCT JPEG
(SOF0, SOF1 and SOF2). It handles grayscale, RGB, YCbCr, inverted Adobe CMYK
and YCCK. It supports interleaved and separate scans, optimized Huffman
tables, restart intervals, 8-bit and 16-bit quantizers, spectral selection
and successive approximation. Sequential camera frames that omit every DHT
use the standard Annex K tables. The decoder uses centered interpolation for
common 2:1 subsampling and replication for very narrow channels and larger
ratios. EXIF orientation is a separate image operation.

Arithmetic coding, lossless JPEG, hierarchical frames, deferred image
height, higher sample precision and ICC color management are unsupported.
The encoder writes fresh JFIF metadata and uses the Annex K quantization
and Huffman tables with quality-dependent quantizer scaling.

## Bounds and verification

The image API limits input and output to 64 MiB and frames to 40 megapixels.
Each JPEG dimension must fit in 16 bits. Sequential decoding writes padded
sample planes directly. Progressive decoding keeps two bytes per coefficient
and releases each coefficient plane once transformed. The encoder processes
one 16×16 region at a time and grows the owned blob up to the encoded limit.

Run both native compiler pipelines from the repository root with
`python3 tests/image/jpeg.py`. The driver uses a read-only input buffer
followed by an inaccessible page. Pillow checks decoded pixels and encoded
scans at all 100 quality levels. When installed, `cjpeg` and FFmpeg supply
additional interoperability cases. These programs are test dependencies
only. Set `FLEX_COMPILER` to override the default `build/orbit/flexscript`.
