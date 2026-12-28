# Git SSH source checks

Run from the root of the checkout with a current Flexscript compiler.

```sh
export FLEXSCRIPT_LIB="$PWD/libs"
build/stage2 verify libs/git/proofs/ssh.flex --no-trusted \
    --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
```

[ssh.flex](ssh.flex) calls the executable URL, channel and wire helpers
used by [Git over SSH](../ssh.md). The checker verifies the following
properties under the stated memory and argument requirements.

* Each quoted byte is either copied or emitted as a complete four-byte
  escape. The operation reserves space for the final quote and leaves
  the model buffer unchanged on rejection. A truncated percent escape
  requires no input reads.
* Four symbolic bytes determine a flush, a bounded packet payload or an
  error. A positive payload reconstructs every hexadecimal header digit
  after adding the header length. The terminating byte fits before the
  SSH read buffer. Partial reads cannot advance past a packet boundary.
* Adjacent ref bytes cannot form forbidden separators, parent traversal
  or a reflog expression. A push status of the wrong length cannot read
  either input. For a 16-byte destination the entire reply must equal
  `ok ` followed by precisely those bytes.
* An SSH session with a verified handshake signature and pending host
  trust cannot use either configured login API. A successful exit value
  requires a live authenticated session with a recorded zero status.

Some roots use fixed, disjoint model addresses with arbitrary byte
contents. These are source-level checks of the named operations. They
do not establish full protocol correctness, pack validity, operating
system behavior or properties of generated machine code. The separate
[SSH checks](../../ssh/proofs/README.md) and [interoperability tests](../ssh.md#library-and-tests)
cover other parts of the implementation.
