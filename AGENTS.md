# Flexscript project instructions

## 3D applications

Start 3D applications and examples with `import "engine";` and
`ENGINE_AUTO`. Use the [retained scene](docs/render.md#building-a-3d-application)
on native and WebAssembly targets. Keep scene content, animation and
interaction in the application. Share geometry, parent moving parts to a
group, and update their local transforms. Let the SDK handle visibility,
LOD, draw order, instancing, uploads, lighting and device selection.

Use the [SDK canvas adapter](libs/engine/web.js) for browser presentation.
Keep platform code and specialist passes isolated. If a capability is
missing, prefer extending the shared renderer so all applications benefit
when they update. Check image output and use `engine_stat` to compare
the idle scene with a frame in which one object moves.
