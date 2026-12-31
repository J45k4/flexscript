// Browser consumer of the programmable scene packet in passes.flex.
// A retained handle is a Wasm address, never a JS view across memory.grow.
const TEST = 1, WRITE = 2, CULL = 4, CLEAR_DEPTH = 8, OUTPUT = 128
const LINEAR = 1, MIPMAPS = 2, TILE = 4
const decoder = new TextDecoder()

function programs(api, p, device) {
    const memory = api.memory.buffer, bytes = new Uint8Array(memory)
    const view = new DataView(memory)
    const read = a => view.getUint32(a, true)
    function source(ptr) {
        const end = bytes.indexOf(0, ptr)
        if (!ptr || end < 0) throw Error("Missing compiled Flexscript shader")
        return decoder.decode(bytes.subarray(ptr, end))
    }
    for (let i = device.programCount; i < read(p + 8); ++i) {
        const id = p + 1280 + i * 48, at = id + (device.wgsl ? 16 : 0)
        device.program(id, source(read(at)), source(read(at + 8)))
    }
}

export function submitPasses(api, packet, p, device) {
    const memory = api.memory.buffer, view = new DataView(memory)
    const read = a => view.getUint32(a, true)
    const bytes = (at, count) => new Uint8Array(memory, at, count)
    if (device.programCount !== read(p + 8)) programs(api, p, device)
    // Stock material maps use immutable asset handles. The user image
    // slots and the environment below stay independent of draw order.
    for (let i=0; i<read(packet + 96); ++i) {
        const t = read(read(packet + 88) + i * 16)
        const flags = LINEAR | (read(t + 40) > 1 ? MIPMAPS : 0)
        device.image(t,read(t + 24),read(t + 32),4,flags,0,read(t + 32),bytes(read(t),read(t + 8)))
    }
    for (let i = 0; i <= 8; ++i) {
        const b = i === 8 ? p + 4608 : p + 128 + i * 48
        const t = i === 8 ? p + 4656 : p + 512 + i * 96
        if (read(b + 24) === 2) device.block(i === 8 ? 9 : i, bytes(read(b + 8), read(b + 16)))
        const first = read(t + 72), rows = read(t + 80) - first
        if (rows) {
            const w = read(t + 16), channels = read(t + 32), pitch = w * channels
            device.image(i, w, read(t + 24), channels, read(t + 40), first, rows,
                         bytes(read(t + 8) + first * pitch, rows * pitch))
        }
    }
    for (let i = 1; i <= read(p + 16); ++i) {
        const g = read(p + 32) + i * 112
        if (read(g + 48) === 2) {
            device.mesh(g, read(g + 40), bytes(read(g), read(g + 8)),
                        bytes(read(g + 16), read(g + 24)), read(g + 32))
        }
    }
    const commands = read(p + 40)
    const lo = read(p + 88), hi = read(p + 96)
    if (hi > lo) device.range(0, lo, bytes(read(p + 56) + lo, hi - lo))
    const start = read(p + 4400), end = read(p + 4408)
    if (end > start) device.range(1, start, bytes(commands + start, end - start))
    function draw(count, shadow) {
        for (let i = 0; i < count; ++i) {
            const c = commands + i * 256, shader = read(c + (shadow ? 176 : 112))
            const maps = read(c + 184)
            if (shader) device.draw(i, shader, read(c + 120), shadow ? TEST | WRITE : read(c + 128),
                                    read(c + 144), read(c + 152), read(c + 160), read(c + 168),
                                    maps,maps && read(maps),maps && read(maps+8),maps && read(maps+16))
        }
    }
    const refresh = read(packet + 120), clear = new Float32Array(memory, read(packet + 160), 4)
    device.begin(read(packet), read(packet + 8), clear, read(packet + 112), read(p + 120) - 1,
                 read(packet + 24), refresh)
    if (refresh) {
        draw(read(p + 4776), true)
        device.scene(clear)
    }
    draw(read(p + 48), false)
    device.end()
}

