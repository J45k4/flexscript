// Optional real-API test, local files only. Run after test-render --web.
// node tests/render/browser.mjs build/render/orrery.wasm /usr/lib/chromium/chromium
// node tests/render/browser.mjs build/render/kitchen.wasm /usr/lib/chromium/chromium --compact --photo
// node tests/render/browser.mjs build/render/impact.wasm /usr/lib/chromium/chromium
// node tests/render/browser.mjs build/render/atelier.wasm /usr/lib/chromium/chromium --hardware
// Add --webgl or --software to exercise the kitchen, impact or atelier fallback.
// Add --mouse to test pointer lock in Chromium with a real button gesture.
// Add --programs to run the typed Flexscript fixtures with the bundled bridge.
// Use --rays for the isolated WebGPU fixtures, --hardware for native Vulkan.
// FLEXSCRIPT_RAY_CAPTURE supplies an optional prefix for the ray images.
import {spawn} from "node:child_process"
import {mkdtempSync, readFileSync, writeFileSync, rmSync} from "node:fs"
import {dirname, resolve} from "node:path"
import {pathToFileURL} from "node:url"
import {page, bridge, wasm, kitchen, impact, atelier} from "./page.mjs"
import {exerciseAtelier} from "./web-atelier.mjs"
import {exerciseRays} from "./web-rays.mjs"
import {exercisePrograms} from "./web-programs.mjs"

