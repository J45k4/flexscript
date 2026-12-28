# SSH key exchange

Both the Flexscript client and embedded server implement
`mlkem768x25519-sha256` and `curve25519-sha256`. The client offers them
in that order by default. This lets a peer that supports only the
classical method select X25519. To **require the hybrid** on new
connections, set just that method.

```sshconfig
Host work
    KexAlgorithms mlkem768x25519-sha256
    StrictHostKeyChecking yes
```

```sh
flexssh -G work
flexssh -v -S none -oKexAlgorithms=mlkem768x25519-sha256 work uname -a
```

`-G` reports the local policy without connecting. `-v` reports the signed
host key, selected exchange, ciphers and active compression. `-S none`
requests a fresh connection. A shared connection uses the master's
negotiated algorithms and trust decision. Apply the desired policy
separately to each gateway and to the destination.

## Negotiation and authentication

The [negotiator](algorithms.flex) ranks common algorithms in the client's
order. `KexAlgorithms` and `HostKeyAlgorithms` accept complete ordered lists
of implemented names. Unknown names, duplicate local entries, empty items,
and a missing common method fail. A failure during an exchange ends the
connection. There is no second attempt with a different algorithm.

A client can restrict host authentication independently to any of the
[eight supported names](hostkey.md#wire-representation). The default offers
OpenSSH host certificates first, then ordinary keys. Each group prefers
Ed25519, ECDSA P-256, RSA SHA-512 and RSA SHA-256, in that order. The
embedded server offers an ordinary Ed25519 host key. A raw Ed25519 pin
in `ssh_connect_pinned` restricts the proposal to that format.

The hybrid covers **key establishment**. Server authentication and client
signatures still use classical algorithms. Require a matching [host key
or CA](hosts.md) before login. In particular a signed certificate from an
unknown CA cannot be accepted interactively. A rekey requires the same
server key or certificate bytes and preserves the initial signed session ID.

## Bytes on the wire

The [hybrid implementation](hybrid.flex) uses the [FIPS 203 ML-KEM-768
module](../crypto/mlkem.md) and [X25519](../crypto/curve25519-x.flex).
The SSH string lengths below exclude the four-byte big-endian prefix.

| SSH field | Hybrid contents | Length |
| --- | --- | ---: |
| Client share `Q_C` | ML-KEM encapsulation key followed by the client's X25519 public key | 1216 |
| Server share `Q_S` | ML-KEM ciphertext followed by the server's X25519 public key | 1120 |
| Derived secret `K` | SHA-256 of the 32-byte ML-KEM secret followed by the 32-byte X25519 result | 32 |

The shares require exact lengths. Both roles reject all-zero X25519 results.
ML-KEM uses implicit rejection. A ciphertext mismatch produces a substitute
secret, so the caller still needs the exchange signature and host trust.

The [exchange hash](kex.flex) includes both identification strings, both
KEXINIT payloads, the entire host blob, both shares and the encoded secret.
The hybrid encodes the digest as an SSH string, preserving every leading
zero and high bit. The classical exchange uses two 32-byte shares and a
positive mpint for K. Each method uses that same encoding during
[key expansion](ciphers.md#key-changes-and-packet-limits). The KEX
workspace is wiped when the exchange finishes or fails.

For embedders, `ssh_kex(s)` reports the latest completed exchange.
`ssh_host_algorithm(s)` reports the initial signed host algorithm.
Both return a borrowed static name or 0 before completion or after
failure. The [connection API](README.md#connection-and-authentication)
accepts a resolved configuration or explicit algorithm lists. The client
copies its preferences into the session before negotiation.

## Verification

The [source contracts](proofs/hybrid.flex) check share lengths, workspace
separation, all 32 encoded secret bytes, selection steps, host evidence
bounds, directional compression gates and the behavior of negotiated
algorithm getters after a failure. With signature verification supplied
as an input, they check equality of every byte of the 51-byte Ed25519
and 104-byte P-256 blobs during rekey. They also check rejection of a
different length for all key types. Full equality for variable-length
RSA keys and certificates remains outside the [proof scope](proofs/README.md).

The [native tests](tests/hybrid.flex) exercise both roles, policy rejection,
component combination and rekey continuity. An [independent calculation](../../tests/ssh/transcript.py)
checks transcripts and the key schedule with both roles, initial exchange
and rekey, leading zeros and high bits. A [live test](../../tests/ssh/algorithms.py)
checks OpenSSH's negotiated methods and repeated NEWKEYS with compressed
binary data. Older OpenSSH versions run the classical cases and the native
pair still exercises the hybrid method.

```sh
python3 -B tests/ssh/transcript.py build/stage2
python3 -B tests/ssh/algorithms.py build/stage2
```
