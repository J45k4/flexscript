// WebGL 2 lacks firstInstance. Move the five instance attribute offsets
// together once per batch. Mesh attributes and immutable geometry stay put.
export function webGLDevice(canvas, source, capacity) {
    const gl = canvas.getContext("webgl2", { alpha: true, antialias: false, premultipliedAlpha: false })
    if (!gl) throw Error("WebGL 2 unavailable")
    const hdr = !!gl.getExtension("EXT_color_buffer_float")
    let fence, submitted, volume, volumeWidth
    const assets = new Map(), programs = new Map(), targets = new Map()
    const max = Math.min(gl.getParameter(gl.MAX_TEXTURE_SIZE), gl.getParameter(gl.MAX_RENDERBUFFER_SIZE))
    const array = gl.ARRAY_BUFFER, uniform = gl.UNIFORM_BUFFER, tex = gl.TEXTURE_2D
    const fb = gl.FRAMEBUFFER
    const bind = (unit, texture) => {
        gl.activeTexture(gl.TEXTURE0 + unit)
        gl.bindTexture(tex, texture)
    }
    function program(id) {
        if (programs.has(id)) return programs.get(id)
        const p = gl.createProgram()
        for (const [type, index] of [[gl.VERTEX_SHADER, id === 9 || id === 14 ? 8 : 2], [gl.FRAGMENT_SHADER, id]]) {
            const s = gl.createShader(type)
            gl.shaderSource(s, source(index))
            gl.compileShader(s)
            if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(s))
            gl.attachShader(p, s)
            gl.deleteShader(s)
        }
        gl.linkProgram(p)
        if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw Error(gl.getProgramInfoLog(p))
        gl.useProgram(p)
        gl.uniformBlockBinding(p, gl.getUniformBlockIndex(p, "sw_block0"), 0)
        if (id === 9) {
            gl.uniformBlockBinding(p, gl.getUniformBlockIndex(p, "sw_block15"), 1)
            gl.uniform1i(gl.getUniformLocation(p, "sw_r4016"), 14)
        }
        for (const unit of [1, 3, 5, 7, 9, 11, 13]) gl.uniform1i(gl.getUniformLocation(p, "sw_r" + (4000 + unit)), unit)
        programs.set(id, p)
        return p
    }
    function buffer(type, data, usage) {
        const b = gl.createBuffer()
        gl.bindBuffer(type, b)
        gl.bufferData(type, data, usage)
        return b
    }
    function texture(w, h, pixels, linear = true, floating = false, levels = 1) {
        if (w > max || h > max) throw Error("WebGL texture exceeds device limit")
        const t = gl.createTexture()
        bind(0, t)
        gl.texStorage2D(tex, levels, floating ? gl.RGBA16F : gl.RGBA8, w, h)
        if (pixels) gl.texSubImage2D(tex, 0, 0, 0, w, h, gl.RGBA, gl.UNSIGNED_BYTE, pixels)
        for (const key of [gl.TEXTURE_MIN_FILTER, gl.TEXTURE_MAG_FILTER]) gl.texParameteri(tex, key, linear ? gl.LINEAR : gl.NEAREST)
        for (const key of [gl.TEXTURE_WRAP_S, gl.TEXTURE_WRAP_T]) gl.texParameteri(tex, key, gl.CLAMP_TO_EDGE)
        if (levels > 1) {
            gl.generateMipmap(tex)
            gl.texParameteri(tex, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR)
        }
        return t
    }
    function releaseTarget(t) {
        gl.deleteTexture(t.texture)
        if (t.depth) gl.deleteRenderbuffer(t.depth)
        if (t.frame) gl.deleteFramebuffer(t.frame)
    }
    function ensure(name, w, h, floating, depth) {
        const old = targets.get(name)
        if (old && w === old.w && h === old.h && floating === old.floating) return
        if (old) { releaseTarget(old); targets.delete(name) }
        if (!w) return
        const t = { w, h, floating, texture: texture(w, h, null, name !== "shadow", floating) }
        targets.set(name, t)
        if (name === "copy") return
        t.frame = gl.createFramebuffer()
        gl.bindFramebuffer(fb, t.frame)
        gl.framebufferTexture2D(fb, gl.COLOR_ATTACHMENT0, tex, t.texture, 0)
        if (depth) {
            t.depth = gl.createRenderbuffer()
            gl.bindRenderbuffer(gl.RENDERBUFFER, t.depth)
            gl.renderbufferStorage(gl.RENDERBUFFER, gl.DEPTH_COMPONENT24, w, h)
            gl.framebufferRenderbuffer(fb, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, t.depth)
        }
        if (gl.checkFramebufferStatus(fb) !== gl.FRAMEBUFFER_COMPLETE) throw Error("Incomplete WebGL target " + name)
    }
    function retire(id) {
        const a = assets.get(id)
        if (!a) return
        if (a.buffer) { gl.deleteVertexArray(a.vao); gl.deleteBuffer(a.buffer) }
        else gl.deleteTexture(a.texture)
        assets.delete(id)
    }
    const instance = buffer(array, capacity * 80, gl.DYNAMIC_DRAW)
    const blocks = Array.from({length: 9}, (_, i) => buffer(uniform, i === 8 ? 288 : 256, gl.DYNAMIC_DRAW))
    gl.bindBufferBase(uniform, 1, blocks[8])
    const white = texture(1, 1, new Uint8Array([255, 255, 255, 255]))
    const sample = name => targets.get(name)?.texture ?? white
    const meshProgram = program(9)
    gl.depthFunc(gl.LEQUAL)
    gl.blendFuncSeparate(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA, gl.ZERO, gl.ONE)
    const api = {
        canvas, hdr, retire,
        get lost() { return gl.isContextLost() },
        upload(id, data, count, w, h, levels) {
            if (!count) { assets.set(id, { texture: texture(w, h, data, true, false, levels) }); return }
            const existing = assets.get(id)
            if (existing) {
                gl.bindBuffer(array, existing.buffer)
                gl.bufferSubData(array, 0, data)
                return
            }
            const vao = gl.createVertexArray()
            gl.bindVertexArray(vao)
            assets.set(id, { vao, count, buffer: buffer(array, data, w ? gl.DYNAMIC_DRAW : gl.STATIC_DRAW) })
            for (let i = 0; i < 8; ++i) {
                gl.enableVertexAttribArray(i)
                if (i < 3) gl.vertexAttribPointer(i, i === 2 ? 2 : 3, gl.FLOAT, false, 32, i * 12)
                else gl.vertexAttribDivisor(i, 1)
            }
        },
        instances(offset, data) { gl.bindBuffer(array, instance); gl.bufferSubData(array, offset, data) },
        uniform(pass, data) {
            gl.bindBuffer(uniform, blocks[Math.min(pass, 8)])
            gl.bufferSubData(uniform, pass === 9 ? 256 : 0, data)
        },
        volume(side, levels) {
            if (volumeWidth === side) return
            if (volume) gl.deleteTexture(volume)
            volume = gl.createTexture()
            volumeWidth = side
            const t = gl.TEXTURE_3D
            gl.activeTexture(gl.TEXTURE0 + 14)
            gl.bindTexture(t, volume)
            gl.texStorage3D(t, levels, gl.R8, side, side, side)
            gl.texParameteri(t, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR)
            gl.texParameteri(t, gl.TEXTURE_MAG_FILTER, gl.LINEAR)
            for (const key of [gl.TEXTURE_WRAP_S, gl.TEXTURE_WRAP_T, gl.TEXTURE_WRAP_R])
                gl.texParameteri(t, key, gl.CLAMP_TO_EDGE)
        },
        volumeBox(level, side, x, y, z, w, h, d, data) {
            gl.activeTexture(gl.TEXTURE0 + 14)
            gl.pixelStorei(gl.UNPACK_ROW_LENGTH, side)
            gl.pixelStorei(gl.UNPACK_IMAGE_HEIGHT, side)
            gl.texSubImage3D(gl.TEXTURE_3D, level, x, y, z, w, h, d, gl.RED, gl.UNSIGNED_BYTE, data)
            gl.pixelStorei(gl.UNPACK_ROW_LENGTH, 0)
            gl.pixelStorei(gl.UNPACK_IMAGE_HEIGHT, 0)
        },
        begin(w, h, shadow, post, glass, mirror, floating, env, samples) {
            if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h }
            ensure("main", post * w, h, floating, true)
            ensure("copy", glass * w, h, floating, false)
            ensure("shadow", shadow, shadow, false, true)
            ensure("mirror", mirror * Math.ceil(w / 2), Math.ceil(h / 2), true, true)
            ensure("sum", samples ? w : 0, h, true, false)
            for (const key of ["bright", "blur"]) ensure(key, post * Math.ceil(w / 4), Math.ceil(h / 4), floating, false)
            gl.useProgram(meshProgram)
            bind(5, assets.get(env)?.texture ?? white)
            bind(7, white)
            gl.bindBuffer(array, instance)
        },
        target(name, clear) {
            const t = targets.get(name)
            gl.bindFramebuffer(fb, t?.frame ?? null)
            gl.viewport(0, 0, t?.w ?? canvas.width, t?.h ?? canvas.height)
            gl.colorMask(true, true, true, true)
            gl.depthMask(true)
            if (clear) {
                gl.clearColor(...clear)
                gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT)
            }
            bind(3, name === "shadow" ? white : sample("shadow"))
            bind(9, name === "main" ? sample("mirror") : white)
        },
        pass(pass) {
            if (pass !== 6) gl.useProgram(pass <= 1 ? program(14) : meshProgram)
            gl.bindBufferBase(uniform, 0, blocks[pass])
            const write = pass !== 1
            gl.colorMask(write, write, write, write)
            gl.depthMask(pass <= 2 || pass === 7)
            if (pass === 5 || pass === 6) gl.disable(gl.DEPTH_TEST)
            else gl.enable(gl.DEPTH_TEST)
            if (pass >= 3 && pass <= 5) gl.enable(gl.BLEND)
            else gl.disable(gl.BLEND)
        },
        sky() {
            api.pass(6)
            gl.useProgram(program(13))
            gl.bindVertexArray(null)
            gl.drawArrays(gl.TRIANGLES, 0, 3)
            gl.useProgram(meshProgram)
        },
        draw(mesh, maps, first, count, texture, normal, orm) {
            const a = assets.get(mesh)
            gl.bindVertexArray(a.vao)
            for (let i = 0; i < 5; ++i) gl.vertexAttribPointer(i + 3, 4, gl.FLOAT, false, 80, first * 80 + i * 16)
            bind(1, assets.get(texture)?.texture ?? white)
            bind(11, assets.get(normal)?.texture ?? white)
            bind(13, assets.get(orm)?.texture ?? white)
            gl.drawArraysInstanced(gl.TRIANGLES, 0, a.count, count)
        },
        snapshot() {
            bind(7, sample("copy"))
            gl.copyTexSubImage2D(tex, 0, 0, 0, 0, 0, canvas.width, canvas.height)
        },
        accumulate(first) {
            api.target("sum", first ? [0, 0, 0, 0] : null)
            api.pass(6)
            gl.useProgram(program(10))
            bind(1, sample("main"))
            bind(3, white)
            gl.bindVertexArray(null)
            gl.enable(gl.BLEND)
            gl.blendFunc(gl.ONE, gl.ONE)
            gl.drawArrays(gl.TRIANGLES, 0, 3)
            gl.disable(gl.BLEND)
            gl.blendFuncSeparate(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA, gl.ZERO, gl.ONE)
        },
        filter(id, src, dst, extra) {
            api.target(dst, [0, 0, 0, 1])
            api.pass(6)
            gl.useProgram(program(id))
            bind(1, sample(src))
            bind(3, sample(extra))
            gl.bindVertexArray(null)
            gl.drawArrays(gl.TRIANGLES, 0, 3)
        },
        end() {
            const error = gl.getError()
            if (error || gl.isContextLost()) throw Error("WebGL frame failed (" + error + ")")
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
        close() {
            if (fence) gl.deleteSync(fence)
            for (const id of assets.keys()) retire(id)
            for (const t of targets.values()) releaseTarget(t)
            for (const p of programs.values()) gl.deleteProgram(p)
            for (const b of blocks) gl.deleteBuffer(b)
            gl.deleteBuffer(instance)
            gl.deleteTexture(white)
            if (volume) gl.deleteTexture(volume)
            gl.getExtension("WEBGL_lose_context")?.loseContext()
        }
    }
    return api
}
