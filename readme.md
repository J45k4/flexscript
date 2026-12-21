# FlexScript

The [native RDNA4 renderer](libs/render/path/README.md) runs ordinary
Flexscript scenes in a game or as a path-traced film. Start with
[one small scene](examples/orbit/minimal.flex), [Periapsis and its flight
game](examples/orbit/README.md), or [Tidekeeper's fluid simulation](examples/tide/README.md).
All three run without opening an editor.

See [function lowering hooks](docs/lowering.md) for explicit symbol bindings,
native SSE2 float arithmetic, portable fallbacks and reference mode.

The optional [optimizing CPU kernel backend](docs/cpu-kernels.md) emits C++17
from validated word IR, then uses Clang for native register allocation.
