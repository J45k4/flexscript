# Windows x64

The compiler emits PE32+ console executables directly from Flexscript source.
Once you have a Windows compiler, you can build and run applications from
PowerShell without WSL, Node.js, a C compiler or a separate linker.

```powershell
.\build\flexscript.exe examples\hello.flex -o build\hello.exe
.\build\hello.exe
```

The example prints `Hello from native Flexscript!`. Windows is the default
on a Windows host. You can also select `--target windows-x86_64` explicitly
on Linux or Windows. Select `--target linux-x86_64` to build a Linux ELF.
The [target profile](platforms.md) determines the format independently of the filename.

## Building the compiler

From the checkout root, use a Windows compiler built from a revision with
Windows support. The default seed is `build\flexscript.exe`.

```powershell
.\scripts\build-windows.ps1
# Or supply another seed
.\scripts\build-windows.ps1 -Compiler C:\tools\flexscript.exe
```

For the first build from the published 0.4.0 compiler, use its
[verified Linux x86-64 binary](upgrade.md#installing-040) in WSL. Supply
its Linux path, for example if installed at `/usr/local/bin/flexscript`.

```powershell
.\scripts\build-windows.ps1 -Distribution Ubuntu -LinuxCompiler /usr/local/bin/flexscript
```

The script uses the Linux compiler to build a cross compiler from this
checkout, then creates the first Windows compiler. Subsequent stages run
natively on Windows. The script compares stages 2 and 3 byte for byte
and runs [the Windows tests](../scripts/test-windows.ps1) before replacing
`build\flexscript.exe`. To rerun the tests use `.\scripts\test-windows.ps1`.

To cross-compile from a Linux checkout without PowerShell, run these
commands with the verified 0.4.0 compiler on your PATH.

```sh
mkdir -p build
flexscript compiler/main.flex -o build/flex-cross
build/flex-cross --target windows-x86_64 compiler/main.flex -o build/flexscript.exe
build/flex-cross --target windows-x86_64 examples/hello.flex -o build/hello.exe
```

The compiler links [the Windows runtime](../platform/windows/runtime.flex)
from the SDK during compilation. Keep the compiler in the checkout's
`build` directory, or set `$env:FLEXSCRIPT_LIB` to the absolute path of
the checkout's `libs` directory. The runtime belongs in the sibling
`platform/windows` directory. The resulting application includes the
runtime code and does not need the checkout or the compiler to run.

## Graphics

Run the [SDL installer](../scripts/install-windows-graphics.ps1) once
from the checkout. It downloads the x64 SDL2 and SDL2_ttf release archives,
checks their SHA-256 hashes and extracts the DLLs and readmes into `build`.

```powershell
.\scripts\install-windows-graphics.ps1
.\build\flexscript.exe examples\gui\window.flex -o build\gui-window.exe
.\build\gui-window.exe
```

Use the arrow keys to move the square, click to change its color and
press Escape to quit. When distributing the program, keep `SDL2.dll`
beside the executable and include `SDL2_ttf.dll` if it uses text.
[The GUI guide](gui.md#windows-x64) covers input, the canvas and OpenGL.
For 3D, use [the retained engine](render.md#building-a-3d-application)
with `ENGINE_AUTO`. The window can present through OpenGL 4.5 or the
software canvas while Vulkan renders the scene. Offscreen rendering
can run without SDL.
The older `gfx_open` API supports device 0 through a hidden SDL window.

Build the Meridian orrery example and run it interactively or capture a PNG.

```powershell
.\build\flexscript.exe examples\render\orrery.flex -o build\orrery.exe
.\build\orrery.exe --live
.\build\orrery.exe --capture build\meridian.png
```

### Vulkan ray tracing

Install the GPU vendor's current Windows driver. The engine loads
`vulkan-1.dll` at runtime and ships its SPIR-V programs. No Vulkan SDK,
shader compiler or vendor-specific kernel bundle is needed to run them.
The [device requirements](../libs/engine/README.md#interactive-ray-tracing)
include Vulkan 1.2, hardware ray queries and acceleration structures.

Use `ENGINE_AUTO`, a perspective camera and both `ENGINE_SHADOW` and
`ENGINE_POST`. After `engine_render(e)`, check `engine_preview_method(e)`
for `ENGINE_RAY_TRACED`. Use `engine_preview_reason_name(e)` to diagnose
a raster fallback. After `engine_photo` or `engine_expose` with
`ENGINE_AUTO` samples, check `engine_photo_method(e)` for
`ENGINE_PATH_TRACED`. The Vulkan path supports scalar and texture alpha
and [refractive glass](../libs/engine/README.md#refractive-glass). The
[glass study](../examples/render/glass.flex) saves a photo and a refined
preview and reports the method used for each.

```powershell
.\build\flexscript.exe examples\render\glass.flex -o build\glass.exe
.\build\glass.exe glass.png preview.png
```

`engine_backend(e)` reports the presentation device. Requesting
`ENGINE_GL` or `ENGINE_SOFTWARE` explicitly pins the rasterizer. The
Windows ray tracer uses Vulkan. Direct3D 12 / DXR would require another
renderer adapter.

## Networking

[The socket adapter](../platform/windows/sockets.flex) uses Winsock 2
for IPv4 and IPv6 TCP, UDP, nonblocking I/O and socket polling. The
existing [TCP API](../lib/net.flex) keeps its descriptor interface.
Use `tcp_listen`, `tcp_accept` and `tcp_connect`, then `tcp_read`,
`tcp_write` and `tcp_close`. The [loopback test](../tests/windows/net.flex)
shows both TCP and UDP. The runtime has 1,024 socket slots. Polling is
for sockets only. Unix sockets, `socketpair`, `sendmsg` and `recvmsg`
are unsupported. Use nonblocking sockets for `MSG_DONTWAIT`.

The [native HTTPS client](../libs/https/README.md) uses the Windows
resolver and a [snapshot of trusted roots](../libs/tls/trust.md#windows-discovery).
It needs no OpenSSL DLLs. You can also supply a trusted PEM or DER file
with `--ca`. The separate [asynchronous HTTP client](../libs/http/README.md)
uses OpenSSL 3 for HTTPS. Place `libssl-3-x64.dll` and `libcrypto-3-x64.dll`
beside that application and configure an OpenSSL CA bundle if needed.
[WebSocket](../libs/websocket/README.md) upgrades use libcrypto.

```powershell
.\build\flexscript.exe tools\flexhttps.flex -o build\flexhttps.exe
.\build\flexhttps.exe --help
.\build\flexscript.exe examples\http-client.flex -o build\http-client.exe
```

## Threads

The [thread library](../libs/thread/README.md) supports worker creation,
joining, 64-bit results, atomics and mutexes. Windows manages the worker
stack. Contended mutexes use `WaitOnAddress` on Windows 8 and later.
Keep GUI calls on the main thread.

```powershell
.\build\flexscript.exe examples\thread\counter.flex -o build\counter.exe
.\build\counter.exe
$LASTEXITCODE
```

Two threads increment a shared counter under a mutex. The example
returns zero after verifying a total of 20,000.

## Tests

Run `.\scripts\test-windows.ps1` for compiler, thread, loopback and
offscreen rendering tests. The [offscreen test](../tests/windows/rays.flex)
checks the preview and photo, including fallback on machines without a
compatible tracer. Use `-Rays` to require both Vulkan methods and run the
[shared renderer suite](../tests/render/engine.flex), including alpha
blending, glass optics, coloured shadows, incremental scene updates and
recovery. This works without SDL.
Use `-OpenGL` on a desktop to check WGL, canvas composition and PNG
readback. The flags can be used separately or together.

```powershell
.\scripts\test-windows.ps1 -Rays
.\scripts\test-windows.ps1 -Rays -OpenGL
```

SDL tests run when both DLLs are in `build`. Use `-Graphics` to require
them or `-OpenGL` to require WGL too. Set `SDL_VIDEODRIVER=dummy` in a
headless test environment to exercise the canvas without WGL. This setting
does not disable Vulkan.

## Calling Windows DLLs

```flex
fn main() {
    let kernel = ffi_open("kernel32.dll");
    if !kernel { return 1; }
    let pid = ffi_symbol(kernel, "GetCurrentProcessId");
    if !pid { return 2; }
    return ffi_call_u32(pid, 0, 0, 0, 0, 0, 0) == 0;
}
```

`ffi_open` and `ffi_symbol` use `LoadLibraryA` and `GetProcAddress`.
The `ffi_call`, `ffi_call_i32` and `ffi_call_u32` adapters pass six
integer or pointer arguments using the Microsoft x64 ABI. Fill unused
slots with zero. The first four go in RCX, RDX, R8 and R9 and the last
two follow 32 bytes of home space on the stack. The adapters also clear
two trailing slots used for optional null arguments by the runtime.
`native_callback` accepts a six-word Flexscript function. Floating-point
arguments, structures by value and exception unwinding across these
frames are unsupported.

## Runtime and limits

- Both `main()` and `main(argc, argv)` work. The runtime converts the
  Windows command line and environment to UTF-8. A null pointer ends
  each vector. The low 32 bits of the return value become the exit code.
- The [PE writer](../compiler/backends/windows-image.flex) separates
  executable code, read-only imports and writable data. Startup initializes
  a random stack guard and protects its page as read-only. The target uses
  raw addresses. Linux checked mode and seccomp are unavailable.
- `alloc(n)` uses `VirtualAlloc`. Release the entire allocation with
  `syscall(11, address, n, 0, 0, 0, 0)`. Partial unmapping is unsupported.
- For compatibility with existing sources, `syscall` recognizes Linux
  x86-64 operation numbers. The adapter supports synchronous
  reads and writes (0, 1), file open/close (2, 3), basic stat data (4–6),
  seek (8), PID (39), exit (60, 231), flush (74), truncate (77),
  current directory (79), rename and unlink (82, 87), the executable
  path via `/proc/self/exe` (89), clocks (228), sleep (35), random
  bytes (318) and a subset of openat and fstatat (257, 262).
  File paths are UTF-8. Directory-relative asset reads use one component
  at a time and reject reparse points.
  Windows permissions apply. Mode changes (90, 91) are no-ops.
  Unsupported operations return `-38`.
- Use ordinary `.flex` source. The Windows host supports interpreted
  `run` for basic programs. Project commands `build` and `test`, the JIT,
  the release updater and the Wayland backend still require Linux.
