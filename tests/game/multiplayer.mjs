// Run by tests/game/suite.flex after compiling both backends and Relay.
import { strict as assert } from "node:assert"
import { relayServer } from "../../examples/relay/src/serve.js"
import { connectGame } from "../../libs/game/net/client.js"
import { serveGame } from "../../libs/game/net/host.js"

async function load(bytes) {
    return (await WebAssembly.instantiate(bytes)).instance.exports
}
async function until(test) {
    const end=performance.now()+5000
    while (!test()) {
        if (performance.now()>end) throw Error("Timeout waiting for "+test)
        await Bun.sleep(8)
    }
}
const coreBytes=await Bun.file("build/game/multiplayer.wasm").arrayBuffer()
const core=await load(coreBytes)
assert.equal(core.main(),0n,"portable multiplayer suite on Wasm")
const online=await load(await Bun.file("build/game/online.wasm").arrayBuffer())
assert.equal(online.main(),0n,"online controls and replay on Wasm")
let host=await relayServer({port:0})
const port=host.port, base="http://127.0.0.1:"+port, url="ws://127.0.0.1:"+port+"/game"
const links=[]
let bytes,observedNative=false
async function join(retryMs=0) {
    const e=await load(bytes), c=e.game_open(0n)
    const sessions=[]
    const link=connectGame(e,c,url,{
        retryMs,
        received(kind) {
            e.game_received(c,BigInt(kind),0n)
            e.game_online_predict(c,16n)
            const native=e.game_client_find(c,10n)
            if (native && e.game_entity_z(native)===-1700n) observedNative=true
        },
        status(state) {
            if (state==="connecting") e.game_reset(c)
            if (state==="online") sessions.push(e.game_client_self(c))
        }
    })
    links.push(link)
    await until(()=>link.ready)
    return {e,c,link,sessions,id:e.game_client_self(c)}
}
async function rejected(payload) {
    const ws=new WebSocket(url)
    let code
    ws.onmessage=()=>{
        ws.onmessage=null
        ws.send(payload)
    }
    ws.onclose=event=>{code=event.code}
    await until(()=>code!==undefined)
    return code
}
try {
    for (const path of ["/","/browser.js","/client.js"]) {
        const res=await fetch(base+path)
        assert.ok(res.ok && (await res.text()).length>0,path)
    }
    assert.equal((await fetch(base+"/game",{headers:{Origin:"https://other.invalid"}})).status,403)
    assert.equal((await fetch(base+"/game")).status,426)
    assert.equal((await fetch(base+"/unexpected")).status,404)
    bytes=await (await fetch(base+"/relay.wasm")).arrayBuffer()
    const {e,c,link,sessions,id}=await join(150)
    assert.equal(id,9n)
    for (let i=1;i<=50;i++) assert.equal(e.game_client_queue(c,8n,0n,0n),BigInt(i))
    assert.ok(e.game_online_predict(c,50n))
    assert.equal(e.game_entity_x(e.game_client_local(c)),3400n)
    assert.equal(e.game_entity_value(e.game_client_local(c)),0n,"scoring needs authority")
    link.flush()
    await until(()=>e.game_client_ack(c)===50n)
    assert.equal(e.game_entity_x(e.game_client_entity(c,0n)),3400n)
    assert.equal(e.game_entity_value(e.game_client_local(c)),1n)
    assert.equal(e.relay_lights(),1n)

    const peer=Bun.spawn(["build/game/net-peer",String(port)],{stdout:"inherit",stderr:"inherit"})
    try {
        await until(()=>peer.exitCode!==null)
        assert.equal(await peer.exited,0,"native client")
    } finally {if (peer.exitCode===null) peer.kill()}
    await until(()=>observedNative && host.players===1 && e.game_client_count(c)===9n)
    assert.equal(e.game_client_find(c,10n),0n,"departed native player removed")

    for (const bad of [new Uint8Array(40),"not a control packet"]) {
        assert.equal(await rejected(bad),1008)
    }
    // Closing from the application callback must not re-enable a link
    // whose replica was reset before its first "online" notification.
    const extra=await load(bytes)
    const temp=extra.game_client(extra.relay_world(),16n,4096n)
    let cancelled=false, online=false
    const leaving=connectGame(extra,temp,url,{
        received(kind) {if (kind===1) {leaving.close();cancelled=true}},
        status(state) {if (state==="online") online=true}
    })
    links.push(leaving)
    await until(()=>cancelled && host.players===1)
    assert.ok(!leaving.ready && !online && !extra.game_client_self(temp))
    let error
    const wrong=connectGame(extra,extra.game_client(1n,16n,4096n),url,{
        status(state,code) {if (state==="offline") error=code}
    })
    links.push(wrong)
    await until(()=>error && host.players===1)
    assert.equal(error,4002,"wrong world rejected")
    const others=[]
    for (let i=0;i<7;i++) {
        const other=await join()
        assert.ok(other.id>10n)
        assert.equal(other.e.relay_lights(),1n)
        assert.equal(other.e.game_entity_x(other.e.game_client_find(other.c,id)),3400n)
        others.push(other)
    }
    assert.equal(new Set(others.map(o=>o.id)).size,7)
    assert.equal(host.players,8)
    assert.equal(await rejected(""),1013,"full room")
    await until(()=>e.game_client_count(c)===16n)
    assert.ok(e.relay_view(c,2000000n)>200n)
    assert.equal(e.relay_players(),8n)
    assert.ok(link.ready && sessions.length===1)
    for (const other of others) other.link.close()
    // Stop while close handshakes are pending. A real network loss should
    // initiate a fresh baseline with no stale predictions or edit history.
    await host.stop()
    await until(()=>!link.ready)
    assert.equal(e.game_client_self(c),0n)
    assert.equal(e.game_net_revision(c),0n)
    host=await relayServer({port})
    await until(()=>link.ready && sessions.length===2)
    assert.equal(e.relay_lights(),0n)
    assert.equal(e.game_client_ack(c),0n)
    assert.equal(e.game_entity_x(e.game_client_local(c)),0n)
    assert.equal(e.game_client_queue(c,1n,0n,0n),1n)
    link.flush()
    await until(()=>e.game_client_ack(c)===1n)
    assert.equal(e.game_entity_z(e.game_client_local(c)),-68n)
} finally {
    for (const link of links) link.close()
    await host.stop()
}
// A second game exercises the generic host without Relay's hooks. The
// initial edit stream spans more than one host update (4 batches of 64).
const room=core.game_server(2230n,32n,3072n,64n,30000n,300n)
for (let i=0;i<3040;i++) {
    assert.ok(core.game_server_spawn(room,2n,BigInt(i*137%62000-31000),0n,BigInt(i*1373%62000-31000)))
}
for (let i=0n;i<300n;i++) assert.equal(core.game_server_edit(room,3n,i,i+1n,0n,0n),i+1n)
const crowd=serveGame(core,room,{
    port:0,step:core.advance_all,
    authorize:req=>new URL(req.url).searchParams.has("allow")
})
const peers=[]
try {
    assert.equal((await fetch("http://127.0.0.1:"+crowd.port+"/game")).status,403)
    for (let i=1n;i<=32n;i++) {
        const e=await load(coreBytes), c=e.game_client(2230n,64n,300n)
        const link=connectGame(e,c,"ws://127.0.0.1:"+crowd.port+"/game?allow",{
            retryMs:0,received:kind=>{if (kind===1) e.predict(c,16n)}
        })
        peers.push({e,c,link,i})
    }
    await until(()=>peers.every(p=>p.link.ready))
    assert.equal(crowd.players,32)
    assert.equal(new Set(peers.map(({e,c})=>e.game_client_self(c))).size,32)
    for (const {e,c,link,i} of peers) {
        assert.equal(e.game_net_revision(c),300n)
        assert.equal(e.game_client_count(c),64n)
        for (let j=1n;j<=120n;j++) assert.equal(e.game_client_queue(c,i,0n,0n),j)
        assert.equal(e.predict(c,128n),120n)
        link.flush()
    }
    await until(()=>peers.every(({e,c})=>e.game_client_ack(c)===120n))
    // Give each observer a snapshot after the last peer finishes moving.
    const last=core.game_net_tick(room)
    await until(()=>peers.every(({e,c})=>e.game_net_tick(c)>last))
    for (const {e,c} of peers) {
        assert.equal(e.game_client_pending(c),0n)
        for (const p of peers) {
            const row=e.game_client_find(c,p.e.game_client_self(p.c))
            assert.ok(row)
            assert.equal(e.game_entity_x(row),p.i*120n)
        }
    }
} finally {
    for (const {link} of peers) link.close()
    await crowd.stop()
}
console.log("Multiplayer passed on Wasm and native WebSockets, including 32 clients, late join, rejection, restart and reconnect.")
