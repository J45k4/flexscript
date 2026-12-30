// Run the real Wasm scheduler, the no-graphics fallback and its canvas copy.
import assert from "node:assert/strict"
import {wasm, bridge} from "./page.mjs"

const {connectEngine} = await import(bridge)
globalThis.requestAnimationFrame = callback => setImmediate(callback)
const module = new WebAssembly.Module(Buffer.from(wasm, "base64"))
assert.deepEqual(WebAssembly.Module.imports(module), [])
const instance = new WebAssembly.Instance(module)
const api = instance.exports
assert.deepEqual(Array.from({length: 4}, (_, i) =>
    Number(api.engine_shutter_offset(BigInt(i),4n,20000n))).sort((a,b) => a-b), [-7500,-2500,2500,7500])
const calls = []
let pixels
const canvas = {
    getBoundingClientRect: () => ({left:10,top:25,width:160,height:128}),
    getContext(kind) {
        assert.equal(kind, "2d")
        return {
            createImageData: (w, h) => ({data: new Uint8ClampedArray(w * h * 4)}),
            putImageData: frame => { pixels = frame.data.slice() }
        }
    },
    ownerDocument: {createElement: () => ({getContext: () => null})}
}
const e = api.engine_create(80n, 64n, 16n, 0n)
const host = await connectEngine(canvas, instance, e, {onFallback: err => calls.push(err)})
assert.equal(host.backend, "software")
assert.equal(api.engine_photo_samples(e), 4n)
assert.equal(calls.length, 2)
const mesh = api.engine_box(e, 1800n, 1200n, 300n)
const mat = api.engine_material(e, 0xe83960n)
const obj = api.engine_add(e, 0n, mesh, mat)
assert(host.render())
assert.equal(api.engine_stat(e, 21n), 2n)
assert.equal(api.engine_pick(e, 40n, 32n), obj)
assert.equal(host.pick(90,89), obj)
assert.equal(host.focusAt(90,89), 4850n)
assert.equal(host.focusAt(170,89), 0n)
assert.equal(host.pick(90,NaN), 0n)
assert(pixels[(32 * 80 + 40) * 4] > pixels[(32 * 80 + 40) * 4 + 1])
const before = pixels
assert.equal(await host.expose({samples:1}), false)
assert.deepEqual(pixels, before)
assert(host.render())
assert.deepEqual(pixels, before)
assert.equal(api.engine_stat(e, 21n), 0n)
assert.equal(api.engine_stat(e, 7n), 0n)
assert.equal(api.engine_stat(e, 0n), 0n)
assert.equal(pixels, before)
assert(api.engine_rgba(e))
assert(host.render({force: true}))
assert.notEqual(pixels, before)
assert.deepEqual(pixels, before)
const photo = {samples:4, aperture:50, focus:5000, softness:50}
const stop = new AbortController()
assert.equal(await host.expose({...photo, signal:stop.signal, onProgress:() => stop.abort()}), false)
assert.deepEqual(pixels, before)
assert(await host.expose({...photo,samples:undefined}))
assert.notDeepEqual(pixels, before)
assert.equal(api.engine_stat(e,29n), 4n)
assert.equal(api.engine_stat(e,30n), 0n)
assert(api.engine_stat(e,28n) > 0n)
const bytes = 80n*64n*4n
const out = api.engine_buffer(bytes)
assert(out && api.engine_expose(e,out,4n,50n,5000n,50n))
assert.deepEqual(pixels, new Uint8ClampedArray(api.memory.buffer, Number(out), Number(bytes)))
api.engine_buffer_free(out,bytes)
assert(host.render())
assert.deepEqual(pixels, before)
assert(api.engine_resize(e, 96n, 72n))
assert(host.render())
assert.equal(pixels.length, 96 * 72 * 4)
assert.equal(api.engine_pick(e, 48n, 36n), obj)
assert(api.engine_profile(e, -1n, 1000000n))
assert(api.engine_resize(e, 960n, 600n))
assert(host.render())
assert.deepEqual([canvas.width,canvas.height], [480,300])
assert(host.render())
assert.deepEqual([canvas.width,canvas.height], [480,300])
assert(api.engine_interacting(e,1n))
assert(host.render())
assert.deepEqual([canvas.width,canvas.height], [408,255])
assert(api.engine_interacting(e,0n))
assert(host.render())
assert.deepEqual([canvas.width,canvas.height], [480,300])
assert.equal(api.engine_pick(e,240n,150n),obj)
assert.equal(host.focusAt(90,89), 4850n)
const preview = pixels
const cancel = new AbortController()
assert.equal(await host.expose({samples:2,signal:cancel.signal,onProgress:() => cancel.abort()}), false)
assert.equal(pixels, preview)
assert.deepEqual([canvas.width,canvas.height], [480,300])
assert.deepEqual([api.engine_width(e),api.engine_height(e)], [480n,300n])
const poses = []
assert(await host.expose({samples:2,shutterUs:20000,onPose:dt => {
    poses.push(dt)
    api.engine_position(e,obj,BigInt(dt/10),0n,0n)
}}))
assert.deepEqual(poses, [-5000,5000])
assert.deepEqual([canvas.width,canvas.height], [960,600])
assert.equal(pixels.length, 960*600*4)
api.engine_position(e,obj,0n,0n,0n)
assert(host.render())
assert.deepEqual([canvas.width,canvas.height], [480,300])
assert.deepEqual(pixels,preview)
// A fast command encoder can still be several frames ahead of the GPU.
assert(api.engine_profile(e,-1n,16667n))
for (let i=0; i<3; ++i) {
    api.engine_rotation(e,obj,0n,BigInt(i+1)*5000n,0n)
    assert(api.engine_browser_plan(e))
    assert(api.engine_presented(e,500n,80n,0n,0n,30000n))
    assert.equal(api.engine_stat(e,12n),500n)
    assert.equal(api.engine_work_us(e),30000n)
}
assert(api.engine_browser_plan(e))
assert.equal(api.engine_quality(e),1n)
assert(api.engine_profile(e,2n,16667n))
assert(host.render())
host.close()
assert.equal(host.render(), false)
assert.equal(host.pick(90,89), 0n)
assert(api.engine_rgba(e))
assert(api.engine_browser_attach(e, 1n, 0n))
assert.equal(api.engine_rgba(e), 0n)
const surface = api.engine_plane(e, 1600n, 1600n, 64n, 64n)
const proxy = api.engine_prepare_lod(e, surface)
assert(proxy && proxy !== surface)
assert.equal(api.engine_prepare_lod(e, surface), proxy)
assert(api.engine_lod(e, surface, 0n, 0n))
assert.equal(api.engine_prepare_lod(e, surface), 0n)
api.engine_close(e)

