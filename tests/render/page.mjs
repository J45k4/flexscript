// Test the exact bridge and binary shipped by the single-file example.
import assert from "node:assert/strict"
import {readFileSync} from "node:fs"
import {basename, dirname, resolve} from "node:path"

export const kitchen = basename(process.argv[2]) === "kitchen.wasm"
export const page = resolve(dirname(process.argv[2]), kitchen ? "sunroom.html" : "meridian.html")
const html = readFileSync(page, "utf8")
export const [, bridge] = html.match(/import \{ connectEngine \} from "(data:text\/javascript;base64,[^"]+)"/) ?? []
export const [, wasm] = html.match(/data:application\/wasm;base64,([^"]+)/) ?? []
assert(bridge && wasm, "Missing embedded engine or Wasm module")
assert(readFileSync(process.argv[2]).equals(Buffer.from(wasm, "base64")), "Embedded Wasm differs from compiler output")
