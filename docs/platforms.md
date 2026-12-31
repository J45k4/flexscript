# Compiler targets and desktop platforms

The [compiler host](../compiler/host.flex) is the OS running the compiler.
It determines how to interpret paths, which commands can run and which
native target to use by default. An explicit `--target` selects the output
independently of the filename. For example, on Linux you can run

```sh
build/stage2 --target windows-x86_64 examples/hello.flex -o build/hello.exe
```

On Windows the same compiler sources can produce a Linux executable.
The source path still uses Windows syntax.

```powershell
.\build\flexscript.exe --target linux-x86_64 examples\hello.flex -o build\hello
```

## What a target selects

[Program profiles](../compiler/program-target.flex) are compiled into
Flexscript. A profile selects an emitter, an image format, the foreign
calling convention and OS services. The compiler accepts named combinations.
The separate `--platform` option supplies source modules that implement
frontend imports. It does not register a compiler target.

| Target | Emitter | Output | Foreign ABI | Services |
| --- | --- | --- | --- | --- |
| `linux-x86_64` | x86-64 | ELF PIE | System V | Linux |
| `windows-x86_64` | x86-64 | PE32+ | Microsoft x64 | Win32 |
| `baremetal-x86_64` | x86-64 | Flat Multiboot image | System V | Freestanding |
| `linux-arm64` or `aarch64` | AArch64 | ELF PIE | AAPCS64 | Linux |
| `android-arm64` | AArch64 | ELF relocatable object | AAPCS64 | Android host |
| `linux-cxx`, `macos-cxx` | C++17 | Source | Host C++ compiler | Linux or macOS |

These are code generation choices. A program still needs the target's
supported APIs. For example, checked native execution is available for
Linux x86-64 and ARM64. WebAssembly, microcontrollers, shaders and device
kernels keep their own target drivers.

## Adding a desktop target

1. Register a named combination in `program_select`. Check options in
   `program_validate` and `program_validate_source`. Route the resolved
   program to its emitter in `program_finish`. The two desktop x64 targets share
   [instruction selection](../compiler/backends/x86-code.flex) and the
   [source IR pipeline](../compiler/native-ir.flex).
2. Select the image writer in the [x64 driver](../compiler/backends/x86_64.flex).
   [ELF](../compiler/backends/elf-x86_64.flex) and
   [PE](../compiler/backends/windows-image.flex) share data and relocation
   records. The writer owns headers, imports, alignment and page permissions.
3. Implement foreign calls and callbacks in the
   [ABI adapter](../compiler/backends/x86-abi.flex). Internal Flexscript
   calls use the same word stack on x64. Test register and stack arguments,
   alignment, return extension, stack probes and descriptor calls.
4. Bind startup, allocation, system calls and exit in the OS adapter.
   [Linux](../compiler/backends/linux-x86_64.flex) uses direct system calls.
   [Windows](../compiler/backends/windows-x86_64.flex) links an
   [SDK runtime](../platform/windows/runtime.flex). The
   [runtime linker](../compiler/program-runtime.flex) keeps its startup
   root in both reachable-code pipelines. Only change the host adapter
   when the compiler itself will run on the new OS.
5. Add the running program's OS query to [host detection](../lib/platform/host.flex)
   and choose window, font and GPU adapters in
   [desktop policy](../lib/platform/desktop.flex). A loader name permits a
   probe. A usable driver and device must still satisfy the renderer's
   requirements. Return zero for unsupported adapters.

## Testing the boundaries

On Linux x64, run the [platform suite](../scripts/test-platforms.flex)
from the checkout root. It inspects PE imports and permissions, runs the
ELF service and callback fixture, and checks other image formats.

```sh
build/stage2 scripts/test-platforms.flex -o build/test-platforms
build/test-platforms build/stage2
```

Run the [Windows tests](windows.md#tests) on Windows to exercise PE startup,
the Win32 runtime, reverse cross-compilation and rendering. The
[desktop policy checks](../tests/render/desktop.flex) also run without a GPU.
Use [the engine's method queries](../libs/engine/README.md#interactive-ray-tracing)
to verify what actually rendered a frame.