// No descriptor or view captured before memory.grow can be used afterwards.
const scene = api.meridian(360n, 225n)
assert(scene)
for (const backend of [4n, 3n]) {
    assert(api.engine_browser_attach(scene, backend, 1n))
    assert(api.engine_profile(scene, 2n, 16667n))
    assert(api.engine_render(scene))
    const initial = api.engine_stat(scene, 10n)
    assert(initial > 1000000n)
    assert(api.engine_stat(scene, 3n) > 1000n)
    assert(api.engine_render(scene))
    assert.equal(api.engine_stat(scene, 10n), 0n)
    assert(api.orrery_pose(scene, backend * 31n))
    assert(api.engine_render(scene))
    assert.equal(api.engine_stat(scene, 17n), 0n)
    assert(api.engine_stat(scene, 10n) < initial / 50n)
    assert(api.engine_stat(scene, 0n) > 0n)
    assert(!api.engine_browser_sample(scene, 0n, 257n, 0n, 0n, 0n))
    assert(!api.engine_browser_sample(scene, 2n, 2n, 0n, 0n, 0n))
    assert(api.engine_browser_sample(scene, 0n, 4n, 58n, 5550n, 85n))
    assert(api.engine_render(scene))
    assert.equal(api.engine_stat(scene, 17n), 0n)
    for (const shot of [1n, 2n, 3n]) {
        assert(api.orrery_view(scene, shot, 560n, -1n, 0n, 0n, 1000n))
        const subject = api.engine_subject(scene)
        const focus = api.orrery_focus(shot)
        assert(subject && focus > 1500n && focus < 1900n)
        assert(api.orrery_pose(scene, 560n + shot * 100n))
        assert(api.engine_browser_sample(scene, 0n, 2n, 19n, focus, 85n))
        assert.equal(api.engine_subject(scene), subject)
        assert(api.engine_render(scene))
        // The drive is a transform group. Its children carry the meshes.
        if (shot !== 2n) assert(api.engine_visible(scene, subject))
        assert(api.engine_pick(scene, 180n, 112n))
    }
    assert(api.orrery_view(scene, 0n, 0n, -1n, 0n, 0n, 1000n))
    assert.equal(api.engine_subject(scene), 0n)
}
api.engine_close(scene)
// The complete procedural scene builds and frees many interleaved buffers.
// Allow a warm-up for free-list fragmentation, then require reuse.
for (let i=0; i<3; ++i) {
    const bytes = api.memory.buffer.byteLength
    const next = api.meridian(360n, 225n)
    assert(next)
    api.engine_close(next)
    if (i) assert.equal(api.memory.buffer.byteLength, bytes)
}
const strict = api.engine_create(40n, 40n, 4n, 3n)
assert.equal(api.engine_browser_attach(strict, 1n, 0n), 0n)
await assert.rejects(connectEngine(canvas, instance, strict), /WebGL/)
api.engine_close(strict)
const stable = api.memory.buffer.byteLength
for (let i=0; i<20; ++i) {
    const s = api.engine_create(96n, 64n, 8n, 1n)
    const m = api.engine_box(s, 400n, 500n, 500n)
    assert.equal(api.engine_add(s, 0n, m, api.engine_material(s, 0xabcdefn)), 1n)
    assert(api.engine_render(s))
    api.engine_close(s)
}
assert.equal(api.memory.buffer.byteLength, stable)
console.log("Wasm retained renderer, automatic software fallback and device changes passed")
