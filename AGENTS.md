# Flexscript project instructions

## 3D applications

Start 3D applications and examples with `import "engine";` and
`ENGINE_AUTO`. Use the [retained scene](docs/render.md#building-a-3d-application)
on native and WebAssembly targets. Keep scene content, animation and
interaction in the application. Share geometry, parent moving parts to a
group, and update their local transforms. Let the SDK handle visibility,
LOD, draw order, instancing, uploads, lighting and device selection.

For adjustable people, add `import "human";` and use the shared
[character rig](libs/human/README.md). Copy a design with `human_clone`,
attach once and collect edits into `human_sync` or `human_step`.
Parent props and cameras to the named hand and eye nodes.

For first-person games use the [shared camera](docs/game.md#attach-a-first-person-camera).
Attach it once to the local player or a head node with `engine_fps_attach`.
Keep movement and physics in the game. For a walkthrough, use
`engine_fps_step` and optional scene collision.

Use `engine_render(e)` for responsive frames. In an event-driven viewer,
render on edits and keep rendering while `engine_refining(e)` is true.
Poll input between frames and let a settled scene idle. Use
`engine_interacting(e,1)` during a drag and clear it on release.
Check `engine_preview_method(e)` for ray tracing. The window backend
can be different from the renderer.

For finished stills pass
`ENGINE_AUTO` as the sample count to `engine_photo` or `engine_expose`
so the SDK chooses the method and quality for the scene and budget.
Use `engine_photo_samples(e)` for a photo taken across event polls.
Check `engine_photo_method(e)` before describing a result as path traced.
`engine_capture` saves the existing preview.

Use the [SDK canvas adapter](libs/engine/web.js) for browser presentation.
Call `host.render()` after edits. Use `await host.refine()` to finish a
stationary preview, or render while `host.refining` in your own frame loop.
Use `await host.expose()` for automatic photography. Let `ENGINE_AUTO`
choose WebGPU compute tracing or the best compatible raster path.
Keep platform code and specialist passes isolated. If a capability is
missing, prefer extending the shared renderer so all applications benefit
when they update. Check image output and use `engine_stat` to compare
the settled scene with a frame in which one object moves. Count ray
dispatches, acceleration builds and presentation bytes alongside draw
calls and scene uploads. Compare moving and settled frames at the same
camera pose. Check `ENGINE_RAY_WIDTH` and `ENGINE_RAY_HEIGHT` for the
lighting grid, which may be smaller than the display during movement.
