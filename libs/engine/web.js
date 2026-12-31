// Device and presentation bridge for the retained Flexscript engine. All
// scene traversal, culling, ordering, LOD and dirty ranges come from Wasm.
import { webGLDevice } from "./webgl.js"
import { webGPUDevice } from "./webgpu.js"
import { firstPersonControls } from "./web-fps.js"
import { programmableGL, programmableGPU, submitPasses } from "./passes.js"

const SOFTWARE = 1, WEBGL2 = 3, WEBGPU = 4, UPLOAD_BYTES = 10n
const decoder = new TextDecoder()
function shader(api, backend, id) {
    const ptr = Number(api[backend === WEBGPU ? "render_shader_wgsl" : "render_shader_gles"](BigInt(id)))
    const bytes = new Uint8Array(api.memory.buffer)
    const end = bytes.indexOf(0, ptr)
    if (!ptr || end <= ptr) throw Error("Missing renderer shader " + id)
    return decoder.decode(bytes.subarray(ptr, end))
}

// Read only the low 32 bits of nonnegative Wasm32 pointers, counts and flags.
// No Wasm calls inside a submission, so memory cannot grow under the views.
function submit(api, packet, device, index = 0, samples = 0, reuse = false) {
    const memory = api.memory.buffer
    const view = new DataView(memory)
    const read = addr => view.getUint32(addr, true)
    const field = offset => read(packet + offset)
    const bytes = (at, len) => new Uint8Array(memory, at, len)
    const w = field(0), h = field(8)
    const shadow = field(24), post = field(112), glass = field(176)
    const mirror = field(208), hdr = field(192)
    const clear = new Float32Array(memory, field(160), 4)
    const ops = field(88), ranges = field(56)
    for (let i = 0; i < field(96); ++i) {
        const op = ops + i * 16, id = read(op)
        if (!read(op + 8)) device.retire(id)
        else device.upload(id, bytes(read(id), read(id + 8)), read(id + 16), read(id + 24), read(id + 32), read(id + 40))
    }
    if (reuse) return
    for (let i = 0; i < field(64); ++i) {
        const offset = read(ranges + i * 16) * 80
        device.instances(offset, bytes(field(40) + offset, read(ranges + i * 16 + 8) * 80))
    }
    for (let i = 0; i < 8; ++i) {
        if (field(128) & (1 << i)) device.uniform(i, bytes(field(32) + i * 256, 256))
    }
    if (field(128) & 256) device.uniform(8, bytes(field(32) + 2048, field(128) & 1024 ? 256 : 128))
    // The light block ends with the world-to-volume transform. The six
    // level descriptors keep the original row and slice strides on edits.
    if (field(128) & 2048) {
        device.uniform(9, bytes(packet + 6336, 32))
        const grid = field(6368)
        device.volume(grid ? read(grid + 264) : 1, grid ? 6 : 1)
    }
    if (field(128) & 4096) {
        for (let i = 0; i < 6; ++i) {
            const b = field(6368) + 256 + i * 64, side = read(b + 8)
            const x = read(b + 16), y = read(b + 24), z = read(b + 32)
            const w = read(b + 40), h = read(b + 48), d = read(b + 56)
            const start = x + side * (y + side * z)
            const size = w + side * (h - 1 + side * (d - 1))
            device.volumeBox(i, side, x, y, z, w, h, d, bytes(read(b) + start, size))
        }
    }
    device.begin(w, h, shadow, post, glass, mirror, hdr, field(168), samples)
    let cmd = field(72)
    const end = cmd + field(80) * 40
    function group(pass) {
        if (cmd === end || read(cmd) !== pass) return
        if (pass === 3 && glass) device.snapshot()
        device.pass(pass)
        while (cmd < end && read(cmd) === pass) {
            const maps = read(cmd + 16)
            device.draw(read(cmd + 8), maps, read(cmd + 24), read(cmd + 32),
                maps && read(maps), maps && read(maps + 8), maps && read(maps + 16))
            cmd += 40
        }
    }
    if (field(120)) { device.target("shadow", [1, 1, 1, 1]); group(0) }
    if (field(216)) { device.target("mirror", [0, 0, 0, 0]); group(7) }
    device.target("main", clear)
    if (field(128) & 512) device.sky()
    for (let pass = 1; pass <= 5; ++pass) group(pass)
    if (cmd !== end) throw Error("Unknown engine pass order")
    if (samples) device.accumulate(index === 0)
    if (post && (!samples || index + 1 === samples)) {
        const src = samples ? "sum" : "main"
        device.filter(11, src, "bright")
        device.filter(12, "bright", "blur")
        device.filter(10, src, "screen", "blur")
    }
    device.end()
}

