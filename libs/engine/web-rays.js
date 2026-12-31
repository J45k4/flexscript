// Device bindings for the packet in web-rays.flex. Wasm owns scene state,
// BVHs, memory policy and history invalidation. The only image transfer is
// a GPU copy into the private canvas, including for a full tiled exposure.
export async function webRayDevice(device, ctx, canvas, configure) {
    const response = await fetch(new URL("./rays.wgsl", import.meta.url))
    if (!response.ok) throw Error("Missing WebGPU ray shader")
    const code = await response.text()
    const visibility = GPUShaderStage.COMPUTE
    const entries = ["uniform", "read-only-storage", "read-only-storage",
                     "read-only-storage", "read-only-storage", "storage"].map((type, binding) =>
        ({binding, visibility, buffer: {type}}))
    entries.push({binding: 6, visibility, storageTexture: {format: "rgba8unorm"}})
    const groupLayout = device.createBindGroupLayout({entries})
    const layout = device.createPipelineLayout({bindGroupLayouts: [groupLayout]})
    const module = device.createShaderModule({code, label: "Flexscript WebGPU rays"})
    const compile = (entryPoint, constants = {}) =>
        device.createComputePipelineAsync({layout, compute: {module, entryPoint, constants}})
    const trace = await compile("trace")
    // Let the driver remove the extra traversals for scenes containing
    // only opaque materials and cutouts. Both variants share the buffers.
    const opaqueTrace = await compile("trace", {blendLayers: false})
    const opaqueReconstruct = await compile("denoise", {stepSize: 8, blendLayers: false})
    const filters = []
    for (const stepSize of [1, 2, 4, 8]) filters.push(await compile("denoise", {stepSize}))
    const resolve = await compile("resolve")

    const queue = device.queue
    const {COPY_DST, STORAGE, UNIFORM} = GPUBufferUsage
    const buffer = (size, usage) => device.createBuffer({size, usage})
    let live, film
    function release(state) {
        if (!state) return
        state.image?.destroy()
        for (const [i, buf] of state.buffers.entries())
            if (buf && !(state.shared && (i === 1 || i === 2))) buf.destroy()
    }
    function endFilm() { release(film); film = undefined }
    function reset() { endFilm(); release(live); live = undefined }
    function allocate(p) {
        const state = {buffers: [], shared: !!p(120)}
        const buffers = state.buffers
        try {
            buffers[0] = buffer(544, UNIFORM | COPY_DST)
            for (let i=1; i<=4; ++i) {
                buffers[i] = state.shared && i <= 2 ? live.buffers[i] : buffer(p(8 + i*8), STORAGE | COPY_DST)
            }
            return state
        } catch (error) { release(state); throw error }
    }
    function frame(state, p) {
        const w = p(88), h = p(96)
        const size = p(112) ? p(48) * p(56) * 48 : w * h * 64
        if (state.w === w && state.h === h && state.size === size) return
        if (w > device.limits.maxTextureDimension2D || h > device.limits.maxTextureDimension2D)
            throw Error("WebGPU ray image exceeds device limit")
        state.w = w; state.h = h; state.size = size
        state.image?.destroy()
        state.buffers[5]?.destroy()
        state.image = device.createTexture({
            size: [w, h], format: "rgba8unorm",
            usage: GPUTextureUsage.STORAGE_BINDING | GPUTextureUsage.COPY_SRC
        })
        state.buffers[5] = buffer(size, STORAGE)
        const entries = state.buffers.map((buffer, binding) => ({binding, resource: {buffer}}))
        entries.push({binding: 6, resource: state.image.createView()})
        state.group = device.createBindGroup({layout: groupLayout, entries})
    }
    function copy(encoder, state) {
        const {w,h} = state
        if (canvas.width !== w || canvas.height !== h) {
            canvas.width = w; canvas.height = h
            configure()
        }
        encoder.copyTextureToTexture({texture: state.image}, {texture: ctx.getCurrentTexture()}, [w, h])
    }
    function submit(api, packet, {start = false, finish = false, publish = false} = {}) {
        // Acquire views after all Wasm planning, since allocations may grow
        // linear memory. No view is retained once the upload is acknowledged.
        const memory = api.memory.buffer
        const view = new DataView(memory)
        const read = addr => view.getUint32(addr, true)
        const p = offset => read(Number(packet) + offset)
        const isFilm = !!p(112)
        if (isFilm && start) {
            endFilm()
            film = allocate(p)
        } else if (!isFilm) {
            endFilm()
            if (p(136)) { reset(); live = allocate(p) }
        }
        const state = isFilm ? film : live
        if (!state) throw Error("WebGPU ray buffers missing")
        frame(state, p)
        const encoder = device.createCommandEncoder()
        if (p(104)) {
            const upload = (binding, at, src, bytes) =>
                queue.writeBuffer(state.buffers[binding], at, new Uint8Array(memory, src, bytes))
            for (let op=p(0), end=op+p(8)*32; op<end; op+=32)
                upload(read(op), read(op+8), read(op+16), read(op+24))
            upload(0, 0, Number(packet)+704, 544)
            let x = Math.ceil(p(48)/8), y = Math.ceil(p(56)/8)
            const pass = encoder.beginComputePass()
            pass.setBindGroup(0, state.group)
            function dispatch(pipeline) {
                pass.setPipeline(pipeline)
                pass.dispatchWorkgroups(x, y)
            }
            const blend = p(568)
            dispatch(blend ? trace : opaqueTrace)
            if (!isFilm || finish) {
                for (let i=0; i<3; ++i) dispatch(filters[i])
                if (!isFilm) {
                    // Reconstruct jittered samples into the full history
                    // before resolving the canvas. No resize or readback.
                    x = Math.ceil(state.w/8); y = Math.ceil(state.h/8)
                    dispatch(blend ? filters[3] : opaqueReconstruct)
                }
                dispatch(resolve)
            }
            pass.end()
        }
        if (publish) copy(encoder, state)
        queue.submit([encoder.finish()])
        api.engine_browser_uploaded(packet)
    }
    // The final crop is complete and the caller has checked its generation
    // and AbortSignal. Only now may a film replace the presented image.
    function publishFilm() {
        const encoder = device.createCommandEncoder()
        copy(encoder, film)
        queue.submit([encoder.finish()])
    }
    return {submit, publishFilm, endFilm, reset, limit: device.limits.maxStorageBufferBindingSize}
}
