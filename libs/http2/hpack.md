# HPACK for the native HTTP/2 client

[The codec](hpack.flex) implements [RFC 7541](https://www.rfc-editor.org/rfc/rfc7541)
in Flexscript. Its only import outside this directory is the native byte and
allocation helpers in [crypto/common.flex](../crypto/common.flex). The codec
does no I/O and loads no external libraries. The client owns framing, HTTP
field validation, stream state and TLS.

## Receiving a block

Use one decoder per connection and direction. Supply complete blocks in wire
order, including blocks for streams whose contents the client will discard.
A later block on another stream can reference an earlier field.

| Call | Contract |
| --- | --- |
| `hpack_new(limit)` | Returns a handle or zero. The initial and maximum dynamic table size is `limit` bytes, from 0 through 65,536. The web client uses 4,096. |
| `hpack_decode(h, block, n)` | Returns 1 for a complete block, including an empty one. Returns 0 on any failure. The input may be released immediately after the call. |
| `hpack_count(h)` | Number of fields from the last successful block, or zero before decoding or after failure. |
| `hpack_name(h, i)`, `hpack_value(h, i)` | Read-only pointers into the decoder, valid until the next decode or free. Indices start at zero and preserve field order and duplicates. |
| `hpack_name_size(h, i)`, `hpack_value_size(h, i)` | Byte lengths excluding the added NUL terminators. All four accessors return zero for an invalid index. |
| `hpack_free(h)` | Wipes and releases the allocation. Accepts zero and returns zero. |

Use the lengths even though both strings have trailing NULs. HPACK carries
arbitrary octets, including embedded NULs and empty names. The HTTP/2 layer
must validate field names, values, pseudo-header order and other message
semantics. The decoder exposes field contents for a client consuming them
locally. A forwarding implementation would also need to preserve the
never-indexed indication.

**On decode failure, close the connection and release the decoder.** Failure
hides partial output and permanently disables that decoder. An earlier
representation in the failed block may already have changed the table.

## Sending fields

`hpack_encode_field(out, cap, name, nn, value, vn, sensitive)` returns the
number of bytes written, or `-1` on error. Concatenate the returned byte
ranges to build a request. The caller tracks the aggregate field count and
list size, including any smaller limits advertised by the peer.
The HTTP/2 client prefixes each block with a zero-size table update
(`0x20`) so it also honors reductions of the peer's table limit.

The encoder uses an exact static index when possible. Otherwise it emits
a literal without indexing, using a static name index if available. A
nonzero `sensitive` forces the never-indexed literal representation even
for an exact static match. Authorization, Proxy-Authorization, Cookie and
Set-Cookie receive this treatment automatically, ignoring ASCII case.
Mark any other application secrets explicitly. Strings are sent raw and
the encoder maintains no dynamic table.

The encoder checks field size, capacity and overlap before writing. Native
callers must supply live readable input spans and a writable output span.
The written output must be disjoint from both input spans. A zero-length
input can use a null pointer. The decoder input must be disjoint from the
decoder allocation. Span arithmetic checks cannot validate a native mapping.

## Bounds and checks

* A compressed block is at most 262,144 bytes. A decoded list contains at
  most 256 fields and costs at most 65,536 bytes. Every field costs
  `32 + name_length + value_length`, including indexed fields. Encoding
  a single field enforces the same per-field charge.
* A decoder makes one allocation of
  `72000 + 8 * floor(limit / 32) + limit` bytes, or 77,120 bytes at
  the default table size and 153,920 bytes at the maximum. No per-block
  allocation is needed.
* Static indices are 1 through 61. Dynamic index 62 is the newest entry.
  The decoder supports all three literal representations as well as fully
  indexed fields. It copies each field into separate output storage before
  inserting it, so eviction cannot invalidate an earlier output or a name
  reused by the new field.
* The dynamic table uses circular buffers for descriptors and payloads.
  It evicts oldest entries first. An oversized insertion clears the table
  and still emits the field. Up to two size updates may precede the fields,
  smallest first, each within the configured maximum.
* The integer codec supports prefix widths 1 through 8, values through
  2,147,483,647 and at most five continuation bytes. It rejects truncation,
  overflow and longer encodings. String lengths must fit the remaining block.
* The [Huffman decoder](hpack-huffman.flex) uses the code ranges and
  octets from Appendix B. It checks output space before each octet, rejects
  a complete EOS symbol and permits only zero through seven trailing one
  bits forming an EOS prefix. Zeroes used for lookahead cannot complete
  a truncated code.

## Reproducing the checks

Run from the repository root with a built Flexscript compiler. Set
`FLEXSCRIPT` to select another compiler binary. Only the optional peer
exchange needs Python 3.9 or newer and the nghttp2 shared library.

```sh
set -eu
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-flexscript}
dir=build/https/hpack
mkdir -p "$dir"
for mode in direct ir; do
    "$compiler" --native-pipeline "$mode" libs/http2/tests/hpack.flex -o "$dir/test-$mode"
    "$dir/test-$mode"
    "$compiler" --native-pipeline "$mode" tests/https/hpack-peer.flex -o "$dir/peer-$mode"
done
python3 tests/https/hpack.py "$dir/peer-direct" "$dir/peer-ir"
"$compiler" verify libs/http2/proofs/hpack.flex --no-trusted --defer-memory-aliases \
    --circuit-gates=524287 --circuit-words=131072
```

[Native tests](tests/hpack.flex) cover Appendix C, truncated and malformed
representations, table wraparound, eviction, maximum counts and lengths,
binary fields and encoder capacity checks. The [peer test](../../tests/https/hpack.py)
compares both directions with nghttp2, including every static entry, all
256 Huffman octets at each bit alignment, privacy flags and a deterministic
sequence of 256 blocks with table size changes. Separate exchanges cover
decoder capacities from zero through 65,536 bytes.

[Source proofs](proofs/hpack.flex) check selected production routines for
integer round trips, short reads and writes, field prefix privacy, Huffman
lookahead and padding, list and table bounds, size update ordering and sticky
failure. These local contracts leave the complete decoding loops, table
contents, allocation and HTTP integration to separate tests.
