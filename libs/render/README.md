# Flexscript renderer

Start ordinary 3D applications with [`import "engine";`](../engine/README.md).
The retained engine uses this library's cameras, shaders and devices and
manages the scene graph, passes, instancing and asset lifetime. Use the
interfaces below when integrating a specialist renderer or a custom pass.

For the unified native **RDNA4** scene engine, import [rdna.flex](rdna.flex).
It shares geometry, lights, materials, animation and picking across the
[raster preview](raster/README.md) and [path tracer](path/README.md).
The [game and film](../../examples/orbit/README.md) use HSA for device
work and require no OpenGL context. The [minimal example](../../examples/orbit/minimal.flex)
uses just this API. Build the device modules alone with
`examples/orbit/build.sh build/rdna kernels`. A host can supply its own
window, pipe completed frames to an encoder or run headlessly.

[RDNA video textures](../video/README.md#rdna-video-textures) can stay bound
to a material in both modes. The [screen example](../../examples/video/main.flex)
decodes MP4 or MOV on the shared HSA session and changes the texture in place.

To record a game tick, `rdna_draw_surface(renderer,world,width,height)`
returns a tightly packed RGBA8 device address in either renderer. For a
manual film exposure use `rdna_resolve_surface(renderer,look,cut,gain)`
after the last sample. Consume the borrowed surface before the next render
or renderer destruction. The [video capture adapter](../video/README.md#capture-from-an-rdna-surface)
can convert it directly to the native H.264 encoder's YUV input.

To supply the destination yourself, use
`rdna_draw_into(renderer,world,width,height,dst,bytes)` or
`rdna_resolve_into(renderer,look,cut,gain,dst,bytes)`. Both return `dst`
on success and zero on failure. Supply writable GPU memory aligned to four
bytes with room for `width*height*4` tightly packed RGBA8 bytes. The renderer
borrows it for the duration of the call. A rejected destination leaves a
manual exposure available to retry. An [asynchronous video queue](../video/rdna-encode.md#recording-from-a-game)
can provide this address and encode the result in place.

## Existing OpenGL applications

Import `libs/render.flex` (or the installed named library `render`). This first
backend renders through native Linux OpenGL 4.5 and `libs/gui`. Mesh data, camera
positions, shader source, material parameters and render passes come from the
application. The library imports no Setaworld code or assets.

Run the standalone custom SetaScript material and shadow demo from the repository
root:

```sh
flexscript examples/render/run.flex
```

Arrow keys move the camera; Escape closes the window. The demo builds four
caller-owned SetaScript shader modules, draws a floor and three boxes, and renders
a depth map before the surface pass. `--frames N --capture frame.ppm` makes a
bounded capture run. `--hidden` permits explicit offscreen testing.

See [the API and extraction boundary](../../docs/render.md). Existing
`render/material.flex` water policy remains compatible.
