// Device adapter for the same vertex stream and uniform blocks as game_draw.
// All simulation, mesh generation, transforms and pass selection live in Wasm.
function gameWebDevice(canvas, shaders, resolution, uniforms=[]) {
    const gl = canvas.getContext("webgl2", {alpha:false, antialias:true})
    if (!gl) throw Error("WebGL 2 is unavailable. Try the native game.")
    function program(vertex, fragment) {
        const p = gl.createProgram()
        for (const [type, source] of [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]]) {
            const shader = gl.createShader(type)
            gl.shaderSource(shader, source)
            gl.compileShader(shader)
            if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(shader))
            gl.attachShader(p, shader)
            gl.deleteShader(shader)
        }
        gl.linkProgram(p)
        if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw Error(gl.getProgramInfoLog(p))
        for (const binding of [0,1,...uniforms]) {
            const block = gl.getUniformBlockIndex(p, "sw_block"+binding)
            if (block !== gl.INVALID_INDEX) gl.uniformBlockBinding(p, block, binding)
        }
        return p
    }
    const surface = program(shaders[0], shaders[1])
    const depth = program(shaders[2], shaders[3])
    const matrices = [gl.createBuffer(), gl.createBuffer()]
    for (const binding of uniforms) matrices[binding]=gl.createBuffer()
    const buffer = gl.createBuffer()
    gl.bindBuffer(gl.ARRAY_BUFFER, buffer)
    gl.vertexAttribPointer(0,3,gl.SHORT,false,16,0)
    gl.vertexAttribPointer(1,3,gl.SHORT,true,16,6)
    gl.vertexAttribPointer(2,4,gl.UNSIGNED_BYTE,true,16,12)
    for (const index of [0,1,2]) gl.enableVertexAttribArray(index)
    const texture = gl.createTexture()
    gl.activeTexture(gl.TEXTURE2)
    gl.bindTexture(gl.TEXTURE_2D,texture)
    gl.texStorage2D(gl.TEXTURE_2D,1,gl.DEPTH_COMPONENT24,resolution,resolution)
    for (const param of [gl.TEXTURE_MIN_FILTER, gl.TEXTURE_MAG_FILTER]) gl.texParameteri(gl.TEXTURE_2D,param,gl.NEAREST)
    for (const param of [gl.TEXTURE_WRAP_S,gl.TEXTURE_WRAP_T]) gl.texParameteri(gl.TEXTURE_2D,param,gl.CLAMP_TO_EDGE)
    const target = gl.createFramebuffer()
    gl.bindFramebuffer(gl.FRAMEBUFFER,target)
    gl.framebufferTexture2D(gl.FRAMEBUFFER,gl.DEPTH_ATTACHMENT,gl.TEXTURE_2D,texture,0)
    gl.drawBuffers([gl.NONE])
    gl.readBuffer(gl.NONE)
    if (gl.checkFramebufferStatus(gl.FRAMEBUFFER)!==gl.FRAMEBUFFER_COMPLETE) throw Error("Depth buffer unavailable")
    gl.useProgram(surface)
    gl.uniform1i(gl.getUniformLocation(surface,"sw_r4002"),2)
    gl.enable(gl.DEPTH_TEST)
    gl.enable(gl.CULL_FACE)
    // Optional ordered passes describe contiguous ranges in the same VBO.
    // Values are exclusive ends supplied by the game. Extra blocks are vec4s.
    return function draw(memory,vertices,count,view,light,casters,passes) {
        gl.bufferData(gl.ARRAY_BUFFER,new Uint8Array(memory,vertices,count*16),gl.STREAM_DRAW)
        for (const [index,offset] of [view,light].entries()) {
            gl.bindBuffer(gl.UNIFORM_BUFFER,matrices[index])
            gl.bufferData(gl.UNIFORM_BUFFER,new Uint8Array(memory,offset,64),gl.DYNAMIC_DRAW)
            gl.bindBufferBase(gl.UNIFORM_BUFFER,index,matrices[index])
        }
        for (const [i,binding] of uniforms.entries()) {
            gl.bindBuffer(gl.UNIFORM_BUFFER,matrices[binding])
            gl.bufferData(gl.UNIFORM_BUFFER,new Uint8Array(memory,passes.uniforms+16*i,16),gl.DYNAMIC_DRAW)
            gl.bindBufferBase(gl.UNIFORM_BUFFER,binding,matrices[binding])
        }
        gl.bindFramebuffer(gl.FRAMEBUFFER,target)
        gl.viewport(0,0,resolution,resolution)
        gl.clear(gl.DEPTH_BUFFER_BIT)
        gl.useProgram(depth)
        const first=passes?.firstCaster ?? 0
        gl.drawArrays(gl.TRIANGLES,first,casters-first)
        gl.bindFramebuffer(gl.FRAMEBUFFER,null)
        gl.viewport(0,0,canvas.width,canvas.height)
        gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT)
        gl.useProgram(surface)
        if (!passes) return gl.drawArrays(gl.TRIANGLES,0,count)
        const {opaque,transparent,overlay}=passes
        gl.disable(gl.CULL_FACE)
        gl.drawArrays(gl.TRIANGLES,0,opaque)
        gl.enable(gl.BLEND)
        gl.blendFunc(gl.SRC_ALPHA,gl.ONE_MINUS_SRC_ALPHA)
        gl.depthMask(false)
        gl.drawArrays(gl.TRIANGLES,opaque,transparent-opaque)
        gl.depthMask(true)
        gl.disable(gl.BLEND)
        gl.drawArrays(gl.TRIANGLES,transparent,overlay-transparent)
        gl.disable(gl.DEPTH_TEST)
        gl.enable(gl.BLEND)
        gl.drawArrays(gl.TRIANGLES,overlay,count-overlay)
        gl.disable(gl.BLEND)
        gl.enable(gl.DEPTH_TEST)
        gl.enable(gl.CULL_FACE)
    }
}

async function gameWebXR(canvas, gl, drawEye) {
    if (!navigator.xr || !await navigator.xr.isSessionSupported("immersive-vr")) {
        throw Error("WebXR immersive-vr is unavailable");
    }
    if (gl.makeXRCompatible) await gl.makeXRCompatible();
    const session = await navigator.xr.requestSession("immersive-vr", {
        optionalFeatures: ["local-floor", "hand-tracking"]
    });
    const layer = new XRWebGLLayer(session, gl);
    session.updateRenderState({baseLayer: layer});
    const space = await session.requestReferenceSpace("local");
    function onFrame(time, frame) {
        session.requestAnimationFrame(onFrame);
        const pose = frame.getViewerPose(space);
        if (!pose) return;
        const hands = {};
        if (typeof frame.getJointPose === "function") {
            for (const src of frame.session.inputSources) {
                if (!src.hand) continue;
                const joints = [];
                for (const jointSpace of src.hand.values()) {
                    const jp = frame.getJointPose(jointSpace, space);
                    joints.push(jp ? {
                        position: jp.transform.position,
                        orientation: jp.transform.orientation,
                        radius: jp.radius ?? 0.01
                    } : null);
                }
                hands[src.handedness] = joints;
            }
        }
        gl.bindFramebuffer(gl.FRAMEBUFFER, layer.framebuffer);
        gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
        for (let i = 0; i < pose.views.length; i++) {
            const view = pose.views[i];
            const vp = layer.getViewport(view);
            gl.viewport(vp.x, vp.y, vp.width, vp.height);
            drawEye(i, view, vp, frame.session.inputSources, hands);
        }
    }
    session.requestAnimationFrame(onFrame);
    return session;
}