export function programmableGL(canvas, api, p, capacity) {
    const gl = canvas.getContext("webgl2", {alpha: false, antialias: false, depth: true, powerPreference: "high-performance"})
    if (!gl) throw Error("Flexscript GPU functions require WebGL 2 or WebGPU")
    const shaders = new Map(), meshes = new Map(), blocks = [], textures = Object.create(null)
    const array = gl.ARRAY_BUFFER, uniform = gl.UNIFORM_BUFFER, tex = gl.TEXTURE_2D
    const fb = gl.FRAMEBUFFER, scene = gl.createFramebuffer(), depth = gl.createRenderbuffer()
    const color = gl.createTexture()
    const sun = gl.createFramebuffer(), sunDepth = gl.createRenderbuffer(), shadow = gl.createTexture()
    let shadowSize = 0
    const ranges = [32, 256].map(stride => {
        const buffer = gl.createBuffer()
        gl.bindBuffer(array, buffer)
        gl.bufferData(array, capacity * stride, gl.DYNAMIC_DRAW)
        return buffer
    })
    let width, height, output, sceneSlot, lastState, lastShader, lastMaps, submitted, fence
    gl.depthFunc(gl.LEQUAL)
    gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1)
    const bind = (slot, texture) => {
        gl.activeTexture(gl.TEXTURE0 + slot)
        gl.bindTexture(tex, texture)
    }
    function filter(flags) {
        const linear = flags & LINEAR ? gl.LINEAR : gl.NEAREST
        const wrap = flags & TILE ? gl.REPEAT : gl.CLAMP_TO_EDGE
        gl.texParameteri(tex, gl.TEXTURE_MAG_FILTER, linear)
        gl.texParameteri(tex, gl.TEXTURE_MIN_FILTER, flags & MIPMAPS ? gl.LINEAR_MIPMAP_LINEAR : linear)
        gl.texParameteri(tex, gl.TEXTURE_WRAP_S, wrap)
        gl.texParameteri(tex, gl.TEXTURE_WRAP_T, wrap)
    }
    function attr(index, count, type, stride, offset, instance = 0) {
        gl.enableVertexAttribArray(index)
        if (type === gl.SHORT || (type === gl.UNSIGNED_BYTE && instance))
            gl.vertexAttribIPointer(index, count, type, stride, offset)
        else gl.vertexAttribPointer(index, count, type, type === gl.UNSIGNED_BYTE, stride, offset)
        gl.vertexAttribDivisor(index, instance)
    }
    function program(id, vertex, fragment) {
        const pipeline = gl.createProgram()
        for (const [type, source] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]]) {
            const shader = gl.createShader(type)
            gl.shaderSource(shader, source)
            gl.compileShader(shader)
            gl.attachShader(pipeline, shader)
            gl.deleteShader(shader)
        }
        gl.linkProgram(pipeline)
        if (!gl.getProgramParameter(pipeline, gl.LINK_STATUS)) {
            const logs = gl.getAttachedShaders(pipeline).map(s => gl.getShaderInfoLog(s))
            throw Error([gl.getProgramInfoLog(pipeline), ...logs].join("\n"))
        }
        gl.useProgram(pipeline)
        for (let i = 0; i <= 9; ++i) {
            const index = gl.getUniformBlockIndex(pipeline, "sw_block" + i)
            if (index !== gl.INVALID_INDEX) gl.uniformBlockBinding(pipeline, index, i)
        }
        for (let i=0; i<13; ++i) gl.uniform1i(gl.getUniformLocation(pipeline, "sw_r" + (4010 + 2 * i)), i)
        shaders.set(id, pipeline)
    }
    function state(flags) {
        if (flags & CLEAR_DEPTH) { gl.depthMask(true); gl.clear(gl.DEPTH_BUFFER_BIT) }
        gl.depthMask(!!(flags & WRITE))
        flags & TEST ? gl.enable(gl.DEPTH_TEST) : gl.disable(gl.DEPTH_TEST)
        flags & CULL ? gl.enable(gl.CULL_FACE) : gl.disable(gl.CULL_FACE)
        const mode = flags & 112
        if (!mode) { gl.disable(gl.BLEND); return }
        gl.enable(gl.BLEND)
        if (mode === 16) gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA)
        else if (mode === 32) gl.blendFunc(gl.ONE, gl.ONE)
        else if (mode === 48) gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA)
        else gl.blendFuncSeparate(gl.ONE, gl.ONE, gl.ZERO, gl.ONE_MINUS_SRC_ALPHA)
    }
    function attachment(framebuffer, surface, z, w, h, flags) {
        gl.bindFramebuffer(fb, framebuffer)
        bind(0, surface); filter(flags)
        gl.texImage2D(tex, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, null)
        gl.framebufferTexture2D(fb, gl.COLOR_ATTACHMENT0, tex, surface, 0)
        gl.bindRenderbuffer(gl.RENDERBUFFER, z)
        gl.renderbufferStorage(gl.RENDERBUFFER, gl.DEPTH_COMPONENT24, w, h)
        gl.framebufferRenderbuffer(fb, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, z)
        if (gl.checkFramebufferStatus(fb) !== gl.FRAMEBUFFER_COMPLETE) throw Error("Invalid scene target")
    }
    function start(target, w, h, clear) {
        gl.bindFramebuffer(fb, target)
        gl.viewport(0, 0, w, h)
        gl.depthMask(true)
        gl.clearColor(...clear)
        gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT)
        lastState = -1; lastShader = null; lastMaps = -1
    }
    let lost = false
    canvas.addEventListener("webglcontextlost", event => {event.preventDefault(); lost = true})
    const device = {
        canvas, program, get programCount() {return shaders.size},
        get lost() {return lost || gl.isContextLost()},
        block(i, bytes) {
            blocks[i] ??= gl.createBuffer()
            gl.bindBuffer(uniform, blocks[i])
            gl.bufferData(uniform, bytes, gl.DYNAMIC_DRAW)
            gl.bindBufferBase(uniform, i, blocks[i])
        },
        image(i, w, h, channels, flags, first, rows, bytes) {
            const fresh = !textures[i], fmt = channels === 1 ? gl.RED : gl.RGBA
            textures[i] ??= gl.createTexture()
            bind(i >= 10 ? 10 : i, textures[i])
            if (fresh) {
                filter(flags)
                gl.texImage2D(tex, 0, channels === 1 ? gl.R8 : gl.RGBA8, w, h, 0, fmt, gl.UNSIGNED_BYTE, bytes)
                if (flags & MIPMAPS) gl.generateMipmap(tex)
            } else gl.texSubImage2D(tex, 0, 0, first, w, rows, fmt, gl.UNSIGNED_BYTE, bytes)
        },
        mesh(id, format, vertices, indices, indexSize) {
            let item = meshes.get(id)
            const fresh = !item
            if (fresh) {
                item = {vao: gl.createVertexArray(), type: indexSize === 2 ? gl.UNSIGNED_SHORT : gl.UNSIGNED_INT}
                meshes.set(id, item)
            }
            gl.bindVertexArray(item.vao)
            if (vertices.length) {
                item.vertex ??= gl.createBuffer()
                gl.bindBuffer(array, item.vertex)
                gl.bufferData(array, vertices, fresh ? gl.STATIC_DRAW : gl.STREAM_DRAW)
                if (fresh && format !== 2) {
                    attr(0,3,gl.FLOAT,32,0); attr(1,3,gl.FLOAT,32,12)
                    if (format === 3) attr(2,2,gl.FLOAT,32,24)
                    else {attr(2,4,gl.UNSIGNED_BYTE,32,24); attr(3,1,gl.FLOAT,32,28)}
                } else if (fresh) {
                    attr(0,2,gl.SHORT,12,0); attr(1,2,gl.SHORT,12,4); attr(2,4,gl.UNSIGNED_BYTE,12,8)
                }
            }
            if (indices.length) {
                item.index ??= gl.createBuffer()
                gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, item.index)
                gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, indices, gl.STATIC_DRAW)
            }
        },
        range(i, start, bytes) {
            // A WebGL buffer used for uniform data can also use COPY_WRITE_BUFFER.
            gl.bindBuffer(gl.COPY_WRITE_BUFFER, ranges[i])
            gl.bufferSubData(gl.COPY_WRITE_BUFFER, start, bytes)
        },
        begin(w, h, clear, post, slot, size, refresh) {
            sceneSlot = slot
            output = !post
            if (canvas.width !== w || canvas.height !== h) {canvas.width = w; canvas.height = h}
            if (post && (width !== w || height !== h)) {
                width = w; height = h
                attachment(scene, color, depth, w, h, LINEAR)
            }
            if (shadowSize !== size) {
                if (size) attachment(sun, shadow, sunDepth, size, size, 0)
                shadowSize = size
            }
            for (let i = 0; i <= 8; ++i) bind(i, textures[i] ?? null)
            if (refresh) {
                bind(9, null)
                start(sun, size, size, [1,1,1,1])
            } else this.scene(clear)
        },
        scene(clear) {
            bind(9, shadowSize ? shadow : null)
            start(output ? null : scene, canvas.width, canvas.height, clear)
        },
        draw(i, shader, mesh, flags, count, instances, layout, offset, maps, base, normal, orm) {
            if (flags & OUTPUT && !output) {
                gl.bindFramebuffer(fb, null)
                gl.depthMask(true)
                gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT)
                if (sceneSlot >= 0) bind(sceneSlot, color)
                output = true
            }
            if (flags !== lastState || (flags & CLEAR_DEPTH)) {state(flags); lastState = flags}
            if (shader !== lastShader) {gl.useProgram(shaders.get(shader)); lastShader = shader}
            if (lastMaps !== maps) {
                bind(10,base ? textures[base] : null)
                bind(11,normal ? textures[normal] : null)
                bind(12,orm ? textures[orm] : null)
                lastMaps=maps
            }
            gl.bindBufferRange(uniform, 8, ranges[1], i * 256, 112)
            const g = meshes.get(mesh)
            gl.bindVertexArray(g.vao)
            if (layout) {
                gl.bindBuffer(array, ranges[0])
                if (layout === 1) attr(0,4,gl.UNSIGNED_BYTE,4,offset,1)
                else {attr(4,4,gl.FLOAT,32,offset,1); attr(5,4,gl.FLOAT,32,offset+16,1)}
            }
            if (g.index) gl.drawElementsInstanced(gl.TRIANGLES, count, g.type, 0, instances)
            else gl.drawArraysInstanced(gl.TRIANGLES, 0, count, instances)
        },
        end() {
            const error = gl.getError()
            if (error || gl.isContextLost()) throw Error("Programmable WebGL frame failed (" + error + ")")
        },
        queueAge(now) {
            if (fence) {
                if (gl.clientWaitSync(fence, 0, 0) === gl.TIMEOUT_EXPIRED) return now - submitted
                gl.deleteSync(fence)
            }
            fence = gl.fenceSync(gl.SYNC_GPU_COMMANDS_COMPLETE, 0)
            gl.flush()
            submitted = now
            return 0
        },
        close() {gl.getExtension("WEBGL_lose_context")?.loseContext()}
    }
    try {programs(api, p, device)} catch (error) {device.close(); throw error}
    return device
}

