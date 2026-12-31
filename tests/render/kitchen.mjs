// Validate the embedded kitchen module and its retained edits without a GPU.
import assert from "node:assert/strict"
import {wasm} from "./page.mjs"

const module = new WebAssembly.Module(Buffer.from(wasm, "base64"))
assert.deepEqual(WebAssembly.Module.imports(module), [])
const app = new WebAssembly.Instance(module).exports
const k = app.sunroom(240n,150n)
assert(k)
const e = app.kitchen_engine(k)
const stat = n => Number(app.engine_stat(e, BigInt(n)))
const settings = () => app.engine_effects(e,13n,512n,1220n)
const image = () => {
    assert(app.engine_render(e))
    const offset = Number(app.engine_rgba(e))
    assert(offset)
    return new Uint8Array(app.memory.buffer,offset,240*150*4).slice()
}
const energy = frame => {
    let light = 0
    // A broad patch of table, away from the backlit curtains.
    for (let y=106; y<124; ++y)
        for (let x=96; x<174; ++x) light += frame[(y*240+x)*4]
    return light
}
assert.equal(app.engine_requested_backend(e),0n)
assert.equal(app.engine_backend(e),1n)
assert(settings())
const room = image()
assert(stat(3)>100 && stat(22)===1)
assert(app.kitchen_window(k,0n,1n))
assert(energy(room)>energy(image())*1.12, "parting the curtains admits sunlight to the table")
assert(app.kitchen_window(k,2n,1n))
assert(!app.kitchen_window(k,4n,1n))
assert(!app.kitchen_window(k,2n,3n))
assert(!app.kitchen_light(e,1001n))
assert(!app.kitchen_camera(e,4n,1000n))
for (const backend of [3n,4n]) {
    assert(app.engine_browser_attach(e,backend,1n))
    assert(app.engine_browser_plan(e))
    assert(stat(17)>0)
    assert(stat(23)>=2396736, "a new presenter receives all six world shadow levels")
    assert(app.engine_browser_plan(e))
    assert.equal(stat(10),0)
    assert.equal(stat(0),0)
    for (const fill of [0n,2n,1n]) {
        assert(app.kitchen_window(k,2n,fill))
        assert(app.engine_browser_plan(e))
        assert(stat(26)>0, "changing fill updates uniforms")
        for (const id of [0,16,17,22,23])
            assert.equal(stat(id),0, "fill alone changed transform, instance, geometry, shadow or texture data")
    }
    assert(app.kitchen_roll(k,8300n))
    assert(app.engine_browser_plan(e))
    assert.equal(stat(0),3)
    assert.equal(stat(16),240)
    assert.equal(stat(17),0)
    assert(stat(23)>0 && stat(23)<4096, "the lemon changes a small box in the shadow field")
    assert(app.kitchen_roll(k,0n))
    assert(app.engine_browser_plan(e))
    assert(app.kitchen_light(e,78n))
    assert(app.engine_browser_plan(e))
    assert.equal(stat(0),0)
    assert.equal(stat(22),1)
    assert.equal(stat(17),0)
    assert.equal(stat(23),0, "moving the sun keeps world coverage")
    for (const shot of [1n,2n,3n,0n]) {
        assert(app.kitchen_camera(e,shot,1000n))
        assert(app.engine_browser_plan(e))
        assert.equal(stat(0),0)
        assert.equal(stat(22),0)
        assert.equal(stat(23),0, "changing the lens keeps world coverage")
        assert(app.kitchen_focus(shot)>1000n)
    }
    assert(app.kitchen_light(e,867n))
}
const fps = app.engine_fps_create(e)
const eye = () => Array.from(new BigInt64Array(app.memory.buffer,Number(app.engine_fps_eye(fps)),3),Number)
assert(fps)
for (let shot=0n;shot<4n;++shot) {
    assert(app.kitchen_slide(e,shot,1000n,70n,80n))
    const position = eye(), yaw = app.engine_fps_yaw(fps), pitch = app.engine_fps_pitch(fps)
    assert(app.kitchen_frame(e,shot,1000n,70n,80n,16000n,3500n))
    assert.deepEqual(eye(),position,"turn the preset in place")
    assert(Math.abs(Number(app.engine_fps_yaw(fps)-yaw-16000n)) < 10)
    assert(Math.abs(Number(app.engine_fps_pitch(fps)-pitch-3500n)) < 10)
    assert(app.engine_browser_plan(e))
    const revision = app.engine_revision(e)
    assert(app.kitchen_frame(e,shot,1000n,70n,80n,16000n,3500n))
    assert.equal(app.engine_revision(e),revision,"a stationary preset idles after dragging")
    assert(app.kitchen_frame(e,shot,1200n,70n,80n,16000n,3500n))
    assert.deepEqual(eye(),position,"zoom keeps the eye fixed")
}
assert.equal(app.kitchen_walk(e),fps)
assert.deepEqual(eye(),[1470,1680,4940])
assert(app.engine_browser_plan(e))
for (const [yaw,axis,lower,upper] of [
    [0n,2,820,890], [90000n,0,2190,2220], [-90000n,0,-2220,-2190], [180000n,2,5170,5200]
]) {
    assert.equal(app.kitchen_walk(e),fps)
    assert(app.engine_fps_angles(fps,yaw,35000n))
    for (let i=0; i<36; ++i) assert(app.engine_fps_input(fps,1n,0n,0n,100000n))
    assert.equal(eye()[1],1680)
    assert(eye()[axis]>=lower && eye()[axis]<=upper,"stop inside the counter and wall boundaries")
    assert(!app.engine_fps_moving(fps))
    assert(app.engine_browser_plan(e))
    assert.equal(stat(0),0)
    assert.equal(stat(22),0)
    assert.equal(stat(23),0)
}
assert(app.kitchen_camera(e,0n,1000n))
assert.deepEqual(eye(),[1470,1680,4940])
app.sunroom_close(k)
console.log("Sunroom Wasm, software daylight, walking, collision, camera, curtain and lighting edits passed")
