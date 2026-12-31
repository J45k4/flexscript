// Run in a local secure context with the SDK's single-file bridge.
export async function exercisePrograms(wasm,bridge) {
    const {instance} = await WebAssembly.instantiate(Uint8Array.from(atob(wasm), c => c.charCodeAt(0)))
    const {connectEngine} = await import(bridge)
    const a = instance.exports
    function check(ok,why) { if (!ok) throw Error(why) }
    for (const kind of [3n,4n]) {
        const name = kind === 3n ? "webgl2" : "webgpu"
        const e = a.engine_create(160n,120n,16n,kind), s = a.engine_buffer(200n)
        check(e && s && a.paint_init(e,s),"build scene")
        const panel = document.createElement("canvas")
        const host = await connectEngine(panel,instance,e)
        const rgb = (x,y) => panel.getContext("2d").getImageData(x,y,1,1).data
        const update = () => check(host.render() && host.backend === name,"lost "+name)
        const stats = id => Number(a.engine_stat(e,BigInt(id)))
        try {
            update()
            const top = rgb(80,10), bottom = rgb(80,109), left = rgb(40,60)
            check(top[0]===0 && top[2]===192 && top[1]>100 && bottom[1]<20 &&
                  left[0]>61 && left[0]<67 && left[1]===255 && !left[2],name+" image and depth")
            check(stats(7)===3 && stats(17)===102 && stats(16)===64,name+" first upload")
            update()
            check(!stats(7) && !stats(10),name+" idle reuse")
            const id = new DataView(a.memory.buffer).getBigUint64(Number(s)+8,true)
            check(a.engine_position(e,id,0n,0n,0n),"move one node")
            update()
            check(stats(0)===1 && stats(10)===32 && rgb(80,60)[1]===255,name+" one mover")
            new Uint8Array(a.memory.buffer)[Number(s)+81]=112
            check(a.engine_image_rows(e,0n,0n,1n),"dirty texture row")
            update()
            check(stats(10)===3 && rgb(80,10)[2]===112,name+" texture row")
            await host.restore()
            update()
            check(stats(17)===102 && rgb(80,10)[2]===112 && rgb(80,60)[1]===255,name+" restore")
            check(a.engine_resize(e,192n,144n),"resize")
            update()
            check(!stats(17) && rgb(96,72)[1]===255,name+" resize")
            console.log("Renderer check",name,"typed functions, 32-byte move, 3-byte row, post, restore and resize")
        } finally {
            host.close()
            a.engine_close(e)
            a.engine_buffer_free(s,200n)
        }
    }
    return "Both programmable backends passed"
}