async function exercise(wasm, bridge) {
    const {instance} = await WebAssembly.instantiate(Uint8Array.from(atob(wasm), c => c.charCodeAt(0)))
    const {connectEngine} = await import(bridge)
    const a = instance.exports
    const frames = []
    function check(ok, message) { if (!ok) throw Error(message) }
    // Exercise the real Canvas2D fallback without requiring a browser
    // that lacks GPU APIs. Its interactive and photo sizes differ.
    const sw = a.engine_create(640n, 400n, 4n, 1n)
    const panel = document.createElement("canvas")
    panel.style.cssText = "position:fixed;left:8px;top:8px;width:320px;height:200px"
    document.body.append(panel)
    const cpu = await connectEngine(panel, instance, sw)
    try {
        const cube = a.engine_add(sw, 0n, a.engine_box(sw, 2000n, 1200n, 400n), a.engine_material(sw, 0xe44532n))
        check(cpu.render() && cpu.backend === "software" && panel.width === 480, "software preview")
        check(cpu.pick(168,108) === cube && cpu.focusAt(168,108) === 4800n, "canvas focus")
        const opts = {samples: 2, aperture: 40, focus: 4800, softness: 35}
        const stop = new AbortController()
        check(!await cpu.expose({...opts, signal: stop.signal, onProgress: () => stop.abort()}) &&
            panel.width === 480, "canceled software exposure")
        check(await cpu.expose(opts) && panel.width === 640 && panel.height === 400, "software photo size")
        const rgb = panel.getContext("2d").getImageData(320,200,1,1).data
        check(rgb[0] > rgb[1] && cpu.render() && panel.width === 480, "software photo and preview restore")
        console.log("Renderer check", "software, focus and full-resolution photo")
    } finally { cpu.close(); a.engine_close(sw); panel.remove() }
    for (const kind of [3n, 4n]) {
        const e = a.engine_create(360n, 225n, 2048n, kind)
        check(e && a.orrery_scene(e), "scene construction")
        a.engine_profile(e, 2n, 16667n)
        a.engine_effects(e, 13n, 384n, 940n)
        const canvas = document.createElement("canvas")
        const host = await connectEngine(canvas, instance, e)
        const ctx = canvas.getContext("2d")
        const read = () => ctx.getImageData(0, 0, canvas.width, canvas.height).data
        const update = () => {
            check(host.render(), host.backend + " submission")
            const frame = read()
            const at = (Math.floor(canvas.height * 0.44) * canvas.width + canvas.width / 2) * 4
            check(frame[at] > 100 && frame[at] > frame[at + 2] + 30, host.backend + " illuminated centre")
            return frame
        }
        try {
            const initial = update()
            console.log("Renderer check", host.backend, "first frame")
            const draws = a.engine_stat(e, 7n)
            const still = update()
            check(initial.every((v, i) => v === still[i]), "cached lighting changed pixels")
            check(draws && !a.engine_stat(e, 10n) && !a.engine_stat(e, 7n) && !a.engine_stat(e, 8n), "idle cache")
            ctx.clearRect(0,0,canvas.width,canvas.height)
            check(host.render({force:true}) && a.engine_stat(e, 7n), "force redraw")
            const repaint = read()
            check(initial.every((v,i) => v === repaint[i]), "redraw did not reconstruct the frame")
            // Return to the exact same camera with the adaptive profile
            // under load. A drag must not disable mirrors, haze or shadows.
            a.engine_profile(e,-1n,16667n)
            a.engine_interacting(e,1n)
            for(let i=0;i<3;i++) a.engine_timing(e,50000n)
            check(a.orrery_tour(e,160n) && host.render(),"move camera")
            check(a.orrery_tour(e,0n),"return to the original pose")
            const drag=update()
            check(initial.every((v,i)=>v===drag[i]) && !a.engine_stat(e,22n) && !a.engine_stat(e,23n),
                  host.backend+" relit the room while moving")
            a.engine_interacting(e,0n)
            const released=update()
            check(drag.every((v,i)=>v===released[i]) && !a.engine_stat(e,10n),
                  host.backend+" changed lighting on release")
            a.engine_profile(e,2n,16667n)
            a.orrery_pose(e, 560n)
            const moved = update()
            check(initial.some((v, i) => Math.abs(v - moved[i]) > 50), "animation did not move")
            check(!a.engine_stat(e, 17n), "motion uploaded geometry")
            frames.push(moved)
            check(a.engine_resize(e, 240n, 150n), "resize")
            const glass = a.engine_glass(e, 0x99ddffn, 1520n, 140n, 80n)
            const lens = a.engine_add(e, 0n, a.engine_sphere(e, 250n, 16n), glass)
            a.engine_position(e, lens, 600n, 1200n, 800n)
            const full = update()
            check(a.engine_stat(e, 14n) & 8n, "transmission pass")
            a.engine_effects(e, 0n, 0n, 900n)
            const plain = update()
            check(!(a.engine_stat(e, 14n) & 193n), "disabled effect passes still scheduled")
            check(plain.some((v, i) => Math.abs(v - full[i]) > 25), "effect toggle did not change lighting")
            a.engine_effects(e, 13n, 384n, 940n)
            const enabled = update()
            check(enabled.every((v, i) => v === full[i]), "stale bindings after re-enabling effects")
            // Restoring a presenter must reconstruct all device state.
            await host.restore()
            const restored = update()
            console.log("Renderer check", host.backend, "restore")
            check(restored.every((v, i) => v === enabled[i]), "device restore changed pixels")
            check(a.engine_stat(e, 17n) > 0n, "device recovery")
            const opts = {samples: 4, aperture: 68, focus: 5550, softness: 80}
            const stop = new AbortController()
            check(!await host.expose({...opts, signal: stop.signal, onProgress: () => stop.abort()}),
                "aborted exposure reported success")
            const readOnce = read()
            check(restored.every((v,i) => v === readOnce[i]), "partial sample was presented")
            const poses = []
            check(!await host.expose({...opts, shutterUs: 20000}), "missing pose callback")
            check(await host.expose({...opts, shutterUs: 20000, onPose(dt, i, count) {
                check(i === poses.length && count === opts.samples, "shutter progress")
                poses.push(dt)
                a.orrery_pose(e, 560n + BigInt(Math.round(dt/1000)))
            }}), host.backend + " exposure failed")
            check(poses.sort((a,b) => a-b).join() === "-7500,-2500,2500,7500", "shutter strata")
            const film = read()
            check(a.engine_stat(e, 30n) === 4n && a.engine_stat(e, 28n) > 0n &&
                film.some((v, i) => Math.abs(v - restored[i]) > 50), "lens sampling")
            const at = (Math.floor(canvas.height * 0.44) * canvas.width + canvas.width / 2) * 4
            check(film[at] > 100 && film[at] > film[at+2] + 30, "linear exposure centre")
            frames.push(film)
            a.orrery_pose(e, 560n)
            const normal = update()
            check(normal.every((v,i) => v === restored[i]), "exposure changed subsequent frames")
            check(a.engine_camera(e, 0n, 50000n, 0n, 0n, 50001n, 0n, 1900000n, 10n, 100000n), "sky view")
            check(a.engine_sky(e, 45000n, 900n, 1600n) && host.render(), "sky submit")
            const sky = read()
            check(a.engine_stat(e, 14n) === 320n && sky[at] > 45, "HDR sky without foreground")
            frames.push(sky)
        } finally { host.close(); a.engine_close(e) }
    }
    const means = []
    const count = frames.length / 2
    for (let j=0; j<count; ++j) {
        let diff = 0
        for (let i=0; i<frames[j].length; ++i) diff += Math.abs(frames[j][i] - frames[j+count][i])
        const mean = diff / frames[j].length * 4 / 3
        check(mean < 6, "WebGL/WebGPU mean channel difference " + mean)
        means.push(mean.toFixed(2))
    }
    return "WebGL 2 and WebGPU passed, mean RGB difference out of 255 for frame, exposure and sky " + means.join(", ")
}

