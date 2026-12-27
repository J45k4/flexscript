# FlexScript

The [native Linux x86-64 compiler](docs/native-elf.md) emits position-independent
executables with separate code and data pages, a non-executable stack,
stack guards and full RELRO for dynamic programs.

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
