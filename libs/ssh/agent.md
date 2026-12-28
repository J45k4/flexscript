# Local Ed25519 agent signing

Import `"ssh/agent.flex"` on Linux x86-64 or [ARM64](arm64.md). The [client](agent.flex)
opens one nonblocking, close-on-exec Unix stream per call. It uses Linux
system calls and [native Ed25519](../crypto/curve25519.flex). The agent
keeps the private key. The library takes an explicit socket path and never
starts a process, loads a private key or forwards an agent connection.
The [CLI](cli.md#login) can read `SSH_AUTH_SOCK` when you opt into agent login.

For configured agent login with Ed25519, ECDSA P-256, RSA SHA-2 or user
certificates, use [`ssh_auth_config_agent`](identity.md#local-agent).
The two calls below expose raw Ed25519 keys and signatures.

| Call | Successful output |
| --- | --- |
| `ssh_agent_identity(path,index,pub_out,timeout_ms)` | 32 raw public-key bytes. Index 0 selects the first plain `ssh-ed25519` identity in the agent's list. Other algorithms and certificates do not count. |
| `ssh_agent_sign(path,pub,msg,n,sig_out,timeout_ms)` | 64 raw signature bytes for exactly the supplied 32-byte public key and the `n` message bytes. |

Both functions return 1 on success. A zero result leaves the output
unchanged. Check that result before using any output, even when reusing
a buffer that previously held a valid key or signature.

Use a trusted socket path and authorize the key independently when its
identity matters. A list index can change between calls. This example
checks the selected key against a caller-provided pin before signing.

```flex
import "ssh/agent.flex";

fn sign_pinned(path,pinned,msg,n,sig) {
    let pub=cr_alloc(32);
    if !pub {return 0;}
    let ok=ssh_agent_identity(path,0,pub,3000)
        && crypto_equal(pub,pinned,32)
        && ssh_agent_sign(path,pub,msg,n,sig,3000);
    cr_free(pub,32);
    return ok;
}
```

## Input and trust boundaries

* Pass an explicit, nonempty, NUL-terminated filesystem path of at most
  107 bytes before the terminator. Abstract sockets are unsupported. The
  caller controls path resolution and must trust the endpoint with the
  message. Signature verification cannot establish who owns the socket or
  whether the endpoint relays requests elsewhere.
* Keep all inputs readable and stable during the call. Supply a separate
  writable output of the indicated size. The client checks span arithmetic
  and rejects output overlap with any input. Native pointer checks cannot
  establish that memory is mapped. For an empty message, `msg=0,n=0` is valid.
* Each operation has one monotonic deadline. Supply 1 through 2147483647
  milliseconds. Short transfers and interruptions keep the same deadline.
  A full local listen queue can fail immediately. A result that misses the
  deadline is discarded. Scheduling, local CPU work and cleanup can delay
  return. A timeout cannot cancel an agent operation already submitted.
* Identity replies allow at most 2048 entries and 262144 body bytes. The
  client checks every key and comment envelope and rejects trailing data
  in that frame. Other key types are opaque after the algorithm name.
  The selected point must pass strict Ed25519 validation.
* A signing request allows 0 through 262080 message bytes. The request
  uses a plain Ed25519 key blob and zero flags. The client validates the
  input point, checks the exact 88-byte reply envelope, then verifies the
  signature over the original message with the requested key before copying
  it out. Scratch buffers are wiped on release. There is no session binding,
  key management, fallback to another key, or forwarding support.

## Reproduce the checks

Run from the repository root with a current compiler. The native tests
use guard pages and an unnamed Unix socketpair to test truncated frames,
blocked reads and writes, EOF and disconnected peers. The optional Python test
uses only the standard library, `ssh-agent`, `ssh-add` and `ssh-keygen`.
It creates a private directory, fresh foreground agent and disposable keys,
then verifies the raw signatures with OpenSSH. Scripted local sockets test
fragmentation, malformed frames, wrong keys and messages, and a slow peer.

```sh
set -e
export FLEXSCRIPT_LIB="$PWD/libs"
compiler=${FLEXSCRIPT:-build/orbit/flexscript}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for pipeline in ir direct; do
    "$compiler" --native-pipeline "$pipeline" libs/ssh/tests/agent.flex -o "$tmp/agent"
    env -i "$tmp/agent"
done
"$compiler" verify libs/ssh/proofs/agent.flex --no-trusted
python3 tests/ssh/agent.py "$compiler"
```

The [source contracts](proofs/agent.flex) check production helpers for
deadline arithmetic, transfer progress, frame sizes, SSH strings, identity
count and index bounds, the algorithm name, key and signature envelopes,
signing request fields and conditional output copies. Some memory checks
use disjoint model addresses with arbitrary contents. Native tests exercise
the complete path and list scans. The proofs leave the full client, OS
calls, compiler and Ed25519 implementation outside their scope.
