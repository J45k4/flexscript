// Test the exact bridge and binary shipped by the single-file example.
import assert from "node:assert/strict"
import {readFileSync} from "node:fs"
import {basename, dirname, resolve} from "node:path"

export const kitchen = basename(process.argv[2]) === "kitchen.wasm"
export const impact = basename(process.argv[2]) === "impact.wasm"
export const atelier = basename(process.argv[2]) === "atelier.wasm"
export const page = resolve(dirname(process.argv[2]), atelier ? "atelier.html" : impact ? "impact.html" : kitchen ? "sunroom.html" : "meridian.html")
const html = readFileSync(page, "utf8")
export const [, bridge] = html.match(/import \{ connectEngine \} from "(data:text\/javascript;base64,[^"]+)"/) ?? []
export const [, wasm] = html.match(/data:application\/wasm;base64,([^"]+)/) ?? []
assert(bridge && wasm, "Missing embedded engine or Wasm module")
assert(readFileSync(process.argv[2]).equals(Buffer.from(wasm, "base64")), "Embedded Wasm differs from compiler output")

// CI can verify the offline compute program even without a WebGPU adapter.
// Follow the nested data imports the browser uses, independent of file order.
const shader = readFileSync(new URL("../../libs/engine/rays.wgsl",import.meta.url)).toString("base64")
function containsShader(url) {
    const source = Buffer.from(url.slice(url.indexOf(",")+1),"base64").toString()
    if (source.includes("data:text/plain;base64,"+shader+'"')) return true
    for (const [child] of source.matchAll(/data:text\/javascript;base64,[A-Za-z0-9+/=]+/g))
        if (containsShader(child)) return true
    return false
}
assert(containsShader(bridge), "Missing or stale embedded WebGPU ray shader")
