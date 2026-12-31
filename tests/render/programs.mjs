// Device-free regression for the actual Wasm packet and browser upload path.
import assert from "node:assert/strict"
import {readFileSync} from "node:fs"
const source = readFileSync(new URL("../../libs/engine/passes.js",import.meta.url))
const {submitPasses} = await import("data:text/javascript;base64,"+source.toString("base64"))

const {instance} = await WebAssembly.instantiate(readFileSync(process.argv[2]))
const a = instance.exports
const e = a.engine_create(160n,120n,16n,0n)
const s = a.engine_buffer(200n)
assert(e && s && a.paint_init(e,s))
assert.equal(a.engine_browser_attach(e,1n,0n),0n)
const packet = Number(a.engine_packet(e)), passes = Number(a.engine_pass_packet(e))
const state = Number(s), address = i => new DataView(a.memory.buffer).getBigUint64(state+i,true)
for (const backend of [4n,3n]) {
    const wgsl = backend === 4n
    const calls = [], writes = [], images = []
    const device = {
        programCount:0, wgsl,
        program(id,vs,fs) {
            assert.match(vs,wgsl ? /@vertex/ : /#version 300 es/)
            assert.match(fs,wgsl ? /@fragment/ : /#version 300 es/)
            if (id===1) {
                assert.match(fs,wgsl ? /@binding\(10\)/ : /sw_r4010/)
                assert.match(fs,wgsl ? /textureLoad/ : /texelFetch/)
                assert.match(fs,wgsl ? /@builtin\(frag_depth\)/ : /gl_FragDepth/)
            }
            this.programCount++
        },
        block(i,data) { writes.push(data.byteLength) },
        image(i,w,h,ch,flags,row,rows,data) { images.push([row,rows,data.byteLength]) },
        mesh(g,format,v,index) { writes.push(v.byteLength+index.byteLength) },
        range(i,start,bytes) { writes.push(bytes.byteLength) },
        begin(w,h,color,post,slot) { assert.deepEqual([w,h,post,slot],[160,120,1,1]) },
        draw(i,shader,mesh,flags,count,n,layout) { calls.push([count,n,layout]) },
        end() {}
    }
    function render() {
        calls.length=writes.length=images.length=0
        assert(a.engine_browser_plan(e))
        submitPasses(a,packet,passes,device)
        a.engine_presented(e,1000n,200n,0n,0n,0n)
        assert.deepEqual(calls,[[3,1,0],[3,2,2],[3,1,0]])
    }
    assert(a.engine_browser_attach(e,backend,0n))
    render()
    assert.equal(device.programCount,3)
    assert.deepEqual(images,[[0,2,6]])
    assert(writes.includes(102))
    render()
    assert.deepEqual([images,writes],[[],[]])
    assert(a.engine_position(e,address(8),wgsl?0n:500n,0n,0n))
    render()
    assert.deepEqual(writes,[32])
    assert.equal(a.engine_stat(e,0n),1n)
    assert(a.engine_image_rows(e,0n,1n,1n) && a.engine_image_rows(e,0n,0n,1n))
    render()
    assert.deepEqual(images,[[0,2,6]])
    assert.deepEqual(writes,[])
}
a.engine_close(e)
a.engine_buffer_free(s,200n)
console.log("Typed engine passes emitted WebGPU and WebGL shaders, reused all assets, and updated one instance")
