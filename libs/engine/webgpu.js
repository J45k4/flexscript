// WebGPU binding layer. All passes share one dynamic 256-byte uniform range.
// Bind groups survive across frames until a sampled resource changes.
import { webRayDevice } from "./web-rays.js"

export async function webGPUDevice(canvas, source, capacity, options) {
    const gpu = globalThis.navigator?.gpu
    if (!gpu) throw Error("WebGPU unavailable")
    const preferences = {powerPreference: options.powerPreference ?? "high-performance"}
    // Some compositors start the GPU process on the first adapter request.
    async function selectAdapter() {
        const adapter = await gpu.requestAdapter(preferences) ?? await gpu.requestAdapter(preferences)
        if (!adapter || adapter.limits.maxVertexAttributes < 8 || adapter.limits.maxBufferSize < capacity * 80)
            throw Error("No suitable WebGPU adapter")
        return adapter
    }
    let adapter = await selectAdapter(), device
    const storage = Math.min(adapter.limits.maxStorageBufferBindingSize, adapter.limits.maxBufferSize, 256*1024*1024)
    if (options.rayTracing !== false && storage > 128*1024*1024) {
        // A larger history is optional. Some browsers consume an adapter
        // even on a failed device request, so retry with fresh defaults.
        try { device = await adapter.requestDevice({requiredLimits: {maxStorageBufferBindingSize: storage}}) }
        catch { adapter = await selectAdapter() }
    }
    device ??= await adapter.requestDevice()
    const ctx = canvas.getContext("webgpu")
    if (!ctx) { device.destroy(); throw Error("WebGPU canvas unavailable") }
    const info = adapter.info
    const software = info?.isFallbackAdapter || adapter.isFallbackAdapter ||
        /swiftshader|llvmpipe|lavapipe|software/i.test([info?.architecture, info?.description].join(" "))
    const candidate = options.rayTracing !== false && (!software || options.rayTracing === true) &&
        device.limits.maxStorageBuffersPerShaderStage >= 5 && device.limits.maxStorageTexturesPerShaderStage >= 1
    // RGBA8 is a portable storage texture format and can be copied to
    // an identically configured canvas without a readback or blit shader.
    const format = candidate ? "rgba8unorm" : gpu.getPreferredCanvasFormat()
    const linear = "rgba16float"
    const usage = GPUTextureUsage, buffers = GPUBufferUsage
    const queue = device.queue
    const assets = new Map(), targets = new Map(), groups = new Map(), pipelines = new Map()
    const modules = new Map()
    let lost = false, fault, encoder, pass, screen, dest, env, stage, submitted, volume
    device.lost.then(() => { lost = true })
    device.addEventListener("uncapturederror", event => { fault = event.error })
    function color(w, h, fmt, flags, mipLevelCount = 1) {
        if (w > device.limits.maxTextureDimension2D || h > device.limits.maxTextureDimension2D)
            throw Error("WebGPU texture exceeds device limit")
        const texture = device.createTexture({size: [w, h], format: fmt, usage: flags, mipLevelCount})
        return { w, h, format: fmt, texture, view: texture.createView() }
    }
    let minify
    function image(w, h, data, levels = 1) {
        const flags = usage.TEXTURE_BINDING | usage.COPY_DST | (levels > 1 ? usage.RENDER_ATTACHMENT : 0)
        const t = color(w, h, "rgba8unorm", flags, levels)
        queue.writeTexture({texture: t.texture}, data, {bytesPerRow: w * 4}, [w, h])
        // Reuse the SDK's atlas blit. Each pass samples only the previous
        // level, so no additional texture bytes cross the Wasm boundary.
        if (levels > 1) {
            minify ??= device.createRenderPipeline({
                layout: "auto", vertex: {module: module(2), entryPoint: "main"},
                fragment: {module: module(5), entryPoint: "main", targets: [{format: t.format}]}
            })
            const batch = device.createCommandEncoder()
            const level = i => t.texture.createView({baseMipLevel: i, mipLevelCount: 1})
            let prior = level(0)
            for (let i=1; i<levels; ++i) {
                const view = level(i)
                const group = device.createBindGroup({layout: minify.getBindGroupLayout(0), entries: [
                    {binding: 0, resource: prior}, {binding: 1, resource: smooth}
                ]})
                const downsample = batch.beginRenderPass({colorAttachments: [
                    {view, loadOp:"clear", clearValue:[0,0,0,0], storeOp:"store"}
                ]})
                downsample.setPipeline(minify)
                downsample.setBindGroup(0, group)
                downsample.draw(3)
                downsample.end()
                prior = view
            }
            queue.submit([batch.finish()])
        }
        return t
    }
    function ensure(key, w, h, fmt, depth) {
        const old = targets.get(key)
        if (old && old.w === w && old.h === h && old.format === fmt) return
        if (old) {
            old.texture.destroy()
            old.depth?.texture.destroy()
            targets.delete(key)
            groups.clear()
        }
        if (!w) return
        let flags = usage.TEXTURE_BINDING | (key === "copy" ? usage.COPY_DST : usage.RENDER_ATTACHMENT)
        if (key === "main") flags |= usage.COPY_SRC
        const t = color(w, h, fmt, flags)
        if (depth) t.depth = color(w, h, "depth24plus", usage.RENDER_ATTACHMENT)
        targets.set(key, t)
        // A new optional pass replaces a placeholder in cached bind groups.
        groups.clear()
    }
    const instance = device.createBuffer({size: capacity * 80, usage: buffers.VERTEX | buffers.COPY_DST})
    const uniform = device.createBuffer({size: 9 * 256 + 32, usage: buffers.UNIFORM | buffers.COPY_DST})
    const white = image(1, 1, new Uint8Array([255, 255, 255, 255]))
    const nearest = device.createSampler()
    const smooth = device.createSampler({minFilter: "linear", magFilter: "linear", mipmapFilter: "linear"})
    const entries = [{
        binding: 0, visibility: GPUShaderStage.VERTEX | GPUShaderStage.FRAGMENT,
        buffer: {type: "uniform", hasDynamicOffset: true, minBindingSize: 256}
    }]
    for (const binding of [1, 3, 5, 7, 9, 11, 13]) {
        entries.push({binding, visibility: GPUShaderStage.FRAGMENT, texture: {}})
        entries.push({binding: binding + 1, visibility: GPUShaderStage.FRAGMENT, sampler: {}})
    }
    entries.push({binding: 15, visibility: GPUShaderStage.FRAGMENT, buffer: {minBindingSize: 288}})
    entries.push({binding: 16, visibility: GPUShaderStage.FRAGMENT, texture: {viewDimension: "3d"}})
    entries.push({binding: 17, visibility: GPUShaderStage.FRAGMENT, sampler: {}})
    const layout = device.createBindGroupLayout({entries})
    const pipelineLayout = device.createPipelineLayout({bindGroupLayouts: [layout]})
    function bind(key, offset, textures) {
        let group = groups.get(key)
        if (!group) {
            const bindings = [{binding: 0, resource: {buffer: uniform, size: 256}}]
            bindings.push({binding: 15, resource: {buffer: uniform, offset: 2048, size: 288}})
            bindings.push({binding: 16, resource: volume.view}, {binding: 17, resource: smooth})
            for (let i = 0; i < 7; ++i) {
                const resource = textures[i] ?? white
                bindings.push({binding: 2 * i + 1, resource: resource.view})
                bindings.push({binding: 2 * i + 2, resource: resource === targets.get("shadow") ? nearest : smooth})
            }
            group = device.createBindGroup({layout, entries: bindings})
            groups.set(key, group)
        }
        pass.setBindGroup(0, group, [offset * 256])
    }
    function module(id) {
        if (!modules.has(id)) modules.set(id, device.createShaderModule({code: source(id)}))
        return modules.get(id)
    }
    const attributes = [{
        arrayStride: 32, attributes: [
            {shaderLocation: 0, offset: 0, format: "float32x3"},
            {shaderLocation: 1, offset: 12, format: "float32x3"},
            {shaderLocation: 2, offset: 24, format: "float32x2"}
        ]
    }, {
        arrayStride: 80, stepMode: "instance",
        attributes: Array.from({length: 5}, (_, i) => ({shaderLocation: i + 3, offset: i * 16, format: "float32x4"}))
    }]
    function pipeline(id, fmt, accumulate = false) {
        // Reflection and opaque draws differ only in their dynamic frame
        // block. Selection uses the same fixed state as transparency.
        if (id === 7) id = 2
        if (id === 4) id = 3
        const key = id + fmt + accumulate
        if (pipelines.has(key)) return pipelines.get(key)
        const filter = id >= 10
        const target = {format: fmt, writeMask: id === 1 ? 0 : GPUColorWrite.ALL}
        if (accumulate) {
            const add = {srcFactor: "one", dstFactor: "one"}
            target.blend = {color: add, alpha: add}
        }
        if (id >= 3 && id <= 5) {
            target.blend = {
                color: {srcFactor: "src-alpha", dstFactor: "one-minus-src-alpha"},
                alpha: {srcFactor: "zero", dstFactor: "one"}
            }
        }
        const desc = {
            layout: pipelineLayout,
            vertex: {module: module(filter ? 2 : 8), entryPoint: "main", buffers: filter ? [] : attributes},
            fragment: {module: module(filter ? id : id <= 1 ? 14 : 9), entryPoint: "main", targets: [target]}
        }
        if (!filter || id === 13) desc.depthStencil = {
            format: "depth24plus", depthCompare: id === 5 || id === 13 ? "always" : "less-equal",
            depthWriteEnabled: id <= 2 || id === 7
        }
        const result = device.createRenderPipeline(desc)
        pipelines.set(key, result)
        return result
    }
    function endPass() { pass?.end(); pass = null }
    function target(key, clear) {
        endPass()
        dest = targets.get(key) ?? screen
        const loadOp = clear ? "clear" : "load"
        const descriptor = {colorAttachments: [{view: dest.view, clearValue: clear, loadOp, storeOp: "store"}]}
        if (dest.depth) descriptor.depthStencilAttachment = {
            view: dest.depth.view, depthClearValue: 1, depthLoadOp: loadOp, depthStoreOp: "store"
        }
        pass = encoder.beginRenderPass(descriptor)
    }
    function configure() {
        ctx.configure({device, format, alphaMode: "opaque", usage: usage.RENDER_ATTACHMENT | usage.COPY_SRC | usage.COPY_DST})
    }
    // Fail during selection if either the scene shader or the post-processing
    // shaders cannot compile on this device. AUTO can still choose WebGL.
    try {
        device.pushErrorScope("validation")
        configure()
        pipeline(2, format)
        pipeline(2, linear)
        for (const id of [10, 11, 12]) pipeline(id, id === 10 ? format : linear)
        const error = await device.popErrorScope()
        if (error || fault) throw Error((error ?? fault).message)
    } catch (error) {
        ctx.unconfigure()
        device.destroy()
        throw error
    }
    let rays, rayError
    if (candidate) {
        // Keep a working WebGPU raster device if compute compilation fails.
        device.pushErrorScope("validation")
        try { rays = await webRayDevice(device, ctx, canvas, configure) }
        catch (error) { rayError = error }
        const invalid = await device.popErrorScope()
        if (invalid) rayError = Error(invalid.message)
        if (rayError) rays = undefined
    }
    return {
        canvas, hdr: true, rays, rayError, adapterInfo: info,
        get lost() { return lost || !!fault },
        upload(id, data, count, w, h, levels) {
            if (!count) { assets.set(id, image(w, h, data, levels)); return }
            const existing = assets.get(id)
            if (existing) { queue.writeBuffer(existing.buffer, 0, data); return }
            if (data.length > device.limits.maxBufferSize) throw Error("WebGPU mesh exceeds device limit")
            const buffer = device.createBuffer({size: data.length, usage: buffers.COPY_DST | buffers.VERTEX})
            queue.writeBuffer(buffer, 0, data)
            assets.set(id, {buffer, count})
        },
        retire(id) {
            const a = assets.get(id)
            a?.buffer?.destroy()
            a?.texture?.destroy()
            if (a?.texture) groups.clear()
            assets.delete(id)
        },
        instances(offset, data) { queue.writeBuffer(instance, offset, data) },
        uniform(id, data) { queue.writeBuffer(uniform, id * 256, data) },
        volume(side, mipLevelCount) {
            if (volume?.side === side) return
            volume?.texture.destroy()
            const texture = device.createTexture({
                size: [side, side, side], dimension: "3d", format: "r8unorm",
                usage: usage.TEXTURE_BINDING | usage.COPY_DST, mipLevelCount
            })
            volume = {side, texture, view: texture.createView()}
            groups.clear()
        },
        volumeBox(mipLevel, side, x, y, z, w, h, d, data) {
            queue.writeTexture({texture: volume.texture, mipLevel, origin: [x, y, z]},
                data, {bytesPerRow: side, rowsPerImage: side}, [w, h, d])
        },
        begin(w, h, shadow, post, glass, mirror, hdr, environment, samples) {
            if (fault) throw fault
            if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; configure() }
            const fmt = hdr ? linear : format
            ensure("shadow", shadow, shadow, format, true)
            ensure("mirror", mirror * Math.ceil(w / 2), Math.ceil(h / 2), linear, true)
            ensure("main", post * w, h, fmt, true)
            ensure("copy", glass * w, h, fmt, false)
            ensure("sum", samples ? w : 0, h, linear, false)
            for (const key of ["bright", "blur"]) ensure(key, post * Math.ceil(w / 4), Math.ceil(h / 4), fmt, false)
            // A direct-to-canvas draw still needs its own depth attachment.
            ensure("depth", post ? 0 : w, h, "depth24plus", false)
            if (env !== environment) { env = environment; groups.clear() }
            const texture = ctx.getCurrentTexture()
            screen = {texture, view: texture.createView(), format, depth: targets.get("depth")}
            encoder = device.createCommandEncoder()
        },
        target,
        sky() {
            pass.setPipeline(pipeline(13, dest.format))
            bind("sky", 6, [null, null, assets.get(env)])
            pass.draw(3)
        },
        snapshot() {
            endPass()
            encoder.copyTextureToTexture({texture: dest.texture}, {texture: targets.get("copy").texture}, [canvas.width, canvas.height])
            target("main")
        },
        pass(id) {
            stage = id
            pass.setPipeline(pipeline(id, dest.format))
            pass.setVertexBuffer(1, instance)
        },
        draw(mesh, maps, first, count, texture, normal, orm) {
            const a = assets.get(mesh)
            const auxiliary = stage === 0 || stage === 7
            bind(stage + "/" + maps, stage, [
                assets.get(texture), stage === 0 ? null : targets.get("shadow"), assets.get(env),
                stage === 3 ? targets.get("copy") : null, auxiliary ? null : targets.get("mirror"),
                assets.get(normal), assets.get(orm)
            ])
            pass.setVertexBuffer(0, a.buffer)
            pass.draw(a.count, count, 0, first)
        },
        accumulate(first) {
            target("sum", first ? [0, 0, 0, 0] : undefined)
            pass.setPipeline(pipeline(10, linear, true))
            bind("integrate", 6, [targets.get("main")])
            pass.draw(3)
        },
        settle() { return queue.onSubmittedWorkDone() },
        queueAge(now) {
            if (submitted !== undefined) return now - submitted
            submitted = now
            queue.onSubmittedWorkDone().then(() => { submitted = undefined }, () => { lost = true })
            return 0
        },
        filter(id, src, dst, extra) {
            target(dst, [0, 0, 0, 1])
            pass.setPipeline(pipeline(id, dest.format))
            bind(id, 6, [targets.get(src), targets.get(extra)])
            pass.draw(3)
        },
        end() {
            endPass()
            queue.submit([encoder.finish()])
            if (fault) throw fault
        },
        close() { rays?.reset(); ctx.unconfigure(); device.destroy() }
    }
}
