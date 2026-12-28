# Delayed SSH compression

The [native packet codec](compress.flex) implements the streaming zlib
format used by `zlib@openssh.com`. It imports the SSH byte helpers and
uses no foreign library, shell command or runtime code generation. A peer
can send stored, fixed Huffman or dynamic Huffman DEFLATE blocks.

## Transport contract

Each negotiated direction owns a separate `sz_new()` context. A zero
return means allocation failed. Install a fresh stream when that direction
switches keys, including on rekey. Send and receive USERAUTH_SUCCESS
without compression. Begin compressing the very next payload in an
enabled direction. After authentication, a rekey's NEWKEYS still travels
under the old settings.

| Call | Effect |
| --- | --- |
| `sz_encode(z,input,n,out,cap)` | Compress one complete SSH payload, including its message type, before adding padding and sealing the packet. |
| `sz_decode(z,input,n,out,cap)` | Expand one authenticated, unpadded payload before inspecting its message type. |
| `sz_free(z)` | Wipe and release the stream and its entire history. A zero handle is safe. |

The encode and decode calls return a positive output byte count on success
and `-1` on failure. Use two disjoint buffers, separate from the context, with
`n` and `cap` each in 1 through 262144. The caller supplies live memory
of those sizes. Pointer arithmetic alone cannot check that memory is
mapped. An operation may have written a prefix on error. Discard its
output and end the connection. Continuing with a reset or uncompressed
packet would desynchronize the peer.

The [transport](stream.flex) imposes its own smaller limits. Allow up
to 32 bytes of expansion for incompressible data including the first
zlib header. The encoded payload must still fit the 262124-byte input
limit of [packet framing](packet.flex). Each codec context occupies
98368 bytes and retains at most the last 32768 plaintext bytes. It
borrows packet buffers only for the duration of a call. Compression
can reveal information through wire lengths when unrelated data share
a history. Leave it disabled where that would expose sensitive data.

## Packet boundaries

The [encoder](compress-deflate.flex) writes the [RFC 1950](https://www.rfc-editor.org/rfc/rfc1950)
header once. A three-byte hash nominates a recent match in the retained
history or current input. The encoder compares the candidate bytes and
emits a fixed Huffman code for a literal or a length and distance. It
falls back to stored blocks of at most 65535 bytes when they take less
space. Every packet ends with an empty stored block (`Z_SYNC_FLUSH`).
The history survives the flush. SSH discards the stream at a key change
or disconnect without sending a final block or Adler-32 trailer.

The [decoder](compress-inflate.flex) accepts that sync marker and the
`Z_PARTIAL_FLUSH` used by OpenSSH. A partial flush adds a ten-bit empty
fixed block and transmits only whole bytes. The current packet contains
the entire three-bit header and zero through seven bits of the end code.
The decoder records how many zeros are still due and checks them at
the start of the next packet. It requires the data blocks themselves to
be complete. An invalid header, unsupported dictionary, final block,
invalid code tree, out-of-window reference, missing flush, empty output
or output beyond capacity fails the packet.

## Checks

Run from the repository root with a current compiler and Python 3.9 or later.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-build/stage2}
python3 -B tests/ssh/compress.py "$compiler"
"$compiler" verify libs/ssh/proofs/compress.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
```

The [native tests](tests/compress.flex) put inaccessible pages immediately
after packet buffers. The [Python peer](../../tests/ssh/compress.py)
builds the direct and IR binaries, decodes their streams with Python
zlib and supplies independently compressed packets. It also checks
all eight partial-flush alignments, a 15-bit Huffman code, a distance
of 32768, exact capacities, malformed inputs and failure handling.

The [source contracts](proofs/compress.flex) check disjoint spans,
direction selection, header policy, ring splits, stored-block sizes,
match admission and a single forward copy step at an arbitrary offset.
They also check bounded lookahead, field writes and reads at all eight
alignments, the fixed Huffman alphabet, every match length and distance,
the code-length permutation and the partial-flush boundary rules.
The complete parser, composition with SSH authentication, compiler output,
timing and physical erasure remain outside those proofs.
