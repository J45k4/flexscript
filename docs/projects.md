# Building and testing a Flexscript project

Run these commands from the directory containing `flexscript.json`.
Install [Flexscript 0.3.0 and its matching source libraries](upgrade.md#installing-030)
for the project commands and test runner. A source checkout also supplies
`tools/flextest.flex`. Inspect unfamiliar projects before building or testing
them, since manifests can run local preparation and link commands.

```sh
flexscript build
flexscript test --list
flexscript test -v
flexscript test --filter smoke tests/io.flex
flexscript build --target wasm32
```

For example, save this as `flexscript.json` next to `main.flex`.

```json
{
  "output": "build",
  "targets": {
    "native": {"source": "main.flex", "output": "hello"},
    "wasm32": {"backend": "wasm32", "source": "main.flex", "output": "web/hello.wasm"}
  },
  "test": {"root": "tests", "target": "native", "timeout": 30000}
}
```

With `fn main() {return 0;}` in `main.flex`, the first command builds
`build/hello`. To try the test command, put a zero-argument function such
as `fn test_smoke() {ft_eq(2+2,4,"sum");return 0;}` in `tests/io.flex`.
The runner supplies the standard test library. A project containing only
tests can use an empty JSON object.

## Compiler and local libraries

The invoked compiler builds the project by default. To require a particular
compiler version, set `"compiler": {"version": "0.3.0"}`. The driver checks
the selected compiler's `--version` before compiling. It never downloads
a compiler or packages.

Use `"dependencies": {"mathlib": "vendor/mathlib"}` to make
`vendor/mathlib/vector.flex` available as `import "mathlib/vector.flex";`.
Paths are local directories relative to the project root or absolute paths.
Names must be single path components without a leading dot. They cannot
replace existing SDK directories.
Dependencies are linked into a private copy of the libraries for this build.
`FLEXSCRIPT_LIB` selects an explicit SDK library root. Run `flexscript --print-sdk`
to locate the parent directory containing `libs/` and `tools/`. This command
also works outside a project and never runs preparation hooks. A WebAssembly build
applies the SDK's `platform/wasm` overlay in a separate directory so native
targets keep their original imports.

A project pinned to a source revision can provide a toolchain setup command,
for example `"compiler": {"prepare": ["bash", "tools/sdk.sh", "sdk.rev"]}`.
The driver appends two absolute paths, the persistent output directory and
a temporary SDK path. The command must create the latter with an executable
`flexscript` and a `libs/` directory, plus `lib/`, `tools/flextest.flex` and
`platform/wasm/` as needed. The setup command owns revision selection and
caching. Use a runner with `--default-root` and `--plan-file` support.

For 3D projects, use [`import "engine";`](render.md#building-a-3d-application)
with `ENGINE_AUTO` by default. Keep one scene description across targets.
The WebAssembly overlay selects the portable engine entry point. Ship the
[canvas adapter](../libs/engine/web.js) with its siblings `webgl.js`,
`webgpu.js`, `web-fps.js`, `web-rays.js` and `rays.wgsl` in one directory. The
[offline example packer](../examples/render/page.flex) embeds these files.
[Meridian](../libs/engine/README.md#run-meridian) shows
the native and browser entry points.

## Targets

The default target is `native`. Select a named target with `--target NAME`
or `--target=NAME`. `FLEXSCRIPT_BUILD_TARGET` changes the default and the
target selected by `test.target`. An explicit build target takes precedence.

- `source` and `output` describe one compilation. Source paths are relative
  to the project or use `@lib/` for the selected SDK. All product paths are
  relative to the top-level `output` directory, which defaults to `build`.
  Use ordinary path components without absolute paths, `.` or `..`.
- `backend` is a compiler target such as `wasm32`, `linux-cxx` or
  `rdna-gfx1201`. Its default is native compilation. Native targets may
  specify `pipeline`, for example `"direct"` or `"ir"`. Otherwise the driver
  honors `FLEXSCRIPT_NATIVE_PIPELINE` when set.
- `wasmMaxPages` sets the memory limit of a `wasm32` target in 64 KiB pages.
  The default is 16,384 pages (1 GiB). Choose an integer from 1 through
  32,767. The module and its allocator enforce the same limit.
- `dependsOn` lists other target names. They build in dependency order once
  per invocation. Cycles, unknown targets and duplicate products fail the
  build. A target may group dependencies without compiling another source.
- `kernels` maps each output filename to a kernel source. For example,
  `{"backend":"rdna-gfx1201","kernels":{"gpu/filter.hsaco":"src/filter.flex"}}`
  compiles an offline GPU object. The build does not require a GPU.
- `assets` maps output paths to local files or directories. For example,
  `"assets": {"web": "static"}` copies the contents of `static/` into `web/`.
  Use regular files and directories. Asset symlinks are rejected.
- `link` invokes a linker with the compiler output, staged destination and
  previous destination as trailing arguments. `after` runs after compilation
  and linking with the staged output as its final argument.

Commands are nonempty argument arrays and run from the project root without
shell interpolation. Review a project's `prepare`, `link` and `after` commands
before building it. Even listing tests can run SDK setup. The driver stages
products privately and publishes each file by rename after the requested
targets succeed. A compiler or hook failure keeps the last successful build.

## Test selection

`flexscript test` defaults to `tests/`. `test.root` changes that directory.
Explicit file and directory arguments take precedence. Options such as
`--filter`, `--mode`, `--json`, `--timeout`, `-x` and `-v` go to `flextest`.
The timeout is in milliseconds per file. `--list` prints the selected suites
without building application targets. `--keep-temp` preserves runner files.

Set `test.target` to build a prerequisite before running tests. Additional
targets can be limited to specific suites using, for example,
`"requires": {"wasm32": ["tests/browser.flex"]}` inside `test`.
The driver asks `flextest` for the filtered plan before selecting those
targets. Tests inherit `FLEX_COMPILER`, `FLEXSCRIPT_LIB` and `FLEXTEST` for
the selected compiler, host libraries and test runner.
