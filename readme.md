# FlexScript

On **Windows x64**, [build the native compiler](docs/windows.md) and run
`./build/flexscript.exe examples/hello.flex -o hello.exe` in PowerShell.
Windows is the default target there. On Linux, select
`--target windows-x86_64` to produce the same console executable.
Windows builds support [Vulkan ray tracing](docs/windows.md#vulkan-ray-tracing),
[networking](docs/windows.md#networking) and [threads](docs/windows.md#threads).
Run `.\scripts\install-windows-graphics.ps1` for the SDL window and font DLLs.
See [compiler targets and desktop platforms](docs/platforms.md) for the
host, output format, calling convention and renderer choices.

Use [project commands](docs/projects.md) to build native and WebAssembly
targets, compile GPU kernels and run tests from a `flexscript.json` file.

See [what changed in 0.4.0](docs/releases/0.4.0.md) and
[install the signed compiler and libraries](docs/upgrade.md#installing-040).
On 0.1.0 and later, `flexscript upgrade` updates the compiler alone. Use the
signed bundle for the new engine and matching libraries or to upgrade
from 0.0.8 or earlier.

The [native Linux x86-64 compiler](docs/native-elf.md) emits position-independent
executables with separate code and data pages, a non-executable stack,
stack guards and full RELRO for dynamic programs. [Linux ARM64](docs/arm64.md)
also supports static PIEs and stack guards. On either Linux target, opt into
[checked native execution](docs/native-safety.md) for per-object memory checks,
protected returns, restricted callbacks and explicit descriptor permissions.

Use [`import "tls";`](libs/tls/README.md) to connect to a TLS 1.2 or 1.3
server, or [`import "https";`](libs/https/README.md) to send HTTP/1.1 and
HTTP/2 requests. On Linux x86-64 the clients handle DNS and certificate
verification in Flexscript and run without shared libraries. To serve
HTTPS, use [`import "https/server.flex";`](libs/https/server.md) or
build the [server example](examples/https-server.flex). Try
[flexhttps](docs/networking.md#native-tls-and-https-clients) or the
[GET example](examples/https-get.flex). Both clients and servers are experimental.
See the [proof coverage and interoperability tests](libs/https/proofs/README.md).

Build [flexssh](libs/ssh/README.md#start-with-flexssh) from this checkout for
Linux x86-64 or [ARM64](libs/ssh/arm64.md). The experimental [SSH-2 client](libs/ssh/cli.md)
supports [hybrid key exchange](libs/ssh/hybrid.md), OpenSSH certificates,
multi-hop connections, persistent sharing, forwarding and resumable SFTP.
[flexgit](libs/git/ssh.md) uses the same native transport for SSH remotes.
The [source proofs](libs/ssh/proofs/README.md) cover selected properties.
Independent security review is still needed.

For 3D applications, start with [`import "engine";`](docs/render.md#building-a-3d-application).
The [Meridian orrery](libs/engine/README.md#run-meridian) uses one retained
scene for native and browser rendering, with instancing, physically based
materials, environment lighting, shadows and a software fallback. `ENGINE_AUTO`
selects [interactive ray tracing](libs/engine/README.md#interactive-ray-tracing)
on compatible Vulkan and WebGPU devices. In [Sunroom](examples/render/kitchen/README.md),
adjust the daylight and curtains or choose **Walk** to explore the kitchen
with the [first-person camera](docs/game.md#attach-a-first-person-camera).
[Laituri 09](https://github.com/J45k4/gameslop/tree/master/laituri09) combines the engine with five
arenas, solo and cooperative bot matches and direct TCP multiplayer.

The [native RDNA4 renderer](libs/render/path/README.md) runs ordinary
Flexscript scenes in a game or as a path-traced film. Start with
[one small scene](examples/orbit/minimal.flex), [Periapsis and its flight
game](examples/orbit/README.md), or [Tidekeeper's fluid simulation](examples/tide/README.md).
All three support headless rendering.

The [image library](libs/image/README.md) reads and writes PNG, JPEG and
WebP in Flexscript. Try the [image and video examples](examples/image/README.md)
for filters, vision, learned restoration and direct RDNA texture processing.

See [function lowering hooks](docs/lowering.md) for explicit symbol bindings,
native SSE2 float arithmetic, portable fallbacks and reference mode.

The optional [optimizing CPU kernel backend](docs/cpu-kernels.md) emits C++17
from validated word IR, then uses Clang for native register allocation.
