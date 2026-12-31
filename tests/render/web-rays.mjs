// Serialized into the offline browser test. No network or JS test doubles.
export async function exerciseRays(wasm, bridge, hardware, kitchen, photograph, capture, compact) {
    const {instance} = await WebAssembly.instantiate(Uint8Array.from(atob(wasm), c => c.charCodeAt(0)))
    const {connectEngine} = await import(bridge)
    const a = instance.exports
    function check(ok, message) { if (!ok) throw Error(message) }
    const log = (...args) => console.log("Renderer check", ...args)
    const w = compact ? 480 : 960, h = w*5/8
    const k = kitchen && a.sunroom(BigInt(w),BigInt(h))
    const e = kitchen ? a.kitchen_engine(k) : a.engine_create(160n,90n,16n,0n)
    check(e,"create engine")
    const canvas = document.createElement("canvas")
    const host = await connectEngine(canvas,instance,e,{
        rayTracing: hardware ? undefined : true,
        onFallback(error) { log("Fallback",error.message.slice(0,350)) }
    })
    const ctx = canvas.getContext("2d")
    const stat = i => Number(a.engine_stat(e,BigInt(i)))
    const read = () => ctx.getImageData(0,0,canvas.width,canvas.height).data
    function save(name) {
        if (capture) console.log("Renderer image",name,canvas.toDataURL().split(",")[1])
    }
    const costs = () => JSON.stringify([0,8,10,11,16,17,23,32,33,34].map(stat))
    async function frame() {
        const t = performance.now()
        check(host.render(),"WebGPU frame rejected")
        await host.settle()
        check(host.backend==="webgpu" && a.engine_preview_method(e)===3n,
              "expected WebGPU ray preview, reason "+a.engine_preview_reason(e))
        return performance.now()-t
    }
    // The top blocks light from a rectangular emitter while leaving the
    // floor visible. Four legs share one mesh and one acceleration tree.
    async function fixtures() {
        const pixel = (x,y) => ctx.getImageData(x,y,1,1).data
        a.engine_profile(e,2n,16667n)
        a.engine_effects(e,12n,128n,1000n)
        a.engine_camera(e,0n,1670n,4370n,0n,350n,0n,3600000n,30n,20000n)
        a.engine_sun(e,-1n,1n,1n,0n,0n)
        check(a.engine_softbox(e,0n,0n,2550n,0n,0n,0n,0n,1750n,1440n,0n,0xffffffn,8000n,126n),"softbox")
        const wood=a.engine_material(e,0x986247n), grey=a.engine_material(e,0xc0c0c0n)
        const floor=a.engine_add(e,0n,a.engine_box(e,6000n,100n,7000n),grey)
        a.engine_position(e,floor,0n,-50n,0n)
        const group=a.engine_group(e,0n)
        const table=a.engine_add(e,group,a.engine_box(e,2200n,80n,1100n),wood)
        a.engine_position(e,table,0n,800n,0n)
        const leg=a.engine_box(e,110n,760n,110n)
        for(let i=0n;i<4n;i++) {
            const id=a.engine_add(e,group,leg,wood)
            a.engine_position(e,id,(2n*(i%2n)-1n)*940n,380n,(2n*(i/2n)-1n)*440n)
        }
        check(await host.expose({samples:8}) && a.engine_photo_method(e)===2n &&
              !a.engine_preview_method(e) && stat(17)>0 && stat(33)===4,"photo before first preview")
        await frame()
        check(stat(33)===4 && stat(9)===6 && stat(8)===72 && stat(7)===0,"shared meshes")
        const initial=read()
        check(a.engine_pick(e,80n,59n)===floor && a.engine_focus_at(e,80n,59n)>0n,"pick under table")
        const pause=new AbortController()
        check(!await host.refine({signal:pause.signal,onProgress:()=>pause.abort()}) &&
              a.engine_preview_samples(e)===2n && host.refining,"pause progressive preview")
        let edits=0
        check(!await host.refine({onProgress:()=>{
            if (!edits++) a.engine_tint(e,table,0x765432n)
        }}) && edits===1,"do not refine past an edit in a progress callback")
        a.engine_tint(e,table,-1n)
        await frame()
        check(a.engine_preview_samples(e)===1n,"restart progressive preview after edit")
        const settle = async () => {
            let count=0
            while(host.refining && ++count<=64) await frame()
            check(!host.refining && a.engine_preview_samples(e)===64n,"convergence")
            await frame()
            check(!stat(0) && !stat(32) && !stat(10) && !stat(33) && !stat(8),"idle work")
        }
        await settle()
        const shade=pixel(80,59)[0]
        const cached=read()
        check(!await host.expose({samples:8,onProgress:()=>host.render()}) &&
              a.engine_preview_samples(e)===64n && !stat(32) && !stat(10) &&
              read().every((v,i)=>v===cached[i]),"idle redraw cancels film")
        ctx.clearRect(0,0,160,90)
        check(host.render({force:true}) && !stat(32) && read().every((v,i)=>v===cached[i]),"cached GPU repaint")
        a.engine_flags(e,table,8n)
        await frame()
        check(!stat(17) && a.engine_preview_samples(e)===1n,"reset shadow history")
        await settle()
        const lit=pixel(80,59)[0]
        log("Canopy shade and light",shade,lit)
        check(lit>shade+60,"area-light rays pass through a non-caster")
        a.engine_flags(e,table,0n)
        await frame()
        check(read().every((v,i)=>v===initial[i]),"world edits discard history")
        a.engine_tint(e,table,0x24b91an)
        await frame()
        check(!stat(33) && !stat(0) && stat(16)===64 && !stat(17),"one material")
        a.engine_position(e,table,0n,970n,0n)
        await frame()
        check(stat(0)===1 && stat(33)===1 && !stat(17) && !stat(23),"one rigid motion")
        a.engine_interacting(e,1n)
        a.engine_camera(e,30n,1670n,4370n,0n,350n,0n,3600000n,30n,20000n)
        await frame()
        const header=Number(a.engine_browser_rays(e))+704
        const mode=()=>new DataView(a.memory.buffer).getUint32(header+228,true)
        check(mode()===1 && !host.refining && !stat(0),"camera history")
        await frame()
        check(!stat(32) && !stat(10),"held drag")
        a.engine_interacting(e,0n)
        await frame()
        check(mode()===2 && host.refining && a.engine_preview_samples(e)===2n,"resume accumulation")
        a.engine_resize(e,173n,99n)
        await frame()
        check(!stat(33) && !stat(17) && pixel(172,98)[3]===255 && !mode(),"partial workgroups")
        const prior=read(), samples=a.engine_preview_samples(e), resident=stat(20)
        const opts={samples:8,aperture:25,focus:4380,softness:15}
        const stop=new AbortController()
        check(!await host.expose({...opts,signal:stop.signal,onProgress:()=>stop.abort()}),"abort")
        const readOnce=read()
        check(prior.every((v,i)=>v===readOnce[i]) && a.engine_preview_samples(e)===samples &&
              stat(20)===resident && host.refining,"abort preserves preview")
        check(await host.expose(opts) && a.engine_photo_method(e)===2n && a.engine_photo_bounces(e)===3n &&
              a.engine_photo_tiles(e)===1n && !stat(17) && stat(32)===12,"short film")
        const full=read()
        check(full.some((v,i)=>Math.abs(v-prior[i])>15),"film changes lighting")
        const budget=resident+173*99*4+480000
        a.engine_limits(e,500n,0n,BigInt(budget),60n)
        check(await host.expose(opts) && a.engine_photo_tiles(e)>1n && stat(11)<=budget,"tiled exposure")
        const tiled=read()
        check(full.every((v,i)=>Math.abs(v-tiled[i])<=1),"tile continuity and global sampling")
        log("Film tiles",Number(a.engine_photo_tiles(e)))
        a.engine_limits(e,500n,0n,0n,60n)
        await frame()
        check(!stat(17) && !stat(33) && a.engine_preview_samples(e)===samples+1n,"resume preview after film")
        check(!await host.expose({...opts,onProgress:()=>a.engine_position(e,table,0n,920n,0n)}),"edit cancels")
        await frame()
        check(a.engine_preview_samples(e)===1n && stat(0)===1,"updated canceled scene")
        check(!await host.expose({...opts,onProgress:()=>host.render()}),"render cancels")
        check(await host.expose({samples:2,shutterUs:5000,onPose:()=>true}) &&
              a.engine_photo_method(e)===1n && a.engine_photo_reason(e)===7n && !a.engine_photo_tiles(e),"raster motion shutter")
        await frame()
        a.engine_flags(e,table,4n)
        check(host.render() && a.engine_preview_method(e)===1n && a.engine_preview_reason(e)===2n &&
              !host.refining && stat(7)>0,"selection uses raster on same device")
        a.engine_flags(e,table,0n)
        await frame()
        check(a.engine_preview_samples(e)===1n,"resume after selection")
        // The output image fits but the film's private instance table
        // and tile do not. Abort planning and restart on WebGPU raster.
        a.engine_limits(e,500n,0n,BigInt(stat(20)+173*99*4+1000),60n)
        check(await host.expose() && host.backend==="webgpu" && a.engine_photo_method(e)===1n &&
              a.engine_photo_reason(e)===4n && stat(29)===16 && !stat(32),"film budget fallback")
        a.engine_limits(e,500n,0n,0n,60n)
        await frame()
        // The constrained raster target remains viable when the preview
        // history does not. Lifting the cap restores tracing.
        a.engine_limits(e,500n,0n,3100000n,60n)
        check(host.render() && a.engine_preview_reason(e)===3n && a.engine_preview_method(e)===1n &&
            stat(11)<=3100000,"storage fallback")
        check(host.render() && !stat(10) && !stat(33),"no retry loop")
        a.engine_limits(e,500n,0n,0n,60n)
        await frame()
        const restored=read()
        await host.restore()
        await frame()
        const again=read()
        check(stat(17)>0 && stat(33)>1 && restored.every((v,i)=>v===again[i]),"device recovery")
        // A red emitter outside the frustum can light the centre only by
        // reflecting off the floor. Exercise both exposure and preview.
        a.engine_remove(e,group)
        a.engine_resize(e,96n,64n)
        a.engine_camera(e,0n,1500n,3000n,0n,0n,0n,4000000n,10n,20000n)
        check(a.engine_reflector(e,floor,50n,1000n),"mirror floor")
        const panel=a.engine_box(e,1000n,800n,200n)
        const paint=a.engine_surface(e,0xffffffn,255n,0n,1000n,0n)
        const lamp=a.engine_add(e,0n,panel,paint)
        a.engine_position(e,lamp,0n,1500n,-3000n)
        a.engine_tint(e,lamp,0xff0804n)
        await frame()
        const red=pixel(48,32)
        check(!a.engine_visible(e,lamp) && red[0]>180 && red[2]<40,"offscreen reflection")
        a.engine_tint(e,lamp,0x0408ffn)
        await frame()
        const blue=pixel(48,32)
        check(blue[2]>180 && blue[0]<40 && !stat(33) && stat(16)===64,"offscreen tint")
        check(await host.expose({samples:8}) && pixel(48,32)[2]>180 && a.engine_photo_method(e)===2n,"film reflection")
        a.engine_flags(e,lamp,1n)
        await frame()
        check(pixel(48,32)[2]<50,"hidden emitter")
        const data=a.engine_buffer(4n)
        new DataView(a.memory.buffer).setUint32(Number(data),0x00ffffff,true)
        const map=a.engine_texture(e,data,1n,1n)
        a.engine_buffer_free(data,4n)
        const hole=a.engine_cutout(e,a.engine_surface(e,0xffffffn,255n,map,1000n,0n),128n)
        check(hole && a.engine_set_material(e,lamp,hole) && a.engine_flags(e,lamp,0n),"cutout")
        await frame()
        check(stat(23)===12 && pixel(48,32)[2]<50,"transparent texel")
        a.engine_set_material(e,lamp,paint)
        await frame()
        check(!stat(23) && pixel(48,32)[2]>180,"opaque texel")
        a.engine_remove(e,lamp)
        const next=a.engine_add(e,0n,panel,paint)
        a.engine_position(e,next,0n,1500n,-3000n)
        a.engine_tint(e,next,0x04ff08n)
        await frame()
        check(next!==lamp && pixel(48,32)[1]>180 && !stat(17),"slot generation")
        const player=a.engine_group(e,0n), fps=a.engine_fps_create(e)
        check(a.engine_position(e,player,0n,0n,3000n) && a.engine_fps_attach(fps,player,1500n) &&
              a.engine_fps_angles(fps,0n,-26565n),"place a first-person camera")
        a.engine_interacting(e,1n)
        await frame()
        check(pixel(48,32)[1]>180,"the mounted eye sees the same reflection")
        a.engine_position(e,player,30n,0n,3000n)
        await frame()
        const reprojection=()=>new DataView(a.memory.buffer).getUint32(Number(a.engine_browser_rays(e))+704+228,true)
        check(reprojection()===1 && stat(0)===1 && !stat(17) && !stat(33),"moving the player preserves ray history")
        check(a.engine_fps_input(fps,9n,20n,5n,16667n) && a.engine_fps_held(fps)===9n,"game input")
        await frame()
        check(reprojection()===1 && !stat(0) && !stat(17) && !stat(33) &&
              a.game_x(a.engine_fps_eye(fps))===30n,"mouse look leaves the player and scene in place")
        a.engine_interacting(e,0n)
        check(await host.expose({samples:8}) && a.engine_fps_subject(fps)===player,"mounted exposure")
        return "WebGPU ray shadows, history, materials, film, recovery, reflection and first-person camera passed"
    }
    try {
        const info = host.adapterInfo
        check(info, "WebGPU adapter required for --rays")
        log("Adapter", info.vendor, info.architecture, info.description, info.isFallbackAdapter)
        if (hardware) check(!info.isFallbackAdapter &&
            !/swiftshader|llvmpipe|lavapipe|software/i.test(info.architecture+" "+info.description),
            "--hardware requires a real GPU adapter")
        if (!kitchen) return await fixtures()
        check(a.kitchen_camera(e,0n,900n),"kitchen view")
        const initial = await frame()
        log("First frame", initial, costs())
        save("first")
        const first=read()
        check(stat(32)===6 && stat(33)>1 && stat(17)>0 && stat(23)>0 && !stat(34),"initial scene")
        let time=0
        for(let i=1;i<64;i++) {
            check(host.refining,"early idle")
            time+=await frame()
            check(!stat(0) && !stat(17) && !stat(23) && !stat(33) && !stat(34) && stat(32)===6,"progressive work")
        }
        log("Mean stationary sample ms",time/63)
        save("settled")
        const settled=read()
        check(first.some((v,i)=>Math.abs(v-settled[i])>20),"stationary samples changed no pixels")
        // Compare areas at the identical camera pose. Individual samples
        // are noisy, but fewer paths must not cool or darken the room.
        function compareLight(name,reference=settled) {
            const image=read(), delta=new Float64Array(32*20*3), bias=[0,0,0]
            check(image.length===reference.length && canvas.width===w && canvas.height===h,"same sensor")
            for(let y=0;y<h;y++) for(let x=0;x<w;x++) {
                const p=(y*w+x)*4, bin=(Math.floor(y*20/h)*32+Math.floor(x*32/w))*3
                for(let c=0;c<3;c++) {
                    const diff=image[p+c]-reference[p+c]
                    delta[bin+c]+=diff
                    bias[c]+=diff
                }
            }
            const error=delta.reduce((sum,v)=>sum+Math.abs(v),0)/(3*w*h)
            const warmth=(bias[0]-bias[2])/(w*h)
            const shift=Math.max(...bias.map(v=>Math.abs(v)))/(w*h)
            log(name,"mean tile error / red-blue shift",error.toFixed(2),warmth.toFixed(2))
            check(error<3.8 && Math.abs(warmth)<2.8 && shift<3.2,name+" lighting changed at rest")
            return image
        }
        await frame()
        log("Idle", costs())
        check(!host.refining && !stat(10) && !stat(32) && !stat(33) && !stat(0),"quiescent")
        a.engine_interacting(e,1n)
        await frame()
        check(!stat(10) && !stat(32) && stat(35)===w && a.engine_preview_samples(e)===64n &&
              read().every((v,i)=>v===settled[i]),"held input keeps the converged image")
        a.engine_interacting(e,0n)
        check(a.kitchen_roll(k,8300n),"roll lemon")
        log("Lemon ms",await frame(),costs())
        check(stat(0)===3 && stat(33)===1 && stat(32)===6 && !stat(17) && !stat(23),"retained lemon edit")
        a.kitchen_roll(k,0n)
        await frame()
        const walk = async adaptive => {
            a.engine_profile(e,adaptive ? -1n : 2n,16667n)
            a.engine_interacting(e,1n)
            const times=[], sizes=new Set()
            let reprojected=0
            for(let i=0;i<69;i++) {
                // End at exactly the stationary reference pose, including
                // the last rendered moving frame before the key is released.
                check(a.kitchen_slide(e,0n,900n,BigInt(6*(i-68)),BigInt(2*(i-68))),"walk")
                const elapsed=await frame()
                check(canvas.width===w && canvas.height===h && stat(35)>0 && stat(35)<=w && stat(36)>0 && stat(36)<=h,
                    "motion preserves display resolution")
                check(!host.refining && !stat(17) && !stat(23) && !stat(0) && !stat(34),"reprojection work")
                const ray=Number(a.engine_browser_rays(e))
                if (new DataView(a.memory.buffer).getUint32(ray+704+228,true)===1) ++reprojected
                if (i>=8) {
                    times.push(elapsed)
                    sizes.add(stat(35)+"x"+stat(36))
                }
            }
            check(reprojected>50,"camera history was repeatedly discarded")
            times.sort((a,b)=>a-b)
            log(adaptive ? "Adaptive walk" : "Full walk", [...sizes].join(", "),
                "61 frames median / p95 ms", +times[30].toFixed(2), +times[57].toFixed(2))
            save(adaptive ? "adaptive" : "walk")
            compareLight(adaptive ? "Adaptive walk" : "Full walk")
            const reduced=stat(35)<w || stat(36)<h
            if (adaptive && photograph && stat(35)<w) {
                const width=canvas.width, height=canvas.height, before=read()
                const revision=a.engine_revision(e), count=a.engine_preview_samples(e)
                const stop=new AbortController()
                check(!await host.expose({samples:8,signal:stop.signal,onProgress:()=>stop.abort()}) &&
                      canvas.width===width && canvas.height===height && a.engine_revision(e)===revision &&
                      a.engine_preview_samples(e)===count && read().every((v,i)=>v===before[i]),
                      "cancel full-size film during an adaptive walk")
                check(await host.expose({samples:8}) && canvas.width===w && canvas.height===h &&
                      a.engine_revision(e)===revision && a.engine_preview_samples(e)===count &&
                      a.engine_width(e)===BigInt(width) && a.engine_height(e)===BigInt(height),
                      "film preserves fitted viewport")
                await frame()
                check(!stat(32) && !stat(10) && canvas.width===width && canvas.height===height &&
                      read().every((v,i)=>v===before[i]),"repaint adaptive preview after film")
            }
            a.engine_interacting(e,0n)
            await frame()
            check(canvas.width===w && canvas.height===h && stat(35)===w && stat(36)===h,"restore full ray density")
            const header=Number(a.engine_browser_rays(e))+704
            check(new DataView(a.memory.buffer).getUint32(header+228,true)===(reduced ? 1 : 2),
                  "release retains the last moving frame")
            save(adaptive ? "release" : "stop")
            const release=compareLight(adaptive ? "Adaptive release" : "Full release")
            if (adaptive) {
                let count=0
                while (host.refining && ++count<=64) {
                    await frame()
                    check(stat(32)===6 && !stat(33) && !stat(17) && !stat(23) && !stat(0),"refine retained view")
                    if (count===1) {
                        save("second")
                        // The second stopped frame must also retain the
                        // walk. A cold 50/50 blend makes fine edges flash.
                        const next=read()
                        let delta=0
                        for (let i=0;i<next.length;i+=4)
                            for (let c=0;c<3;c++) delta+=Math.abs(next[i+c]-release[i+c])
                        const change=delta/(3*w*h)
                        log("First two stationary frames, mean RGB change", change.toFixed(2))
                        check(change<3.2,"lost history on the second stationary frame")
                    }
                    if (count===3) save("fourth")
                }
                check(!host.refining && a.engine_preview_samples(e)===64n,"finish at the same pose")
                save("final")
                compareLight("Settled after walk")
                await frame()
                check(!stat(10) && !stat(32) && !stat(33),"no work after settling")
            }
        }
        await walk(false)
        await walk(true)
        if (photograph) {
            const opts={aperture:13,focus:3710,softness:7}
            const preview=read()
            const stop=new AbortController()
            check(!await host.expose({...opts,signal:stop.signal,onProgress:()=>stop.abort()}),"cancel film")
            check(read().every((v,i)=>v===preview[i]),"partial exposure visible")
            const start=performance.now()
            check(await host.expose(opts),"expose kitchen")
            log("Photo ms", performance.now()-start, costs(), Number(a.engine_photo_tiles(e)))
            check(a.engine_photo_method(e)===2n && a.engine_photo_bounces(e)===5n && stat(29)===64,"automatic film")
            save("photo")
        }
        const fps=a.kitchen_walk(e)
        check(fps,"enter first person")
        a.engine_interacting(e,1n)
        for (let i=0;i<20;i++) {
            check(a.engine_fps_input(fps,1n,2n,3n,16667n) && a.engine_fps_moving(fps),"walk and turn")
            await frame()
            check(!stat(0) && !stat(17) && !stat(23) && stat(32)===6,"first-person frames reuse scene assets")
        }
        const moving=read()
        save("fps")
        log("First person",stat(35)+"x"+stat(36),costs())
        a.engine_interacting(e,0n)
        await frame()
        for (let i=0;host.refining && i<64;++i) await frame()
        check(a.engine_preview_samples(e)===64n && !host.refining,"settled first-person camera")
        compareLight("First person at rest",moving)
        save("fpsrest")
        return "WebGPU kitchen passed"
    } finally { host.close(); if (k) a.sunroom_close(k); else a.engine_close(e) }
}
