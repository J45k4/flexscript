// Wasm host only. All assertions run in the same Flexscript code as the native tests.
import { strict as assert } from "node:assert"
import { readFileSync } from "node:fs"
const {instance}=await WebAssembly.instantiate(readFileSync("build/game/core.wasm"))
assert.equal(instance.exports.main(),0n,"Game engine Wasm failure")