async function sunroom(photograph, fallback) {
    const tick = () => new Promise(requestAnimationFrame)
    const $ = name => document.querySelector(name)
    const status = $('[role="status"]')
    const canvas = $("canvas"), ctx = canvas.getContext("2d")
    const check = (ok, message) => {
        if (!ok) throw Error(message + " (" + status.textContent + ", " + $("#device").textContent + ")")
    }
    for (let i=0; i<600 && $("#sun").disabled; ++i) await tick()
    check(!$("#sun").disabled, "kitchen startup")
    console.log("Renderer check","kitchen startup",$("#device").textContent)
    if (fallback) check($("#device").textContent.includes(fallback),"fallback to " + fallback)
    check(document.documentElement.scrollWidth <= innerWidth, "kitchen controls fit the viewport")
    const pixels = () => ctx.getImageData(0,0,canvas.width,canvas.height).data
    const before = pixels()
    const initialSun = $("#sun").value
    const changed = old => {
        const next = pixels()
        let n = 0
        for (let i=0; i<next.length; i+=4) if (Math.abs(old[i]-next[i])>32) ++n
        return n > next.length/400
    }
    const edit = async (control, value) => {
        if ($(control).tagName === "SELECT") $(control).selectedIndex = value
        else $(control).value = value
        $(control).dispatchEvent(new Event("change"))
        await tick()
        if (fallback) check($("#device").textContent.includes(fallback), control + " lost " + fallback)
    }
    await edit("#curtains",0)
    check(changed(before), "closed curtains change the room")
    await edit("#curtains",1)
    check(changed(before), "partly closed curtains change the room")
    await edit("#curtains",3)
    check(changed(before), "wide curtains change the room")
    await edit("#curtains",2)
    check(!changed(before), "retained curtain state restored")
    // Sample the plaster of the range hood, away from direct sun. A fill
    // edit should change its average red-blue difference in the right direction.
    const warmth = image => {
        const w = canvas.width, h = canvas.height
        let sum = 0, count = 0
        for (let y=Math.floor(h*0.08); y<h*0.23; ++y)
            for (let x=Math.floor(w*0.735); x<w*0.82; ++x) {
                const i = (w*y+x)*4
                sum += image[i] - image[i+2]
                ++count
            }
        return sum/count
    }
    await edit("#fill",0)
    check(warmth(pixels())+2 < warmth(before), "skylight cools the shaded plaster")
    await edit("#fill",2)
    check(warmth(pixels()) > warmth(before)+2, "oak bounce warms the shaded plaster")
    await edit("#fill",1)
    check(!changed(before), "original fill restored")
    await edit("#sun",78)
    check(changed(before), "sun direction")
    const views = document.querySelectorAll("nav button")
    for (const index of [3,2,1,0]) {
        const old = pixels()
        views[index].click()
        await tick()
        check(views[index].getAttribute("aria-pressed") === "true" && changed(old),"kitchen view " + index)
    }
    await edit("#sun",initialSun)
    check(!changed(before), "original view restored")
    const rect = canvas.getBoundingClientRect()
    const focusTable = async () => {
        canvas.dispatchEvent(new MouseEvent("click",{clientX:rect.left+rect.width/2,clientY:rect.top+rect.height*0.68}))
        await tick()
        check(status.textContent.startsWith("Focus at"),"focus on the table")
        return status.textContent
    }
    const pointer = (kind,x,y) => canvas.dispatchEvent(new PointerEvent(kind,{
        clientX:x,clientY:y,isPrimary:true,pointerId:3,pointerType:"mouse",button:0
    }))
    const tableFocus = await focusTable()
    const original = pixels()
    pointer("pointerdown",140,180)
    pointer("pointermove",208,207)
    pointer("pointerup",208,207)
    canvas.dispatchEvent(new MouseEvent("click",{clientX:rect.left+208,clientY:rect.top+207}))
    await tick()
    check(changed(original) && !status.textContent.startsWith("Focus at") &&
        views[0].getAttribute("aria-pressed")==="true","drag turns the preset without refocusing")
    pointer("pointerdown",140,180)
    pointer("pointermove",141,181)
    pointer("pointerup",141,181)
    const tiltedFocus = await focusTable()
    check(tiltedFocus !== tableFocus,"small hand tremor keeps click-to-focus at the new angle")
    const walk = $("#walk")
    // Exercise a frame where the embedding application disallows capture.
    // The Walk click must still enable mouse look without a button down.
    canvas.requestPointerLock = () => Promise.reject(new Error("capture denied"))
    walk.click()
    delete canvas.requestPointerLock
    await Promise.resolve()
    await tick()
    check(walk.getAttribute("aria-pressed")==="true" && changed(before) &&
        status.textContent.includes("Mouse unlocked"), "enter Walk without pointer lock")
    const entry = pixels()
    pointer("pointermove",120,180)
    pointer("pointermove",211,156)
    await tick()
    check(changed(entry) && !document.pointerLockElement,"unlocked mouse look without holding a button")
    const hover = pixels()
    pointer("pointerdown",120,180)
    pointer("pointermove",180,205)
    pointer("pointermove",242,227)
    pointer("pointerup",242,227)
    await tick()
    check(changed(hover) && !document.pointerLockElement,"drag to look without capture")
    const turned = pixels()
    window.dispatchEvent(new KeyboardEvent("keydown",{code:"KeyW"}))
    for (let i=0; i<4; ++i) await tick()
    window.dispatchEvent(new Event("blur"))
    await tick()
    check(changed(turned),"walk after turning")
    window.dispatchEvent(new KeyboardEvent("keydown",{code:"Escape"}))
    await tick()
    // Rays reproject lighting from the previous pose. Verify the lens
    // against the same surface, independently of stochastic sample order.
    check(walk.getAttribute("aria-pressed")==="false" && views[0].getAttribute("aria-pressed")==="true" &&
        await focusTable()===tiltedFocus,"Escape restores the tilted preset and stops walking")
    walk.click()
    await tick()
    views[0].click()
    await tick()
    check(walk.getAttribute("aria-pressed")==="false" && await focusTable()===tableFocus,"preset releases the controller")
    console.log("Renderer check","first-person controls, blur and camera handoff")
    console.log("Renderer check","sun, curtains, fill light, cameras and focus")
    if ($("#device").textContent.includes("rays ")) {
        const pose = pixels()
        window.dispatchEvent(new KeyboardEvent("keydown",{code:"KeyW"}))
        for (let i=0; i<4; ++i) await tick()
        window.dispatchEvent(new KeyboardEvent("keyup",{code:"KeyW"}))
        await tick()
        check(changed(pose),"keyboard walk")
        const moved = pixels()
        canvas.dispatchEvent(new WheelEvent("wheel",{deltaY:-120}))
        await tick()
        check(changed(moved),"wheel zoom")
        window.dispatchEvent(new KeyboardEvent("keydown",{code:"Digit1"}))
        await tick()
        for (let i=0; i<600 && !$("#device").textContent.includes("64/64"); ++i) await tick()
        check($("#device").textContent.includes("64/64"),"settled room")
    }
    if (photograph) {
        $("#refine").click()
        if ($("#refine").textContent === "Cancel") {
            $("#refine").click()
            await tick()
            check($("#save").hidden,"cancel exposure")
            $("#refine").click()
        }
        // On a single CPU, SwiftShader can take many compositor frames to
        // integrate a sample. Wait for the PNG or an error, with a deadline.
        await new Promise(resolve => {
            const done = () => { observer.disconnect(); clearTimeout(timer); resolve() }
            const watch = () => {
                if (!$("#save").hidden || $("#refine").disabled || $("#refine").textContent !== "Cancel") done()
            }
            const observer = new MutationObserver(watch)
            const timer = setTimeout(done, 480000)
            observer.observe(document.querySelector("main"),{childList:true,attributes:true,subtree:true})
            watch()
        })
        check(!$("#save").hidden && $("#save").href.startsWith("blob:"),"photo ready")
        if (status.textContent.includes("64 samples")) check($("#device").textContent.includes("path traced"),"photo method")
        const photo = await (await fetch($("#save").href)).blob()
        const image = await createImageBitmap(photo)
        check(photo.type === "image/png" && photo.size > 2000 &&
            image.width === canvas.width && image.height === canvas.height, "offline PNG")
        image.close()
        check(document.documentElement.scrollWidth <= innerWidth, "photo controls fit the viewport")
        await edit("#curtains",0)
        check($("#save").hidden && !$("#save").hasAttribute("href"),"release edited photo")
        await edit("#curtains",2)
    }
    return "Kitchen controls and focus passed on " + $("#device").textContent
}

