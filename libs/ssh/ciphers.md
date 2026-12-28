# SSH packet ciphers

The native client and server negotiate an authenticated cipher separately
for client-to-server and server-to-client packets. The client decides the
order. A Flexscript client offers these names in descending preference.

| SSH algorithm | Key bytes per direction | Packet length | Body alignment |
| --- | ---: | --- | ---: |
| `chacha20-poly1305@openssh.com` | 64 | Encrypted and authenticated | 8 |
| `aes256-gcm@openssh.com` | 32 | Clear and authenticated | 16 |
| `aes128-gcm@openssh.com` | 16 | Clear and authenticated | 16 |

All three add a 16-byte tag. They need no separate SSH MAC. The server
takes the first supported entry in each client list. The client picks its
highest-ranked entry from each server list. A malformed cipher list or a
direction with no common cipher terminates the exchange.

**ChaCha requires OpenSSH strict key exchange.** Both sides must advertise
the role-appropriate strict marker during the initial exchange. The peer's
KEXINIT must be its first packet. The connection retains strict mode on
rekey. If ChaCha wins either direction without strict mode, the connection
ends. A legacy peer must negotiate GCM in both directions. There is no
retry with a different cipher.

After a successful handshake, `ssh_cipher_tx(s)` and `ssh_cipher_rx(s)`
return the static, NUL-terminated algorithm names for local sends and
receives. They return 0 for a null session, a failed session or an
incomplete initial exchange. Query them again after rekey to see the new
choices. As with other session calls, serialize access and stop using the
session after `ssh_close(s)`.

## Key changes and packet limits

[Key exchange](kex.flex) uses the [SSH key expansion rule](https://www.rfc-editor.org/rfc/rfc4253#section-7.2).
A and C supply the client-to-server IV and key, B and D the reverse.
ChaCha needs a second SHA-256 digest for each 64-byte key. It is
`HASH(K || H || first_digest)`. The [exchange method](hybrid.md) encodes
K as an SSH string for ML-KEM with X25519 or an SSH mpint for classical
X25519. Both peers retain the initial session ID. Each direction
sends or receives NEWKEYS using its old key, then switches independently.
A strict exchange resets each sequence when that direction switches.
Any negotiated [compression stream](compress.md) also starts fresh for
that direction and stays inactive until user authentication completes.

[OpenSSH ChaCha](chacha.flex) uses the first 32 key bytes for the packet
body and the last 32 for the four-byte length. Each key uses the SSH
packet sequence as an eight-byte big-endian nonce. The native IETF
ChaCha primitive takes a 12-byte nonce, so the first four bytes hold
the zero high word of the original ChaCha block counter. Block zero of
the body key supplies the one-time Poly1305 key. Payload encryption
starts at block one. Standalone Poly1305 covers the encrypted length
followed by the encrypted body, with no extra AEAD length fields.

[AES-GCM](packet.flex) uses a 12-byte IV with a fixed four-byte prefix
and a big-endian 64-bit invocation counter. It authenticates the
four-byte clear length as additional data. Decryption for every cipher
checks the entire tag before exposing the padding length or message.

The [reader](stream.flex) bounds the unauthenticated length before
reading the remaining bytes. The maximum body is 262144 bytes. With
length and tag the maximum wire packet is 262164 bytes. Authentication,
framing or I/O failure ends the connection. A sealed packet consumes
its nonce even when the subsequent socket write fails.

[Automatic rekey](transport.flex) checks each direction after login.
The default thresholds are 1 GiB of wire bytes, 8388608 packets, one hour
and the final 65536 values of the relevant counter. A queued packet or
the final channel's close handshake may postpone a local exchange.
A direction refuses a new protected packet once it has reached 2 GiB or
16777216 packets under one key. It also refuses the final counter value
before wrap. The byte thresholds are checked between packets, so the last
accepted packet may cross a threshold.

## Verification

The [packet](proofs/packet.flex), [exchange](proofs/kex.flex) and
[transport](proofs/transport.flex) source contracts check framing and
counter bounds, the ChaCha nonce bytes and length mask, cipher preference
steps, directional key installation and rekey thresholds. These checks cover
selected properties. They do not prove the full protocol, cryptographic
security, timing, generated machine code or physical erasure.

[Native packet tests](tests/packet.flex) include known answers, replay,
tampering and authenticated invalid padding. [Transport tests](tests/transport.flex)
split packets at every header, body and tag boundary. [Negotiation tests](tests/kex.flex)
check malformed offers and both preference orders. [Native peers](tests/ciphers.flex)
switch live sessions through all nine directional pairs with each side
taking a turn as the ordinary production negotiator. Legacy sessions
retain their sequence numbers across GCM rekeys and reject a subsequent
ChaCha offer. The
[OpenSSH test](../../tests/ssh/ciphers.py) independently checks 256 key
schedules and forces each cipher with a 32 KiB peer rekey limit. It
requires successful binary transfer, repeated NEWKEYS in both directions
and rejection of an AES-CTR-only offer. Both compiler pipelines run
with disposable identities on IPv4 loopback.

Run from the repository root as an unprivileged user with a current
compiler, Python 3, `ssh-keygen`, `ssh` and `sshd` installed.

```sh
python3 -B tests/ssh/ciphers.py build/stage2
```
