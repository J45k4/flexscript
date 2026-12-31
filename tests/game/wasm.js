// Wasm host only. All assertions run in the same Flexscript code as the native tests.
import { strict as assert } from "node:assert"
import { readFileSync } from "node:fs"
for (const name of ["core", "destruction", "spatial-audio", "ragdoll", "ragdoll-actor"]) {
    // The portable physics module also declares GPU-only intrinsics.
    // Their host trap must be unreachable in a CPU or Wasm solve.
    const imports = name === "core" || name === "spatial-audio" ? {} : {flex: {syscall() {assert.fail("Unexpected syscall in physics")}}}
    const {instance}=await WebAssembly.instantiate(readFileSync(`build/game/${name}.wasm`),imports)
    assert.equal(instance.exports.main(),0n,`Game engine Wasm failure in ${name}`)
}