async function offline(photograph) {
    const tick = () => new Promise(requestAnimationFrame)
    const status = document.querySelector("output")
    for (let i=0; i<180 && status.textContent.startsWith("Preparing"); ++i) await tick()
    function check(ok, message) { if (!ok) throw Error(message + " (" + status.textContent + ")") }
    check(status.textContent.startsWith("Flexscript"), "offline startup")
    console.log("Renderer check", "offline startup", status.textContent)
    const play = document.querySelector("#play")
    check(play.dataset.paused === "true", "reduced motion preference")
    const canvas = document.querySelector("canvas")
    const ctx = canvas.getContext("2d")
    const pixels = () => ctx.getImageData(0, 0, canvas.width, canvas.height).data
    const tracing = status.textContent.includes("rays ")
    async function settled() {
        if (!tracing) return
        for (let i=0; i<600 && !status.textContent.includes("rays 64/64"); ++i) await tick()
        check(status.textContent.includes("rays 64/64"), "progressive preview did not settle")
    }
    await settled()
    const studio = pixels()
    const changed = before => pixels().some((v, i) => Math.abs(v - before[i]) > 25)
    async function restored() {
        if (!tracing) return !changed(studio)
        // Camera motion reprojects a different low-discrepancy sequence.
        // Compare converged images, retaining the exact raster check above.
        await settled()
        const frame = pixels()
        if (studio.length !== frame.length) return false
        let delta = 0
        for (let i=0; i<frame.length; ++i) delta += Math.abs(frame[i]-studio[i])
        return delta*4/(3*frame.length) < 4
    }
    const lights = document.querySelectorAll("[data-light]")
    for (const index of [1, 2, 0]) {
        const old = pixels()
        lights[index].click()
        await tick()
        check(lights[index].getAttribute("aria-pressed") === "true" && changed(old), "light " + index)
    }
    check(await restored(), "studio preset changed")
    window.dispatchEvent(new KeyboardEvent("keydown", {code: "ArrowRight"}))
    await tick()
    check(changed(studio), "orbit")
    const rotated = pixels()
    canvas.dispatchEvent(new WheelEvent("wheel", {deltaY: -120}))
    await tick()
    check(changed(rotated), "zoom")
    document.querySelector("#reset").click()
    await tick()
    check(await restored(), "camera reset")
    const view = document.querySelector("#view")
    window.dispatchEvent(new KeyboardEvent("keydown", {code: "KeyV"}))
    await tick()
    check(!view.hidden && view.selectedIndex === 1 && changed(studio), "tracking shortcut")
    const globe = pixels()
    view.selectedIndex = 2
    view.dispatchEvent(new Event("change"))
    await tick()
    check(changed(globe) && changed(studio), "tracking menu")
    document.querySelector("#reset").click()
    await tick()
    check(!view.selectedIndex && await restored(), "leave tracking mode")
    console.log("Renderer check", "lighting, tracking and orbit controls")
    play.click()
    check(play.dataset.paused === "false", "play")
    play.click()
    await tick()
    check(play.dataset.paused === "true", "pause")
    if (photograph) {
        const save = document.querySelector("#save")
        document.querySelector("#photo").click()
        await new Promise(resolve => {
            if (!save.hidden || !status.hasAttribute("data-photo")) return resolve()
            const watch = new MutationObserver(() => {
                if (/ (4|8|12|16) of /.test(status.textContent)) console.log("Renderer check", status.textContent)
                if (!save.hidden || !status.hasAttribute("data-photo")) { watch.disconnect(); resolve() }
            })
            watch.observe(save, {attributes:true})
            watch.observe(status, {attributes:true})
        })
        check(!save.hidden && status.textContent.startsWith(tracing ? "64 samples  /  path traced" : "16 samples"), "offline camera")
        const blob = await (await fetch(save.href)).blob()
        const image = await createImageBitmap(blob)
        check(blob.type === "image/png" && blob.size > 20000 && image.width === canvas.width &&
            image.height === canvas.height && changed(studio), "offline PNG")
        image.close()
        document.querySelector("#reset").click()
        await tick()
        check(save.hidden && !save.hasAttribute("href") && await restored(), "leave photo mode")
    }
    return "Offline page, lighting, camera and playback passed on " + status.textContent
}

