// Test the packed Wasm with no browser, device or native audio.
import assert from "node:assert/strict"
import {wasm} from "./page.mjs"
const module = new WebAssembly.Module(Buffer.from(wasm,"base64"))
const {exports:a} = new WebAssembly.Instance(module,{flex:{syscall(){ assert.fail("Unexpected host call") }}})
const s = a.impact_create(192n,120n)
assert(s)
const e = a.impact_engine(s)
const stats = key => Number(a.engine_stat(e,BigInt(key)))
const rgba = () => {
    assert(a.impact_sync(s) && a.engine_render(e))
    return new Uint8Array(a.memory.buffer, Number(a.engine_rgba(e)),192*120*4).slice()
}
const baseline = rgba()
assert.equal(a.impact_count(s),30n)
assert.equal(a.impact_hits(s),0n)
const size = a.memory.buffer.byteLength
const pcm = () => new Int16Array(a.memory.buffer,Number(a.impact_audio(s)),800)
for (let run=0;run<2;run++) {
    let heard=0
    for (let t=1;t<=460;t++) {
        assert(a.impact_step(s))
        if (!heard && pcm().some(x=>x)) heard=t
        if (t===12 || t===65 || t===460) assert.notDeepEqual(rgba(),baseline)
    }
    assert.equal(heard,3,"the distant blast should arrive in the third 400-sample block")
    assert.equal(a.impact_hits(s),18n)
    assert.equal(a.impact_rest(s),30n)
    assert(a.impact_reset(s))
    assert.deepEqual(rgba(),baseline)
    assert.equal(a.memory.buffer.byteLength,size,"reset must reuse allocated storage")
}
for (const backend of [3n,4n]) {
    assert(a.engine_browser_attach(e,backend,1n))
    assert(a.engine_browser_plan(e))
    assert(stats(17)>0)
    assert(a.engine_browser_plan(e))
    assert.equal(stats(17),0,"idle scene")
    assert(a.impact_step(s) && a.impact_sync(s) && a.engine_browser_plan(e))
    assert.equal(stats(17),4*6144*32,"update only the four deformed tiles")
    assert(a.impact_reset(s) && a.engine_browser_plan(e))
    assert.equal(stats(17),4*6144*32,"reset uses the same four tile buffers")
}
a.engine_close(e)
console.log("Impact: 30 moving hulls, 18 strikes, delayed audio, terrain updates and repeatable resets passed")