// The same four vertex/instance layouts as the GL consumers.
const attributes = (...items) => items.map(([shaderLocation, offset, format]) => ({shaderLocation, offset, format}))
const geometryLayouts = [null, {arrayStride: 32, attributes: attributes(
    [0,0,"float32x3"], [1,12,"float32x3"], [2,24,"unorm8x4"], [3,28,"float32"])},
    {arrayStride: 12, attributes: attributes([0,0,"sint16x2"], [1,4,"sint16x2"], [2,8,"unorm8x4"])},
    {arrayStride: 32, attributes: attributes([0,0,"float32x3"], [1,12,"float32x3"], [2,24,"float32x2"])}]
const instanceLayouts = [null, {arrayStride: 4, stepMode: "instance", attributes: attributes([0,0,"uint8x4"])},
    {arrayStride: 32, stepMode: "instance", attributes: attributes([4,0,"float32x4"], [5,16,"float32x4"])}]
function blendMode(flags) {
    const mode = flags & 112
    if (!mode) return undefined
    const color = {srcFactor: mode === 16 ? "src-alpha" : "one",
                   dstFactor: mode === 32 || mode === 64 ? "one" : "one-minus-src-alpha"}
    return {color, alpha: mode === 64 ? {srcFactor: "zero", dstFactor: "one-minus-src-alpha"} : color}
}