async function impactTest(_photo, fallback) {
    const $ = id => document.getElementById(id)
    const wait = async condition => {
        for (let i=0; i<1500 && !condition(); ++i) {
            if ($("status").textContent) throw Error($("status").textContent)
            await new Promise(resolve => requestAnimationFrame(resolve))
        }
        if (!condition()) throw Error("Impact timeout at " + $("time").textContent)
    }
    const check = (ok, message) => { if (!ok) throw Error(message) }
    const canvas = document.querySelector("canvas")
    const pixels = () => canvas.getContext("2d").getImageData(0,0,canvas.width,canvas.height).data
    await wait(() => $("time").textContent === "0.00 s" && $("pieces").textContent === "30" &&
        $("backend").textContent !== "Loading scene…")
    const backend = $("backend").textContent.toLowerCase()
    if (fallback) check(backend===fallback,"unexpected fallback to "+backend)
    const before = pixels()
    const changed = () => {
        const after = pixels()
        let n=0
        for (let i=0;i<after.length;i+=16) if (Math.abs(after[i]-before[i])>8) n++
        return n
    }
    check($("audio").getAttribute("aria-pressed")==="false", "sound must start muted")
    $("slow").click()
    $("action").click()
    await wait(() => parseFloat($("time").textContent)>.17)
    $("action").click()
    check($("action").textContent==="Resume" && changed()>100, "moving debris")
    $("slow").click()
    $("action").click()
    await wait(() => $("action").textContent==="Replay")
    check($("hits").textContent==="18" && $("rest").textContent==="30" && changed()>300,"physical landings")
    $("reset").click()
    await wait(() => $("time").textContent === "0.00 s")
    check($("hits").textContent==="0" && $("rest").textContent==="0" && changed()<10,"reset restores scene")
    check(backend === $("backend").textContent.toLowerCase(),"backend changed during deformation")
    return "Impact detonation, pause, 18 strikes, 30 sleeping bodies and reset passed on " + backend
}

