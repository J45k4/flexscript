# Flexscript libraries

New multi-module libraries live in their own subdirectory here. Existing
low-level adapters in `lib/` remain available and can be imported directly.

- [`agent`](agent/README.md) runs resumable model and tool loops for Responses
  and Chat Completions, with host-controlled transport, permissions and storage.
  The optional [Codex backend](agent/codex/README.md) supports verified
  WebSockets and streaming HTTPS.
- [`cad`](cad/README.md) provides headless constructive geometry, STL export,
  assembly evaluation and sampled motion.
- [`json`](json/README.md): bounded, nonfatal JSON parsing and encoding with
  exact number text, duplicate-key rejection and a nesting bound.
- [`autotune`](autotune/README.md): native Flexscript kernel generators, compute
  sweeps, correctness checks and GPU benchmark reports.
- [`ml`](ml/README.md): tensors, reverse-mode autodiff, neural-network layers,
  optimizers and optional CUDA kernels, implemented in ordinary Flexscript.
- [`compress`](compress/README.md): native Zstd-compatible streaming decoding
  and fast encoding, with standard-format interoperability.
- [`crypto`](crypto/README.md) provides native hashes, key derivation,
  authenticated encryption, signatures, key exchange, and an opt-in TLS 1.3
  client and server. Includes verification contracts and test vectors.
- [`fido`](fido/README.md) provides native USB FIDO2 enrollment, PIN and
  biometric verification, WebAuthn, SSH and Git security keys, passwordless
  application login and release approvals.
- [`ssh`](ssh/README.md) provides a native SSH-2 client and embedded server,
  the [flexssh CLI](ssh/cli.md), [hybrid exchange](ssh/hybrid.md), OpenSSH
  certificates, multi-factor login, multi-hop routing, persistent sharing,
  forwarding and resumable SFTP on Linux x86-64 and ARM64.
- [`git`](git/README.md): native Git client library and `flexgit` CLI with pure
  Flexscript SHA-1, zlib/DEFLATE, packfiles, index, Myers diff, 3-way merge,
  and SSH, Smart HTTP(S) and local transports. The [static Git client](git/ssh.md)
  supports SSH and local repositories.
- [`tls`](tls/README.md) connects to TLS 1.2 and 1.3 servers with native
  certificate verification, system CA discovery, SNI and ALPN.
- [`https`](https/README.md) and [`http2`](http2/README.md) provide
  HTTPS requests and multiplexed HTTP/2 sessions entirely in Flexscript.
  The [flexhttps CLI](../tools/flexhttps.flex) uses the same libraries.
- The [native HTTPS listener](https/server.md) serves HTTP/1.1 and HTTP/2
  over [TLS 1.2 and 1.3](tls/server.md). It supports SNI, ALPN, client
  certificates, session resumption and bounded concurrent connections.
- [`http`](http/README.md) provides native HTTP/HTTPS requests, incremental
  streaming, deadlines and cancellation with verified OpenSSL TLS.
  [`http/server.flex`](../docs/web-services.md#http-and-monolith) accepts
  bounded loopback requests and supports retained connections.
- [`auth` and `oauth`](../docs/web-services.md#authentication-and-oauth)
  handle credentials, rate limits, passkeys, PKCE and token rotation.
- [`mcp`](../docs/web-services.md#mcp-tools) handles JSON-RPC, tool
  registration, argument validation and scope checks.
- [Monolith sync](../docs/web-services.md#optimistic-updates-and-offline-sync)
  provides optional optimistic updates, a persistent browser queue and
  transactionally stored FlexDB receipts.
- [`encoding` and `datetime`](../docs/web-services.md#encoding-and-time)
  handle binary and URI encoding, calendar arithmetic, time zones and intervals.
- [`websocket`](websocket/README.md): native RFC 6455 framing and upgrades, with
  incremental client/server codecs and verified TCP/TLS/mTLS stream helpers.
- [`webrtc`](webrtc/README.md) connects browser peers over ordered, unordered
  or lossy binary data channels. Applications choose how to exchange invites.
- [`video`](video/README.md) reads MP4, M4A and MOV and [encodes and decodes](video/export.md)
  H.264, HEVC and AAC-LC. It supports queued recording, [live fragmented MP4
  and instant replay](video/streaming.md), Annex B and QuickTime movies.
  Optional RDNA kernels [encode GPU surfaces](video/rdna-encode.md)
  and [play video on textures](video/README.md#rdna-video-textures).
- [`image`](image/README.md): owned RGBA images, EXIF orientation, alpha-correct
  area/linear resizing, bounded previews and native PNG/JPEG/WebP codecs.
  Includes filters, vision, tracking, learned restoration and segmentation,
  optical flow, stabilization, interpolation and optional RDNA texture processing.
- [`unicode`](unicode/README.md): strict UTF-8, paragraph bidirectional layout and
  Unicode extended grapheme segmentation/default line-break opportunities in
  Flexscript, with pinned property data and conformance tests.
- [`physics`](physics/README.md): a portable rigid-body engine with shared native,
  WebAssembly, HIP and direct AMD RDNA solver source. Its [articulated links](physics/README.md#articulated-links) are shared by games and robotics.
- [`robotics`](robotics/README.md) provides contact-driven tool travel and sampled
  tool pose queries over a physics world.
- [`game`](../docs/game.md) provides fixed-step gameplay, character sweeps,
  [humanoid ragdolls](../docs/game.md#humanoid-ragdolls) for Flexscript and
  SetaScript, input, audio, multiplayer helpers and scene batches.
- [`engine`](engine/README.md) is the default for 3D applications. It retains
  the scene and manages visibility, hardware instancing, physically based
  lighting and device fallback on native and browser targets.
- [`render`](render/README.md): native meshes, cameras, custom shader materials,
  depth passes, textures and shared SetaScript water/atmosphere shaders.
- [`monolith`](monolith/README.md): native web apps with keyed HTML/SSE updates,
  bundled browser assets, and optional SQLite persistence and schema tooling.
  [Route and record permissions](../docs/web-services.md#route-and-record-permissions)
  support protected native callbacks, named scopes and per-resource roles.
- [`test`](test/README.md): self-hosted unit/integration testing assertions,
  subprocess/filesystem helpers, and the `flextest` test runner.

Named imports such as `import "monolith";` resolve through the compiler's source
library installation or `FLEXSCRIPT_LIB`. See [installation and named imports](../docs/monolith.md#install-source-libraries).
