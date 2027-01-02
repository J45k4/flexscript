// Run the actual offline page's WebAssembly and validate the embedded cast.
// No browser or network access required. Inspect a real render separately.
import assert from "node:assert/strict"
import {readFileSync} from "node:fs"
import {gunzipSync} from "node:zlib"

const [, , page, original] = process.argv
assert(page, "usage: node verify.mjs viewer.html [people.fcast]")
const html = readFileSync(page, "utf8")
function embed(type) {
    const prefix = 'fetch("data:application/'+type+';base64,'
    const start = html.indexOf(prefix)
    assert(start >= 0, "missing " + type)
    const end = html.indexOf('"', start + prefix.length)
    assert(end > start)
    return Buffer.from(html.slice(start + prefix.length, end), "base64")
}
const wasm = new WebAssembly.Module(embed("wasm"))
assert.deepEqual(WebAssembly.Module.imports(wasm), [])
const {exports: api} = new WebAssembly.Instance(wasm)
const cast = gunzipSync(embed("gzip"))
if (original) assert.deepEqual(cast, readFileSync(original), "wrong cast in viewer")
const bytes = BigInt(cast.length)
const e = api.main()
const data = api.engine_buffer(bytes)
assert(e && data)
const buffer = () => Buffer.from(api.memory.buffer, Number(data), cast.length)
buffer().set(cast)
const count = BigInt(cast.readUInt32LE(12))
assert(count > 0n && count <= 12n)
assert.equal(api.likeness_validate(data, bytes), count)
assert.equal(api.likeness_validate(data, bytes-1n), 0n)
assert.equal(api.look_open(e, data, 31n), 0n)
assert.equal(api.likeness_attach(e, data, bytes, count), 0n)
function corrupt(offset, value) {
    buffer().writeUInt32LE(value, offset)
    assert.equal(api.look_open(e, data, bytes), 0n, "invalid field accepted at byte " + offset)
    buffer().writeUInt32LE(cast.readUInt32LE(offset), offset)
}
const mesh = 32 + 368 + cast.readUInt32LE(36)*cast.readUInt32LE(40)*4
corrupt(0, 0)
corrupt(32, cast.length)
corrupt(36, 4097)
corrupt(32+76, 1001)
corrupt(32+76, 1001<<16)
corrupt(mesh, 17)
corrupt(mesh+8, 6)
corrupt(mesh+16, 5)
corrupt(mesh+24+24*cast.readUInt32LE(mesh+12), cast.readUInt32LE(mesh+12))
assert.equal(api.engine_count(e), 0n)
const scene = api.look_open(e, data, bytes)
assert(scene && api.engine_resize(e, 624n, 360n) && api.engine_browser_attach(e, 3n, 1n))
function frame(actor=0n, view=0n, mode=0n, turn=0n, motion=0n, ms=0n, head=0n) {
    return api.look_frame(scene,actor,view,mode,turn,0n,1000n,motion,ms,head)
}
function plan() {
    assert(api.engine_browser_plan(e))
    assert(api.engine_presented(e, 900n, 290n, 0n, 0n, 0n))
}
const stat = id => Number(api.engine_stat(e, BigInt(id)))
assert(!frame(-1n) && !frame(count) && !frame(0n,5n) && !frame(0n,6n) && !frame(0n,1n,3n))
assert(!frame(0n,0n,0n,0n,5n) && !frame(0n,0n,0n,0n,0n,0n,76000n))
assert(frame())
plan()
const full = stat(17)
assert(full > 0 && stat(0) > 0)
const roots = new Set()
for (let i=0n; i<count; i++) {
    const skin = api.look_skin(scene, i, 0n)
    const p = api.likeness_person(skin)
    const root = api.human_root(p)
    assert(skin && p && root && !roots.has(root))
    roots.add(root)
    assert(api.human_bone(p, 4n) && api.human_bone(p, 7n))
    assert(!api.likeness_mode(skin, -1n))
}
const skin = api.look_skin(scene, 0n, 0n)
const person = api.likeness_person(skin)
assert(api.human_play(person, 2n) && api.likeness_step(skin, 175n))
plan()
const moving = stat(17)
assert(stat(0)>0 && moving<full, "walking must reuse rigid geometry")
assert(api.likeness_sync(skin))
plan()
assert.equal(stat(0)+stat(10)+stat(17)+stat(33), 0, "stationary rig changed")
// Check actual scene transforms, including the seam of a full lap.
// The rig faces +X on the near straight. Its right ankle should stay
// planted through the first half of each walking stride.
function sample(i,p,action,ms) {
    assert(frame(i,5n,0n,0n,action,ms))
    plan()
    return [0n,10n,16n].map(bone=>{
        const xyz=api.engine_world_position(e,api.human_bone(p,bone))
        assert(xyz)
        return Array.from(new BigInt64Array(api.memory.buffer,Number(xyz),3),Number)
    })
}
for (let i=0n; i<count; i++) {
    const p=api.likeness_person(api.look_skin(scene,i,0n))
    for (const action of [2n,3n]) {
        const step=api.human_period(action), lap=api.look_period(5n,action)
        const distance=Number(api.human_stride_mm(p,action))
        assert.equal(lap,step*8n)
        assert.equal(api.look_period(4n,action),step)
        const start=sample(i,p,action,0n)
        const mid=sample(i,p,action,step/4n)
        assert.notDeepEqual(mid[2],start[2],"swing foot did not advance")
        if (action===2n) for (let j=0;j<3;j++)
            assert(Math.abs(mid[1][j]-start[1][j])<=5,"planted ankle moved along axis "+j)
        const next=sample(i,p,action,step)
        assert.equal(next[0][0]-start[0][0],distance,"root must travel one stride")
        assert.deepEqual(next[0].slice(1),start[0].slice(1))
        const far=sample(i,p,action,lap/2n)
        assert.equal(far[0][0],-start[0][0])
        assert.equal(far[0][2],-start[0][2])
        assert.deepEqual(sample(i,p,action,lap),start,"loop changed the pose or position")
    }
    assert(frame(i,2n,0n,24000n,0n,0n,-13000n))
    assert(frame(i,1n,2n,-90000n,4n,560n))
    assert(frame(i,3n,1n,180000n,3n,97n))
    plan()
}
assert(frame(0n,4n))
plan()
assert.deepEqual(buffer(), cast, "pose updates changed the source asset")
const nodes = api.engine_count(e)
api.look_free(scene)
assert.equal(api.engine_count(e), 0n, "orphan nodes after release")
const one = api.likeness_attach(e, data, bytes, count-1n)
assert(one && api.likeness_step(one, 16n))
api.likeness_free(one)
assert.equal(api.engine_count(e), 0n)
api.engine_close(e)
api.engine_buffer_free(data, bytes)
console.log(`${count} people, walk and jog laps, ${nodes} scene nodes released, geometry bytes ${full} cold, ${moving} walking, 0 settled`)
