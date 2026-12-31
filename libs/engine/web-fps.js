// Optional DOM input for the shared Wasm controller. The game owns its
// frame loop and player simulation. No listeners are installed at startup.
export function firstPersonControls(canvas, api, engine, {onInput, onExit, pointerLock = true} = {}) {
    const handle = api.engine_fps_create(engine)
    if (!handle) throw Error("Could not create the first-person camera")
    const doc = canvas.ownerDocument, win = doc.defaultView
    const keys = new Map([["KeyW",1], ["KeyS",2], ["KeyA",4], ["KeyD",8]])
    const events = new AbortController()
    const listen = (target, type, fn) => target.addEventListener(type, fn, {signal: events.signal})
    const touch = canvas.style.touchAction
    canvas.style.touchAction = "none"
    let held = 0, dx = 0, dy = 0, drag, cursor, mode = "drag"
    function releaseDrag() {
        if (drag && canvas.hasPointerCapture?.(drag.id)) canvas.releasePointerCapture(drag.id)
        drag = undefined
    }
    function reset() {
        releaseDrag()
        cursor = undefined
        dx = dy = held = 0
    }
    function move(x, y) {
        if (!x && !y) return
        dx += x
        dy += y
        onInput?.()
    }
    function exit() {
        reset()
        mode = "drag"
        if (doc.pointerLockElement === canvas) doc.exitPointerLock()
        if (onExit) onExit()
        else onInput?.()
    }
    // Call directly from the gesture that starts the game. A sandboxed
    // frame may reject pointer lock or omit the API altogether. Continue
    // looking with the unconfined mouse while it is over the canvas.
    function denied() {
        if (mode !== "requesting") return
        mode = "unlocked"
        onInput?.()
    }
    function capture() {
        if (!pointerLock || events.signal.aborted || mode === "locked" || mode === "requesting") return
        mode = "requesting"
        if (!canvas.requestPointerLock) { denied(); return }
        try {
            // Older browsers report the result only through DOM events.
            canvas.requestPointerLock()?.then(() => {
                if (events.signal.aborted && doc.pointerLockElement === canvas) doc.exitPointerLock()
            }, denied)
        } catch { denied() }
    }
    listen(win, "keydown", event => {
        if (event.repeat || event.altKey || event.ctrlKey || event.metaKey ||
            event.target?.isContentEditable || /^(INPUT|SELECT|TEXTAREA)$/.test(event.target?.tagName)) return
        if (event.code === "Escape") { exit(); return }
        const bit = keys.get(event.code)
        if (!bit || held & bit) return
        held |= bit
        onInput?.()
    })
    listen(win, "keyup", event => {
        const bit = keys.get(event.code)
        if (!(held & bit)) return
        held &= ~bit
        onInput?.()
    })
    listen(win, "blur", () => { reset(); onInput?.() })
    listen(canvas, "pointerdown", event => {
        if (mode === "locked" || drag || event.button !== 0 || !event.isPrimary) return
        cursor = undefined
        drag = {id:event.pointerId, x:event.clientX, y:event.clientY, travel:0}
        if (event.isTrusted) canvas.setPointerCapture?.(event.pointerId)
    })
    listen(canvas, "pointermove", event => {
        if (!drag) {
            if (mode === "drag" || mode === "locked" || event.pointerType !== "mouse") return
            // Rebase on entry instead of rotating by the distance from a
            // toolbar button or the previous visit to the canvas.
            if (cursor) move(event.clientX - cursor.x, event.clientY - cursor.y)
            cursor = {x:event.clientX, y:event.clientY}
            return
        }
        if (drag.id !== event.pointerId) return
        const x = event.clientX - drag.x, y = event.clientY - drag.y
        drag.x = event.clientX
        drag.y = event.clientY
        drag.travel += Math.abs(x) + Math.abs(y)
        move(x,y)
    })
    listen(canvas, "pointerleave", () => { cursor = undefined })
    listen(canvas, "pointerup", event => {
        if (!drag || drag.id !== event.pointerId) return
        const click = drag.travel <= 3 && event.pointerType === "mouse"
        releaseDrag()
        if (click) capture()
    })
    listen(canvas, "lostpointercapture", event => { if (drag?.id === event.pointerId) drag = undefined })
    listen(canvas, "pointercancel", event => { if (drag?.id === event.pointerId) releaseDrag() })
    listen(doc, "pointerlockerror", denied)
    listen(doc, "pointerlockchange", () => {
        if (doc.pointerLockElement === canvas) {
            releaseDrag()
            cursor = undefined
            mode = "locked"
            onInput?.()
        } else if (mode === "locked") exit()
    })
    listen(doc, "mousemove", event => { if (mode === "locked") move(event.movementX, event.movementY) })
    return {
        handle, reset, capture,
        get held() { return held },
        get locked() { return mode === "locked" },
        get mouseMode() { return mode },
        update(elapsedUs) {
            if (events.signal.aborted) return false
            const x = Math.trunc(dx), y = Math.trunc(dy)
            if (!api.engine_fps_input(handle, BigInt(held), BigInt(x), BigInt(y), BigInt(elapsedUs)))
                throw Error("Invalid first-person input")
            dx -= x
            dy -= y
            return !!api.engine_fps_moving(handle)
        },
        close() {
            if (events.signal.aborted) return
            events.abort()
            reset()
            mode = "drag"
            if (doc.pointerLockElement === canvas) doc.exitPointerLock()
            canvas.style.touchAction = touch
        }
    }
}
