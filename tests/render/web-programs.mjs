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

        const scene = a.engine_create(160n,120n,16n,kind), state = a.engine_buffer(224n)
        check(scene && state && a.paint_lighting(scene,state),"create lit planes")
        const canvas = document.createElement("canvas")
        const lit = await connectEngine(canvas,instance,scene)
        const counts = i => Number(a.engine_stat(scene,BigInt(i)))
        const show = () => check(lit.render() && lit.backend===name,"lost lit "+name)
        const sample = x => canvas.getContext("2d").getImageData(x,60,1,1).data
        const caster = new DataView(a.memory.buffer).getBigUint64(Number(state)+16,true)
        try {
            show()
            const key = sample(116)[0]
            check(counts(7)===5 && counts(22)===1 && sample(44)[0]<65 && key>135,
                  name+" soft shadow, built-in and custom material")
            show()
            check(!counts(7) && !counts(10) && !counts(22),name+" idle reuse of the light map")
            check(a.engine_flags(scene,caster,8n),"disable casting")
            show()
            check(sample(44)[0]>135 && !counts(17) && counts(22),name+" remove shadow")
            check(a.engine_emitter(scene,1n,1200n,0n,800n,0xff0802n,1800n,120n,600n),"place light")
            show()
            const hot = sample(116)
            check(hot[0]>key+35 && hot[1]<key+15 && sample(44)[0]<key+10 &&
                  !counts(22) && counts(10)===544,name+" local emitter only updates light rig")
            a.engine_emitter(scene,1n,0n,0n,0n,0n,0n,0n,0n)
            a.engine_flags(scene,caster,0n)
            a.engine_sun(scene,-1n,0n,1n,240n,900n)
            show()
            check(sample(44)[0]>135 && sample(98)[0]<65,name+" custom material receives moving shadow")
            check(a.engine_studio(scene),"create environment")
            show()
            check(counts(23)===1048576 && sample(44)[0]>160,name+" image-based light")
            check(a.paint_maps(scene,caster,0n),"set material maps")
            show()
            check(sample(67)[0]>sample(67)[2]+80 && counts(23)===48 && !counts(22),name+" mapped material")
            check(a.paint_maps(scene,caster,1n),"replace base map")
            show()
            check(sample(67)[2]>sample(67)[0]+80 && counts(23)===16 && !counts(17),name+" reuse normal and ORM")
            const mapped = sample(67)
            check(a.paint_glow(scene,caster),"apply a custom material after attachment")
            show()
            check(sample(67)[1]>mapped[1]+80 && sample(67)[2]===mapped[2] &&
                  !counts(10) && !counts(22),name+" material effect retains maps and depth")
            check(a.engine_surface_shader(scene,caster,0n),"restore standard surface")
            show()
            check(sample(67)[1]===mapped[1] && !counts(22),name+" restore original colour")
            await lit.restore()
            show()
            check(counts(22) && counts(23)===1048576+48 && sample(44)[0]>160 &&
                  sample(67)[2]>sample(67)[0]+80,name+" restore lit scene and visible material maps")
            console.log("Renderer check",name,"standard and custom lighting, soft shadows, emitter, probe and recovery")
        } finally {
            lit.close()
            a.engine_close(scene)
            a.engine_buffer_free(state,224n)
        }
    }
    return "Both programmable backends passed"
}