// Use a private drawing surface. Once an HTMLCanvasElement owns one context
// type it cannot switch types after a lost device. The public canvas stays
// stable for input, sizing, screenshots and software fallback.
function surface(canvas, width, height) {
    if (typeof OffscreenCanvas !== "undefined") return new OffscreenCanvas(width, height)
    const scratch = canvas.ownerDocument.createElement("canvas")
    scratch.width = width
    scratch.height = height
    return scratch
}

// Pass a WebAssembly.Instance or instantiateFlexscript result, plus the
// engine_create handle. The returned host owns the device, not the scene.
export async function connectEngine(canvas, instance, handle, options = {}) {
    const api = instance.exports
    const e = BigInt(handle)
    if (!e || !api.engine_running(e)) throw Error("A live Flexscript engine is required")
    const packet = Number(api.engine_packet(e))
    const passes = Number(api.engine_pass_packet?.(e) ?? 0)
    const request = Number(api.engine_requested_backend(e))
    const capacity = new DataView(api.memory.buffer).getUint32(packet + 104, true)
    const output = canvas.getContext("2d", { alpha: false })
    if (!output) throw Error("A fresh presentation canvas is required")
    let width, height, displayWidth, displayHeight, image, device, backend, presented, controls
    let closed = false, switches = 0, generation = 0
    function present() {
        if (backend === WEBGPU && device.canvas.transferToImageBitmap) {
            const bitmap = device.canvas.transferToImageBitmap()
            try { output.drawImage(bitmap, 0, 0) } finally { bitmap.close() }
        } else output.drawImage(device.canvas, 0, 0)
    }
    // Use browser client coordinates. The renderer may have temporarily
    // reduced the backing resolution independently of CSS and device DPR.
    function hit(query, x, y) {
        if (closed || !Number.isFinite(x) || !Number.isFinite(y)) return 0n
        const rect = canvas.getBoundingClientRect()
        if (!rect.width || !rect.height) return 0n
        const u = (x - rect.left) / rect.width, v = (y - rect.top) / rect.height
        if (u < 0 || u >= 1 || v < 0 || v >= 1) return 0n
        return query(e, BigInt(Math.floor(u * width)), BigInt(Math.floor(v * height)))
    }
    function resize(fit = false, planned = false) {
        let w = Number(api.engine_width(e)), h = Number(api.engine_height(e))
        // An explicit engine_resize from the application establishes a
        // new display size. A temporary reduction must never compound.
        if (!planned && (w !== width || h !== height)) {
            displayWidth = w
            displayHeight = h
        }
        if (fit && options.adaptiveResolution !== false) {
            if (!api.engine_fit(e, BigInt(displayWidth), BigInt(displayHeight))) throw Error("Invalid engine viewport")
            w = Number(api.engine_width(e))
            h = Number(api.engine_height(e))
        }
        if (w !== width || h !== height || canvas.width !== w || canvas.height !== h) {
            width = canvas.width = w
            height = canvas.height = h
            image = null
            presented = undefined
        }
    }
    function attach(kind, next) {
        if (closed || !api.engine_browser_attach(e, BigInt(kind), next?.hdr ? 1n : 0n)) {
            next?.close()
            throw Error("Incompatible engine backend")
        }
        ++generation
        presented = undefined
        device?.close()
        device = next
        backend = kind
        if (kind === WEBGPU && !request) {
            api.engine_browser_tracer(e, BigInt(next.rays?.limit ?? (next.rayError ? -1 : 0)))
            if (next.rayError) options.onFallback?.(next.rayError)
        }
    }
    function fallback(error, previous) {
        if (request) throw error
        ++switches
        options.onFallback?.(error)
        if (previous === WEBGPU) return selectGL()
        if (passes) throw error
        attach(SOFTWARE, null)
    }
    function selectGL() {
        try {
            const target = surface(canvas, width, height)
            attach(WEBGL2, passes ? programmableGL(target, api, passes, capacity) :
                webGLDevice(target, id => shader(api, WEBGL2, id), capacity))
        } catch (error) { fallback(error, WEBGL2) }
    }
    async function select() {
        if (closed) throw Error("Engine presenter is closed")
        resize()
        if (request === SOFTWARE) return attach(SOFTWARE, null)
        if (request === WEBGL2) return selectGL()
        try {
            const target = surface(canvas, width, height)
            const source = id => shader(api, WEBGPU, id)
            const gpu = passes ? await programmableGPU(target, api, passes, capacity, source, options) :
                await webGPUDevice(target, source, capacity, request ? {...options, rayTracing:false} : options)
            attach(WEBGPU, gpu)
        } catch (error) { fallback(error, WEBGPU) }
    }
    await select()
    const host = {
        get backend() { return ["", "software", "", "webgl2", "webgpu"][backend] },
        get adapterInfo() { return device?.adapterInfo },
        get refining() { return !closed && !!api.engine_refining(e) },
        settle: async () => { await device?.settle?.() },
        pick: (x, y) => hit(api.engine_pick, x, y),
        focusAt: (x, y) => hit(api.engine_focus_at, x, y),
        firstPerson(settings) {
            if (closed) throw Error("The canvas host is closed")
            controls?.close()
            controls = firstPersonControls(canvas, api, e, settings)
            return controls
        },
        restore: select,
        render({force = false} = {}) {
            if (closed || !api.engine_running(e)) return false
            ++generation
            // A cache-only redraw also interrupts an outstanding exposure.
            device?.rays?.endFilm()
            const start = performance.now()
            let recovered = false
            for (;;) {
                const before = performance.now()
                try {
                    if (device?.error) throw device.error
                    if (device?.lost) throw Error("Graphics device lost")
                    resize(true)
                    if (!api.engine_browser_plan(e)) {
                        if (api.engine_frame_invalid(e)) return false
                        throw Error("Frame exceeds the available resources")
                    }
                    const planned = performance.now()
                    // The ray planner can fit the sensor after measuring
                    // the scene, even if a later check selects raster.
                    if (device?.rays) resize(false, true)
                    // The public 2D canvas keeps the last image across
                    // compositor frames, even after transferToImageBitmap.
                    const revision = api.engine_revision(e)
                    const reused = !force && presented === revision && !api.engine_stat(e, UPLOAD_BYTES)
                    if (device) {
                        const rays = device.rays && api.engine_browser_rays(e)
                        if (rays) {
                            if (!reused) device.rays.submit(api, rays, {publish: true})
                        } else if (passes) {
                            if (!reused) submitPasses(api, packet, passes, device)
                        } else {
                            device.rays?.reset()
                            submit(api, packet, device, 0, 0, reused)
                        }
                        if (!reused) present()
                    } else {
                        if (!api.engine_browser_draw(e)) throw Error("Software rendering failed")
                        if (!reused) {
                            const at = Number(api.engine_rgba(e))
                            image ??= output.createImageData(width, height)
                            image.data.set(new Uint8Array(api.memory.buffer, at, width * height * 4))
                            output.putImageData(image, 0, 0)
                        }
                    }
                    const end = performance.now()
                    const us = BigInt(Math.round((end - start) * 1000))
                    const plan = BigInt(Math.round((planned - before) * 1000))
                    // Track one outstanding fence without draining the queue.
                    // Background tabs and idle frames do not add pressure.
                    const delay = device && !reused && !globalThis.document?.hidden ? device.queueAge(end) : 0
                    api.engine_presented(e, us, plan, BigInt(switches), BigInt(reused), BigInt(Math.round(delay * 1000)))
                    const motion = device?.rays && !reused && api.engine_browser_motion(e)
                    if (motion && !globalThis.document?.hidden) {
                        const current = device
                        current.settle().then(() => {
                            if (!closed && device === current && !globalThis.document?.hidden)
                                api.engine_browser_completed(e, motion, BigInt(Math.round((performance.now()-start)*1000)))
                        }, () => {}) // The next render handles device loss.
                    }
                    presented = revision
                    switches = 0
                    return true
                } catch (error) {
                    if (!device || error instanceof WebAssembly.RuntimeError) throw error
                    if (passes && backend === WEBGL2 && device.lost && !recovered) {
                        // Keep the public input surface and scene across context loss.
                        recovered = true
                        ++switches
                        selectGL()
                        continue
                    }
                    if (device.rays && !device.lost && api.engine_browser_rays(e)) {
                        device.rays.reset()
                        api.engine_browser_tracer(e, -1n)
                        options.onFallback?.(error)
                        ++switches
                        presented = undefined
                        continue
                    }
                    fallback(error, backend)
                }
            }
        },
        // Optional event-driven loop. Wait for device completion and a
        // display tick, without competing with an edit, export or restore.
        async refine({signal, onProgress} = {}) {
            let token = generation
            while (host.refining && !signal?.aborted) {
                const revision = api.engine_revision(e)
                await Promise.all([new Promise(requestAnimationFrame), host.settle()])
                if (closed || token !== generation || signal?.aborted ||
                    api.engine_revision(e) !== revision || !host.refining) return false
                if (!host.render()) return false
                token = generation
                if (onProgress) {
                    const submitted = api.engine_revision(e)
                    onProgress(Number(api.engine_preview_samples(e)))
                    if (closed || token !== generation || api.engine_revision(e) !== submitted) return false
                }
            }
            return !closed && !signal?.aborted
        },
        // Yield between samples. A render, device switch, scene edit or
        // close cancels the exposure without publishing a partial image.
        async expose({samples, aperture = 0, focus = 0, softness = 0, signal, onProgress,
                      shutterUs = 0, onPose} = {}) {
            const software = backend === SOFTWARE
            if (closed || signal?.aborted || (!software && !device?.hdr) || !api.engine_running(e)) return false
            const automatic = samples == null || samples === 0
            if (automatic) samples = Number(shutterUs ? api.engine_browser_raster_samples(e) : api.engine_photo_samples(e))
            if (!Number.isInteger(samples) || samples < 2 || samples > 256) return false
            if (!Number.isInteger(shutterUs) || shutterUs < 0 || shutterUs > 1e9 ||
                (shutterUs && typeof onPose !== "function")) return false
            if (![aperture, focus, softness].every(Number.isSafeInteger)) return false
            const settings = [samples, aperture, focus, softness].map(BigInt)
            const token = ++generation
            const start = performance.now()
            const micros = ms => BigInt(Math.round(ms * 1000))
            // A photo uses the requested viewport, independent of temporary
            // preview scaling. Leave the public canvas intact until resolve.
            const oldW = Number(api.engine_width(e)), oldH = Number(api.engine_height(e))
            const fitted = oldW === width && oldH === height
            const w = fitted ? displayWidth : oldW, h = fitted ? displayHeight : oldH
            let revision = api.engine_revision(e)
            const currentSize = () => Number(api.engine_width(e)) === w && Number(api.engine_height(e)) === h
            const canceled = () => closed || signal?.aborted || token !== generation ||
                api.engine_revision(e) !== revision
            const bytes = BigInt(w * h * 4)
            let out = 0n, complete = false, film = 0n
            const rays = device?.rays
            try {
                if (!software) {
                    rays?.endFilm()
                    api.engine_browser_prepare_photo(e, BigInt(!!shutterUs))
                }
                if (rays && !shutterUs) {
                    const before = performance.now()
                    film = api.engine_browser_ray_photo(e, ...settings, BigInt(w), BigInt(h))
                    revision = api.engine_revision(e)
                    if (film) {
                        const plan = performance.now() - before
                        const tiles = new DataView(api.memory.buffer).getUint32(Number(film)+80,true)
                        const steps = samples * tiles
                        for (let j=0; j<steps; ++j) {
                            if (canceled() || !api.engine_browser_ray_step(e, BigInt(j))) return false
                            try {
                                if (device.lost) throw Error("Graphics device lost")
                                rays.submit(api, film, {start: j===0, finish: (j+1)%samples===0})
                                await device.settle()
                                if (canceled()) return false
                                if (device.lost) throw Error("Graphics device lost")
                                if (j+1===steps) {
                                    rays.publishFilm()
                                    // The film sensor is independent of the
                                    // interactive viewport and picking size.
                                    if (canvas.width !== w) canvas.width = w
                                    if (canvas.height !== h) canvas.height = h
                                    present()
                                    presented = undefined
                                    complete = !!api.engine_browser_ray_exposed(e, micros(performance.now()-start), micros(plan))
                                    if (!complete) return false
                                }
                            } catch (error) {
                                if (canceled()) return false
                                if (error instanceof WebAssembly.RuntimeError) throw error
                                if (device.lost) {
                                    fallback(error, backend)
                                    host.render()
                                    return false
                                }
                                // A failed compute submission cannot contribute to a
                                // raster exposure. Restart from its first sample.
                                api.engine_browser_tracer(e, -1n)
                                api.engine_browser_prepare_photo(e, 0n)
                                rays.reset()
                                film = 0n
                                presented = undefined
                                options.onFallback?.(error)
                                break
                            }
                            if ((j+1)%tiles === 0) onProgress?.((j+1)/tiles, samples)
                        }
                        if (complete) return true
                    }
                    if (automatic) {
                        samples = Number(api.engine_browser_raster_samples(e))
                        settings[0] = BigInt(samples)
                    }
                }
                // Raster samples render through the ordinary view.
                if (!api.engine_resize(e, BigInt(w), BigInt(h))) return false
                revision = api.engine_revision(e)
                if (software) {
                    out = api.engine_buffer(bytes)
                    if (!out) return false
                }
                for (let i=0; i<samples; ++i) {
                    if (i) await new Promise(requestAnimationFrame)
                    if (canceled()) return false
                    // Allow synchronous scene edits only inside the pose callback.
                    // The same shutter strata drive native and browser exports.
                    if (shutterUs) {
                        const dt = api.engine_shutter_offset(BigInt(i), settings[0], BigInt(shutterUs))
                        const posed = onPose(Number(dt), i, samples)
                        if (closed || token !== generation || signal?.aborted || posed === false || posed?.then ||
                            !currentSize()) return false
                    }
                    const before = performance.now()
                    const ok = software ? api.engine_shutter_sample(e, out, BigInt(i), ...settings)
                                        : api.engine_browser_sample(e, BigInt(i), ...settings)
                    if (!ok) return false
                    revision = api.engine_revision(e)
                    const planned = performance.now()
                    if (!software) {
                        try {
                            if (device.lost) throw Error("Graphics device lost")
                            device.rays?.reset()
                            submit(api, packet, device, i, samples)
                            await device.settle?.()
                            if (canceled()) return false
                            if (device.lost) throw Error("Graphics device lost")
                        } catch (error) {
                            if (canceled()) return false
                            fallback(error, backend)
                            host.render()
                            return false
                        }
                    }
                    if (i+1 === samples) {
                        resize()
                        if (software) {
                            image ??= output.createImageData(w, h)
                            image.data.set(new Uint8Array(api.memory.buffer, Number(out), Number(bytes)))
                            output.putImageData(image, 0, 0)
                        } else present()
                        const end = performance.now()
                        api.engine_browser_exposed(e, BigInt(samples), micros(end-before),
                            software ? 0n : micros(planned-before), micros(end-start))
                        complete = true
                    }
                    onProgress?.(i+1, samples)
                }
                return true
            } finally {
                if (film && !closed && token === generation) {
                    rays.endFilm()
                    if (!complete) api.engine_shutter_cancel(e)
                }
                if (out) api.engine_buffer_free(out, bytes)
                if (!complete && !closed && token === generation) {
                    if (software) api.engine_shutter_cancel(e)
                    if ((oldW !== w || oldH !== h) && currentSize())
                        api.engine_resize(e, BigInt(oldW), BigInt(oldH))
                }
            }
        },
        close() {
            ++generation
            controls?.close()
            controls = null
            if (!closed && api.engine_running(e)) {
                api.engine_shutter_cancel(e)
                if (device?.rays) api.engine_browser_tracer(e, 0n)
            }
            if (!closed) device?.close()
            closed = true
            device = null
            image = null
        }
    }
    return host
}