const fallback = (kitchen || impact || atelier) && (process.argv.includes("--software") ? "software" :
    process.argv.includes("--webgl") ? "webgl2" : null)
const hardware = process.argv.includes("--hardware")
const rays = process.argv.includes("--rays")
const programs = process.argv.includes("--programs")
const tmp = mkdtempSync(resolve("build/render/test-chrome."))
const browser = spawn(process.argv[3] || "chromium", [
    "--headless=new", "--no-default-browser-check", "--no-first-run", "--disable-extensions",
    "--disable-background-networking", "--disable-sync", "--disable-dev-shm-usage",
    "--enable-unsafe-webgpu", "--disable-vulkan-surface",
    // Keep hardware WebGL on ANGLE Vulkan, but leave the compositor at
    // its default. Forcing Vulkan compositing can lose the offscreen GL
    // context on readback. Only the WebGPU runs need the extra features.
    ...(hardware ? ["--use-angle=vulkan", "--use-vulkan=native", "--ignore-gpu-blocklist",
        ...(!fallback ? ["--enable-features=Vulkan,WebGPUService", "--enable-webgpu-developer-features"] : [])] :
        ["--enable-unsafe-swiftshader", "--use-angle=swiftshader", "--use-vulkan=swiftshader", "--enable-features=Vulkan"]),
    "--remote-debugging-pipe", "--user-data-dir=" + tmp + "/profile", "about:blank"
], {stdio: ["ignore", "ignore", "pipe", "pipe", "pipe"]})
const waiting = new Map()
let seq = 0, buf = "", stderr = "", sessionId, loaded
function fail(error) {
    for (const pending of waiting.values()) pending.reject(error)
    waiting.clear()
}
browser.on("error", fail)
for (const pipe of [browser.stdio[3], browser.stdio[4]]) pipe.on("error", fail)
browser.stderr.on("data", data => { stderr = (stderr + data.toString()).slice(-4000) })
browser.stdio[4].setEncoding("utf8").on("data", data => {
    buf += data
    let pos
    while ((pos = buf.indexOf("\0")) >= 0) {
        const msg = JSON.parse(buf.slice(0, pos))
        buf = buf.slice(pos + 1)
        if (msg.sessionId === sessionId && msg.method === "Page.loadEventFired") loaded?.()
        if (msg.method === "Runtime.consoleAPICalled" && msg.params.args[0]?.value === "Renderer check")
            console.log(...msg.params.args.map(a => a.value))
        if (msg.method === "Runtime.consoleAPICalled" && msg.params.args[0]?.value === "Renderer image") {
            const [,name,bytes] = msg.params.args.map(a => a.value)
            if (process.env.FLEXSCRIPT_RAY_CAPTURE && /^[a-z]+$/.test(name))
                writeFileSync(process.env.FLEXSCRIPT_RAY_CAPTURE + "-" + name + ".png", Buffer.from(bytes, "base64"))
        }
        if (!waiting.has(msg.id)) continue
        const pending = waiting.get(msg.id)
        waiting.delete(msg.id)
        if (msg.error) pending.reject(Error(msg.error.message))
        else pending.resolve(msg.result)
    }
})
const done = new Promise(finish => browser.on("close", code => {
    fail(Error("Chromium exited " + code + " " + stderr))
    finish()
}))
function call(method, params = {}) {
    return new Promise((resolve, reject) => {
        const id = ++seq
        waiting.set(id, {resolve, reject})
        browser.stdio[3].write(JSON.stringify({id, method, params, sessionId}) + "\0")
    })
}
async function evaluate(expression) {
    const reply = await call("Runtime.evaluate", {expression, returnByValue: true, awaitPromise: true})
    if (reply.exceptionDetails) {
        const info = reply.exceptionDetails
        throw Error((info.exception?.description ?? info.text).slice(0, 1500) + "\n" + stderr)
    }
    if (reply.result.value != null) console.log(reply.result.value)
    return reply.result.value
}
async function mouseLook() {
    const point = await evaluate(`(() => {
        const r = document.querySelector('#walk').getBoundingClientRect()
        return {x:r.x+r.width/2,y:r.y+r.height/2}
    })()`)
    const mouse = (type,x,y,button="none",buttons=0) =>
        call("Input.dispatchMouseEvent",{type,x,y,button,buttons,clickCount:button==="none"?0:1})
    await mouse("mouseMoved",point.x,point.y)
    await mouse("mousePressed",point.x,point.y,"left",1)
    await mouse("mouseReleased",point.x,point.y,"left")
    await evaluate(`(async () => {
        const canvas = document.querySelector('canvas'), ctx = canvas.getContext('2d')
        for (let i=0; i<120 && !document.querySelector('[role=status]').textContent.includes('Mouse locked'); ++i)
            await new Promise(requestAnimationFrame)
        if (document.pointerLockElement!==canvas) throw Error('Walk must lock the pointer in one click')
        const before = ctx.getImageData(0,0,canvas.width,canvas.height).data
        window.checkMouseLook = async () => {
            for(let i=0;i<5;i++) await new Promise(requestAnimationFrame)
            const after = ctx.getImageData(0,0,canvas.width,canvas.height).data
            let n = 0
            for(let i=0;i<after.length;i+=4) if (Math.abs(after[i]-before[i])>50) ++n
            if(n<after.length/100) throw Error('Mouse movement did not rotate the locked camera')
            return n
        }
    })()`)
    await mouse("mouseMoved",point.x-96,point.y+48)
    await evaluate(`(async () => {
        const changed = await window.checkMouseLook()
        delete window.checkMouseLook
        document.exitPointerLock()
        for (let i=0; i<120 && document.querySelector('#walk').getAttribute('aria-pressed')==='true'; ++i)
            await new Promise(requestAnimationFrame)
        if (document.pointerLockElement || document.querySelector('#walk').getAttribute('aria-pressed')!=='false')
            throw Error('Pointer release did not restore the preset')
        return "Mouse lock, hands-free rotation and release passed, " + changed + " pixels changed"
    })()`)
}
const photograph = process.argv.includes("--photo")
// A single-core SwiftShader run also compiles both shader dialects.
const timer = setTimeout(() => browser.kill(), photograph ? 900000 : 420000)
try {
    const {targetId} = await call("Target.createTarget", {url: "about:blank"})
    sessionId = (await call("Target.attachToTarget", {targetId, flatten: true})).sessionId
    await call("Runtime.enable")
    await call("Page.enable")
    // Include a narrow viewport in the CPU fallback run.
    const narrow = fallback === "software"
    await call("Emulation.setDeviceMetricsOverride", {
        width: narrow ? 390 : 1152, height: narrow ? 844 : 800, deviceScaleFactor: 1, mobile: narrow
    })
    await call("Emulation.setEmulatedMedia", {features: [{name:"prefers-reduced-motion", value:"reduce"}]})
    const ready = new Promise(resolve => { loaded = resolve })
    if (fallback) {
        // SwiftShader may provide WebGL 2 on an OffscreenCanvas even with
        // --disable-webgl. Simulate an unavailable context on both surfaces.
        let source = 'Object.defineProperty(navigator,"gpu",{value:undefined});'
        if (fallback === "software") source += `
            for (const type of [HTMLCanvasElement,globalThis.OffscreenCanvas]) {
                if (!type) continue
                const original = type.prototype.getContext
                type.prototype.getContext = function(name, ...args) {
                    if (name === "webgl2" || name === "webgl") return null
                    return original.call(this,name,...args)
                }
            }
        `
        await call("Page.addScriptToEvaluateOnNewDocument", {source})
    }
    // Import the actual bundled modules in an empty, local secure context
    // for the isolated fixtures, without starting an unrelated viewer.
    if (rays || programs) writeFileSync(tmp + "/fixture.html","<!doctype html><body></body>")
    const url = pathToFileURL(rays || programs ? tmp + "/fixture.html" : page)
    if (process.argv.includes("--compact")) url.searchParams.set("width", "480")
    await call("Page.navigate", {url: url.href})
    await Promise.race([ready, done.then(() => { throw Error("Page did not load") })])
    if (programs) {
        const fixture = readFileSync(resolve(dirname(page),"programs.wasm"),"base64")
        await evaluate("(" + exercisePrograms.toString() + ")(..." + JSON.stringify([fixture,bridge]) + ")")
    } else if (rays) {
        const args = [wasm, bridge, hardware, kitchen, photograph, !!process.env.FLEXSCRIPT_RAY_CAPTURE,
            process.argv.includes("--compact")]
        await evaluate("(" + exerciseRays.toString() + ")(..." + JSON.stringify(args) + ")")
    } else {
        const test = atelier ? exerciseAtelier : impact ? impactTest : kitchen ? sunroom : offline
        await evaluate("(" + test.toString() + ")(" + photograph + "," + JSON.stringify(fallback) + ")")
        if (atelier && process.env.FLEXSCRIPT_ATELIER_EXPORT) {
            const {result}=await call("Runtime.evaluate",{expression:"window.atelierTestFiles",returnByValue:true})
            const [source,profile]=result.value
            writeFileSync(process.env.FLEXSCRIPT_ATELIER_EXPORT+".flex",source)
            writeFileSync(process.env.FLEXSCRIPT_ATELIER_EXPORT+".human",Buffer.from(profile))
        }
        if (kitchen && process.argv.includes("--mouse")) await mouseLook()
        if (process.env.FLEXSCRIPT_RENDER_CAPTURE) {
            const {data} = await call("Page.captureScreenshot", {format: "png"})
            writeFileSync(process.env.FLEXSCRIPT_RENDER_CAPTURE, Buffer.from(data, "base64"))
        }
        if (!kitchen && !impact && !atelier) await evaluate("(" + exercise.toString() + ")(" + JSON.stringify(wasm) + "," + JSON.stringify(bridge) + ")")
    }
} finally {
    clearTimeout(timer)
    browser.stdio[3].end()
    if (browser.exitCode === null) browser.kill()
    await done
    rmSync(tmp, {force: true, recursive: true, maxRetries: 3})
}