export async function programmableGPU(canvas, api, p, capacity, source, options) {
    const gpu = globalThis.navigator?.gpu
    if (!gpu) throw Error("WebGPU unavailable")
    // As with the stock renderer, an initial request can start the GPU
    // process before an adapter is available.
    const preferences = {powerPreference: options.powerPreference ?? "high-performance"}
    const adapter = await gpu.requestAdapter(preferences) ?? await gpu.requestAdapter(preferences)
    if (!adapter) throw Error("No suitable WebGPU adapter")
    if (adapter.limits.maxUniformBuffersPerShaderStage < 10 ||
        adapter.limits.maxSampledTexturesPerShaderStage < 13 || adapter.limits.maxSamplersPerShaderStage < 13 ||
        adapter.limits.minUniformBufferOffsetAlignment > 256 || adapter.limits.maxBufferSize < capacity * 256)
        throw Error("WebGPU programmable pipeline limits unavailable")
    const device = await adapter.requestDevice()
    const ctx = canvas.getContext("webgpu")
    if (!ctx) {device.destroy(); throw Error("WebGPU canvas unavailable")}
    const queue = device.queue, B = GPUBufferUsage, T = GPUTextureUsage
    const format = gpu.getPreferredCanvasFormat()
    const shaders = new Map(), meshes = new Map(), pipelines = new Map(), groups = new Map()
    const blocks = [], textures = Object.create(null), samplers = Object.create(null)
    let lost = false, fault, submitted, encoder, pass, output, post, dest, depth, scene, sceneSlot
    let shadow, sunDepth, mainTarget
    device.lost.then(() => {lost = true})
    device.addEventListener("uncapturederror", event => {fault = event.error})
    function buffer(size, usage) {
        return device.createBuffer({size: Math.ceil(size / 4) * 4, usage: usage | B.COPY_DST})
    }
    function upload(item, name, bytes, usage) {
        if (!bytes.length) return
        if (!item[name] || item[name].size < bytes.length) {
            item[name]?.destroy()
            item[name] = buffer(bytes.length, usage)
        }
        // Three u16 indices occupy six bytes, but GPU queue writes are word aligned.
        if (bytes.length % 4) {
            const padded = new Uint8Array((bytes.length + 3) & ~3)
            padded.set(bytes)
            bytes = padded
        }
        queue.writeBuffer(item[name], 0, bytes)
    }
    function image(w, h, format, usage, mipLevelCount = 1) {
        const texture = device.createTexture({size: [w,h], format, usage, mipLevelCount})
        return {texture, view: texture.createView(), w, h, format}
    }
    const ranges = [buffer(capacity * 32, B.VERTEX), buffer(capacity * 256, B.UNIFORM)]
    const blank = buffer(16384, B.UNIFORM), white = image(1,1,"rgba8unorm",T.TEXTURE_BINDING | T.COPY_DST)
    queue.writeTexture({texture: white.texture}, new Uint8Array([255,255,255,255]), {bytesPerRow:4}, [1,1])
    const linear = device.createSampler({minFilter:"linear", magFilter:"linear"})
    const nearest = device.createSampler()
    const visibility = GPUShaderStage.VERTEX | GPUShaderStage.FRAGMENT
    const entries = Array.from({length: 10}, (_, binding) => ({
        binding, visibility, buffer: {type:"uniform", hasDynamicOffset: binding === 8}
    }))
    for (let i=0; i<13; ++i) {
        entries.push({binding:10+2*i, visibility, texture:{sampleType:"float"}})
        entries.push({binding:11+2*i, visibility, sampler:{type:"filtering"}})
    }
    const layout = device.createBindGroupLayout({entries})
    const pipelineLayout = device.createPipelineLayout({bindGroupLayouts:[layout]})
    function group(useScene,maps,base,normal,orm) {
        const writingShadow = dest === shadow
        const n = maps * 3 + (writingShadow ? 2 : useScene ? 1 : 0)
        if (groups.has(n)) return groups.get(n)
        const entries = Array.from({length:8}, (_, binding) => ({
            binding, resource: {buffer: blocks[binding] ?? blank}
        }))
        entries.push({binding:8, resource:{buffer:ranges[1],size:112}}, {binding:9, resource:{buffer:blocks[9] ?? blank}})
        for (let i=0; i<13; ++i) {
            const slot = i===10 ? base : i===11 ? normal : i===12 ? orm : i
            const t = i === 9 && !writingShadow ? shadow ?? white :
                      useScene && i === sceneSlot ? scene : i>=10 && !slot ? white : textures[slot] ?? white
            entries.push({binding:10+2*i, resource:t.view}, {binding:11+2*i, resource:i===9 ? nearest : samplers[slot] ?? linear})
        }
        const result = device.createBindGroup({layout, entries})
        groups.set(n,result)
        return result
    }
    const downsample = new Map()
    function mipmaps(t, levels) {
        // Use the engine's full-screen blit, including for single-channel type atlases.
        if (!downsample.has(t.format)) downsample.set(t.format, device.createRenderPipeline({
            layout:"auto",
            vertex: {module: device.createShaderModule({code:source(2)}),entryPoint:"main"},
            fragment: {module: device.createShaderModule({code:source(5)}),entryPoint:"main",targets:[{format:t.format}]}
        }))
        const minify = downsample.get(t.format), batch = device.createCommandEncoder()
        const level = i => t.texture.createView({baseMipLevel:i,mipLevelCount:1})
        let prior = level(0)
        for (let i=1; i<levels; ++i) {
            const view = level(i)
            const bind = device.createBindGroup({layout: minify.getBindGroupLayout(0), entries:[
                {binding:0,resource:prior}, {binding:1,resource:linear}
            ]})
            const step = batch.beginRenderPass({colorAttachments:[{view,loadOp:"clear",storeOp:"store"}]})
            step.setPipeline(minify)
            step.setBindGroup(0, bind)
            step.draw(3)
            step.end()
            prior = view
        }
        queue.submit([batch.finish()])
    }
    function pipeline(shader, geo, layout, flags) {
        const target = dest.format
        const key = [shader,geo,layout,flags & ~CLEAR_DEPTH,target].join("/")
        if (pipelines.has(key)) return pipelines.get(key)
        const modules = shaders.get(shader)
        const buffers = [geometryLayouts[geo], instanceLayouts[layout]].filter(Boolean)
        const pipe = device.createRenderPipeline({
            layout:pipelineLayout,
            vertex:{module:modules.vertex,entryPoint:"main",buffers},
            fragment:{module:modules.fragment,entryPoint:"main",targets:[{format:target,blend:blendMode(flags)}]},
            primitive:{cullMode:flags & CULL ? "back" : "none"},
            depthStencil:{format:"depth24plus",depthCompare:flags & TEST ? "less-equal" : "always",
                          depthWriteEnabled:!!(flags & WRITE)}
        })
        pipelines.set(key, pipe)
        return pipe
    }
    function beginPass(target, clear) {
        dest = target
        pass = encoder.beginRenderPass({
            colorAttachments:[{view:target.view,clearValue:clear ?? [0,0,0,1],loadOp:clear ? "clear" : "load",storeOp:"store"}],
            depthStencilAttachment:{view:(target===shadow ? sunDepth : depth).view,
                                    depthLoadOp:"clear",depthClearValue:1,depthStoreOp:"discard"}
        })
    }
    const pending = []
    const host = {
        canvas, adapterInfo:adapter.info, wgsl:true, get programCount() {return shaders.size},
        get lost() {return lost},
        get error() {return fault},
        settle: () => queue.onSubmittedWorkDone(),
        program(id, vertex, fragment) {
            const modules = {}
            for (const [label,code] of [["vertex",vertex],["fragment",fragment]]) {
                const stage = "engine pipeline " + shaders.size + " " + label
                const module = device.createShaderModule({label:stage,code})
                modules[label] = module
                if (module.getCompilationInfo) {
                    const check = module.getCompilationInfo().then(info => {
                        const errors = info.messages.filter(m => m.type === "error")
                        if (errors.length) throw Error(errors.slice(0,3).map(m => stage+" "+m.lineNum+" "+m.message).join("\n"))
                    })
                    // Programs added to a live scene compile after initial setup.
                    // Report their errors through the next frame as well.
                    pending.push(check.catch(error => {fault ??= error}))
                }
            }
            shaders.set(id, modules)
        },
        block(i, bytes) {
            if (!blocks[i]) groups.clear()
            upload(blocks, i, bytes, B.UNIFORM)
        },
        image(i,w,h,channels,flags,first,rows,bytes) {
            const levels = flags & MIPMAPS ? 1 + Math.floor(Math.log2(Math.max(w,h))) : 1
            if (!textures[i]) {
                const mode = flags & TILE ? "repeat" : "clamp-to-edge", filter = flags & LINEAR ? "linear" : "nearest"
                samplers[i] = device.createSampler({minFilter:filter,magFilter:filter,mipmapFilter:filter,addressModeU:mode,addressModeV:mode})
                textures[i] = image(w,h,channels === 1 ? "r8unorm" : "rgba8unorm",
                                   T.TEXTURE_BINDING | T.COPY_DST | (levels>1 ? T.RENDER_ATTACHMENT : 0),levels)
                groups.clear()
            }
            queue.writeTexture({texture:textures[i].texture,origin:[0,first]},bytes,{bytesPerRow:w*channels},[w,rows])
            if (levels > 1) mipmaps(textures[i],levels)
        },
        mesh(id, format, vertices, indices, indexSize) {
            if (!meshes.has(id)) meshes.set(id,{format,type:indexSize===2 ? "uint16" : "uint32"})
            const mesh=meshes.get(id)
            upload(mesh,"vertex",vertices,B.VERTEX)
            upload(mesh,"index",indices,B.INDEX)
        },
        range(i, start, bytes) {queue.writeBuffer(ranges[i],start,bytes)},
        begin(w,h,clear,hasPost,slot,size,refresh) {
            if (fault) throw fault
            if (!depth || depth.w !== w || depth.h !== h) {
                scene?.texture.destroy(); depth?.texture.destroy()
                scene=undefined
                canvas.width=w; canvas.height=h
                ctx.configure({device,format,alphaMode:"opaque"})
                depth=image(w,h,"depth24plus",T.RENDER_ATTACHMENT)
                groups.clear()
            }
            if (hasPost && !scene) {
                scene=image(w,h,"rgba8unorm",T.RENDER_ATTACHMENT | T.TEXTURE_BINDING)
                groups.clear()
            }
            if (sceneSlot!==slot) {sceneSlot=slot; groups.clear()}
            if ((shadow?.w ?? 0) !== size) {
                shadow?.texture.destroy(); sunDepth?.texture.destroy()
                shadow = size ? image(size,size,"rgba8unorm",T.RENDER_ATTACHMENT | T.TEXTURE_BINDING) : undefined
                sunDepth = size ? image(size,size,"depth24plus",T.RENDER_ATTACHMENT) : undefined
                groups.clear()
            }
            output={format,view:ctx.getCurrentTexture().createView()}
            post=false
            encoder=device.createCommandEncoder()
            mainTarget=hasPost ? scene : output
            if (refresh) beginPass(shadow,[1,1,1,1])
            else beginPass(mainTarget, clear)
        },
        scene(clear) {
            pass.end()
            beginPass(mainTarget,clear)
        },
        draw(i,shader,mesh,flags,count,instances,layout,offset,maps,base,normal,orm) {
            if ((flags & OUTPUT) && !post) {
                pass.end()
                beginPass(output,[0,0,0,1])
                post=true
            } else if (flags & CLEAR_DEPTH) {pass.end(); beginPass(dest)}
            const g=meshes.get(mesh)
            pass.setPipeline(pipeline(shader,g.format,layout,flags))
            pass.setBindGroup(0,group(post,maps,base,normal,orm),[i*256])
            if (g.vertex) pass.setVertexBuffer(0,g.vertex)
            if (layout) pass.setVertexBuffer(g.vertex ? 1 : 0,ranges[0],offset)
            if (g.index) {pass.setIndexBuffer(g.index,g.type); pass.drawIndexed(count,instances)}
            else pass.draw(count,instances)
        },
        end() {pass.end(); queue.submit([encoder.finish()])},
        queueAge(now) {
            if (submitted!==undefined) return now-submitted
            submitted=now
            queue.onSubmittedWorkDone().then(() => {submitted=undefined}, error => {fault ??= error})
            return 0
        },
        close() {ctx.unconfigure(); device.destroy()}
    }
    try {
        programs(api,p,host)
        await Promise.all(pending)
        if (fault) throw fault
        return host
    } catch (error) {host.close(); throw error}
}
