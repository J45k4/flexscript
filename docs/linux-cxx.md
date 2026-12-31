# Optimized Linux applications

The `linux-cxx` target emits a complete C++17 translation unit from Flexscript's resolved native word IR. Clang can inline across the application and its libraries, optimize loops and allocate registers. Keep application logic in the original Flexscript sources. Generated C++ is a disposable build artifact.

Use a compiler built from this checkout. On little-endian Linux x86-64, a typical release build is

```sh
build/flex --target linux-cxx main.flex -o build/app.cpp
clang++ -std=c++17 -O3 -fno-fast-math -ffp-contract=off -fno-math-errno \
  build/app.cpp -ldl -o build/app
build/app
```

The normal ELF pipeline is quicker to build. Use this ahead-of-time target when runtime matters enough to justify the extra compile. For a restricted shared library exporting `kernel`, use [CPU kernels](cpu-kernels.md).

## Program contract

- The entry point is `main()` or `main(argc,argv)`. Compilation uses the native x86-64 lowering registrations. `--lowering-mode reference` selects the library bodies. `--native-pipeline` selects an ELF emitter and cannot be combined with this target.
- Word operations use 64-bit wrapping arithmetic, signed division and comparison, masked shifts and unaligned byte copies for word loads and stores. Invalid signed division traps. The host can report a different fatal signal from an ELF compiled directly.
- Each literal has writable, NUL-terminated storage. `--native-literals shared` explicitly allows equal literals to alias. Only functions reachable by calls or escaped callback addresses are emitted unless `--native-link all` is used.
- Floating-point operations use the existing CPU backend's canonical word conversions. Keep contraction, fast math, flush-to-zero and denormals-as-zero disabled. The program initializes MXCSR to `0x1f80`.
- The host shim uses Linux system calls with raw negative error returns, anonymous memory mappings, the system dynamic linker and the six-word System V callback ABI. Medium mappings (64 KiB to 1 MiB) use `MAP_POPULATE`. Smaller and larger requests remain demand-paged.
- Atomic operations use naturally aligned addresses and sequential consistency. A [native thread](../libs/thread/README.md) runs on its supplied stack with the same restrictions as the ELF target. A raw clone worker has no separate libc thread-local storage. Use pthreads for workers that need the C library.
- This is native code for trusted programs. It has process privileges, raw pointers and FFI. Compile and run untrusted source only in an appropriately restricted environment.

## Generating a macOS application

The experimental `macos-cxx` target reuses the whole-program C++17 emitter.
Run the first command on a Linux or Windows build host. On the Mac, keep
the [Darwin adapter](../platform/macos/runtime.hpp) under `platform/macos`
relative to the project root and use Apple Clang.

```sh
build/stage2 --target macos-cxx examples/hello.flex -o build/hello.cpp
clang++ -std=c++17 -iquote . -O2 -fno-fast-math -ffp-contract=off build/hello.cpp -o build/hello
build/hello
```

The adapter covers the file, memory, clock, integer FFI and socket operations
used by [Laituri 09](https://github.com/J45k4/gameslop/tree/master/laituri09#macos).
Apple Clang selects the CPU when it compiles the generated source. On Apple
silicon, the image library uses scalar kernels and the SDK uses its native
ARM64 trampoline for calls with extended argument lists. Intel Macs can
still use x86 image kernels when the CPU and memory permissions allow it.
Regenerate the C++ source with the updated compiler before rebuilding an
older application for Apple silicon.

Unsupported system calls return `-ENOSYS`.
Linux clone threads, the Linux JIT and a native macOS compiler bootstrap
are outside this subset. Use `-iquote` so the checkout's `VERSION` file
cannot hide the standard library's `<version>` on a case-insensitive volume.

## Tests

```sh
FLEX_COMPILER="$PWD/build/flex" python3 scripts/test-linux-cxx.py
FLEX_COMPILER="$PWD/build/flex" python3 scripts/test-native-pipeline.py
```

The Linux C++ test compiles matching native and C++ programs, then checks results against independent expected exit codes and output bytes. It covers globals, recursion, strings, callbacks, floating-point normalization, host calls, invalid options and multi-threaded atomic updates. Set `CXX=g++` to exercise GCC.
