// Run by tests/game/suite.flex after compiling examples/online/chase.flex.
import { strict as assert } from "node:assert"
import { playOnline } from "../../libs/game/net/play.js"
import { connectOnline } from "../../libs/game/net/client.js"

async function load(bytes) {
    return (await WebAssembly.instantiate(bytes)).instance.exports
}
async function until(test, label, ms=5000) {
    const end=performance.now()+ms
    while (!test()) {
        if (performance.now()>end) throw Error("Timeout waiting for "+label)
        await Bun.sleep(8)
    }
}
function findStar(e, c) {
    const n=e.game_client_count(c)
    for (let i=0n;i<n;i++) {
        const row=e.game_client_entity(c,i)
        if (e.game_entity_kind(row)===2n) return row
    }
    return 0n
}
function snapshot(e, row) {
    assert.ok(row,"expected entity row")
    return {
        id:e.game_entity_id(row),
        x:e.game_entity_x(row),
        y:e.game_entity_y(row),
        z:e.game_entity_z(row),
        value:e.game_entity_value(row),
    }
}

const wasmFile="build/online/game.wasm"
const diskBytes=new Uint8Array(await Bun.file(wasmFile).arrayBuffer())
let host=await playOnline(wasmFile,{port:0})
const port=host.port, base="http://127.0.0.1:"+port, url="ws://127.0.0.1:"+port+"/game"
const links=[]
let bytes

async function join(retryMs=0) {
    const e=await load(bytes)
    const sessions=[]
    const link=connectOnline(e,url,{
        retryMs,
        status(state) {
            if (state==="online") sessions.push(e.game_client_self(link.client))
        }
    })
    links.push(link)
    await until(()=>link.ready,"online client ready")
    const c=link.client
    return {e,c,link,sessions,id:e.game_client_self(c)}
}

try {
    const wasmRes=await fetch(base+"/game.wasm")
    assert.equal(wasmRes.status,200)
    assert.equal(wasmRes.headers.get("content-type"),"application/wasm")
    bytes=await wasmRes.arrayBuffer()
    assert.deepEqual(new Uint8Array(bytes),diskBytes,"served game.wasm matches disk")
    for (const path of ["/","/browser.js","/controls.js","/client.js"]) {
        const res=await fetch(base+path)
        assert.ok(res.ok && (await res.text()).length>0,path)
    }
    assert.equal((await fetch(base+"/unexpected")).status,404)
    assert.equal((await fetch(base+"/game")).status,426)
    assert.equal((await fetch(base+"/game",{headers:{Origin:"https://other.invalid"}})).status,403)

    // Client A joins; verify short key tap predicts once and does not latch.
    const a=await join(120)
    assert.equal(host.players,1)
    assert.ok(a.id>0n && a.link.lastSnapshot>0n)
    const star0=snapshot(a.e,findStar(a.e,a.c))
    assert.equal(star0.value,0n)
    let tA=1_000_000n
    const startA=snapshot(a.e,a.link.frame(tA))
    assert.equal(startA.value,0n)

    assert.equal(a.link.input(8),true)
    assert.equal(a.link.input(0),true)
    tA+=16_667n
    const afterTap=a.link.frame(tA)
    const tapX=a.e.game_entity_x(afterTap)
    assert.ok(tapX>startA.x,"short key tap predicts immediately")
    assert.equal(a.e.game_client_ack(a.c),0n,"prediction precedes server ack")
    tA+=50_000n
    assert.equal(a.e.game_entity_x(a.link.frame(tA)),tapX,"released key tap does not latch")
    await until(()=>a.e.game_client_ack(a.c)===4n,"short key tap ack")
    assert.equal(a.e.game_entity_x(a.e.game_client_entity(a.c,0n)),tapX,"server confirms single tapped step")

    // Client B joins; both clients race for the first target via input() and point().
    const b=await join(0)
    assert.equal(host.players,2)
    assert.notEqual(b.id,a.id)
    await until(()=>a.e.game_client_find(a.c,b.id)!==0n && b.e.game_client_find(b.c,a.id)!==0n,"mutual visibility")
    assert.equal(b.e.game_entity_x(b.e.game_client_find(b.c,a.id)),tapX)
    assert.deepEqual(snapshot(b.e,findStar(b.e,b.c)),star0)

    let tB=1_000_000n
    assert.ok(b.link.frame(tB))
    assert.equal(a.link.input(8),true)
    assert.equal(b.link.point(star0.x,star0.z,true),true)

    const ackABefore=a.e.game_client_ack(a.c), ackBBefore=b.e.game_client_ack(b.c)
    const steps=48n
    let aLocal=0n, bLocal=0n
    for (let i=0n;i<steps;i++) {
        tA+=16_667n
        tB+=16_667n
        aLocal=a.link.frame(tA)
        bLocal=b.link.frame(tB)
    }
    // Immediate local prediction reaches the star without awarding score locally.
    assert.ok(aLocal && bLocal)
    assert.ok(a.e.game_entity_x(aLocal)>=star0.x-100n && a.e.game_entity_x(aLocal)<=star0.x+100n,"A predicts to target")
    assert.ok(b.e.game_entity_x(bLocal)>=star0.x-100n && b.e.game_entity_x(bLocal)<=star0.x+100n,"B points to target")
    assert.equal(a.e.game_client_ack(a.c),ackABefore,"A predicted ahead of server ack")
    assert.equal(b.e.game_client_ack(b.c),ackBBefore,"B predicted ahead of server ack")
    assert.equal(a.e.game_entity_value(aLocal),0n,"A scoring needs server authority")
    assert.equal(b.e.game_entity_value(bLocal),0n,"B scoring needs server authority")
    assert.equal(a.e.game_entity_value(findStar(a.e,a.c)),0n)
    assert.equal(b.e.game_entity_value(findStar(b.e,b.c)),0n)

    // Release both keyboard and pointer controls before waiting for authority.
    assert.equal(a.link.input(0),true)
    assert.equal(b.link.point(0,0,true),true)
    assert.equal(b.link.point(0,0,false),true)

    const targetAckA=ackABefore+steps, targetAckB=ackBBefore+steps
    await until(()=>
        a.e.game_client_ack(a.c)===targetAckA &&
        b.e.game_client_ack(b.c)===targetAckB &&
        a.e.game_entity_value(findStar(a.e,a.c))>0n &&
        b.e.game_entity_value(findStar(b.e,b.c))>0n,
        "authoritative capture and acks"
    )
    assert.equal(a.e.game_client_pending(a.c),0n)
    assert.equal(b.e.game_client_pending(b.c),0n)

    const starA=snapshot(a.e,findStar(a.e,a.c))
    const starB=snapshot(b.e,findStar(b.e,b.c))
    assert.equal(starA.value,1n,"only one award for first target")
    assert.ok(starA.x!==star0.x || starA.z!==star0.z,"target relocated after capture")
    assert.deepEqual(starB,starA,"both clients see identical new target")

    const aScoreA=a.e.game_entity_value(a.e.game_client_find(a.c,a.id))
    const aScoreB=a.e.game_entity_value(a.e.game_client_find(a.c,b.id))
    const bScoreA=b.e.game_entity_value(b.e.game_client_find(b.c,a.id))
    const bScoreB=b.e.game_entity_value(b.e.game_client_find(b.c,b.id))
    assert.equal(aScoreA,bScoreA,"both clients agree on A score")
    assert.equal(aScoreB,bScoreB,"both clients agree on B score")
    assert.equal(aScoreA+aScoreB,1n,"single authoritative point awarded")
    assert.equal((aScoreA===1n)!==(aScoreB===1n),true,"exactly one winner")
    assert.equal(a.e.game_entity_value(a.link.frame(tA)),aScoreA,"A local pose reconciled to score")
    assert.equal(b.e.game_entity_value(b.link.frame(tB)),bScoreB,"B local pose reconciled to score")

    // Verify releasing input() and point() stops further motion.
    const settledA=snapshot(a.e,a.e.game_client_local(a.c))
    const settledB=snapshot(b.e,b.e.game_client_local(b.c))
    tA+=50_000n; a.link.frame(tA)
    tB+=50_000n; b.link.frame(tB)
    await until(()=>a.e.game_client_ack(a.c)===targetAckA+3n && b.e.game_client_ack(b.c)===targetAckB+3n,"post-release acks")
    assert.equal(a.e.game_entity_x(a.e.game_client_entity(a.c,0n)),settledA.x,"A stopped after input(0)")
    assert.equal(a.e.game_entity_z(a.e.game_client_entity(a.c,0n)),settledA.z)
    assert.equal(b.e.game_entity_x(b.e.game_client_entity(b.c,0n)),settledB.x,"B stopped after point(..., false)")
    assert.equal(b.e.game_entity_z(b.e.game_client_entity(b.c,0n)),settledB.z)

    // Late joiner sees the new target and authoritative scores immediately.
    const c=await join(0)
    assert.equal(host.players,3)
    assert.ok(c.id!==a.id && c.id!==b.id)
    assert.equal(c.e.game_client_count(c.c),4n)
    assert.deepEqual(snapshot(c.e,findStar(c.e,c.c)),starA,"late joiner sees new target")
    assert.equal(c.e.game_entity_value(c.e.game_client_find(c.c,a.id)),aScoreA,"late joiner sees A score")
    assert.equal(c.e.game_entity_value(c.e.game_client_find(c.c,b.id)),aScoreB,"late joiner sees B score")
    assert.equal(c.e.game_entity_value(c.e.game_client_local(c.c)),0n,"late joiner starts at score 0")

    // Teardown via link.close() resets local state and removes players on the host.
    c.link.close()
    assert.equal(c.link.ready,false)
    assert.equal(c.link.lastSnapshot,0n)
    assert.equal(c.e.game_client_self(c.c),0n)
    assert.equal(c.link.input(8),false)
    assert.equal(c.link.point(1000,0,true),false)
    assert.equal(c.link.frame(1_000_000n),0n)
    b.link.close()
    await until(()=>
        host.players===1 &&
        a.e.game_client_find(a.c,b.id)===0n &&
        a.e.game_client_find(a.c,c.id)===0n,
        "departed clients removed"
    )

    // Holding controls across a host restart must not latch motion after reconnect.
    assert.equal(a.link.input(8),true)
    assert.equal(a.link.point(5000,2000,true),true)
    await host.stop()
    await until(()=>!a.link.ready,"disconnect on host stop")
    assert.equal(a.e.game_client_self(a.c),0n)
    assert.equal(a.link.lastSnapshot,0n)
    assert.equal(a.link.input(8),false)
    assert.equal(a.link.point(5000,2000,true),false)
    assert.equal(a.link.frame(tA+50_000n),0n)

    host=await playOnline(wasmFile,{port})
    await until(()=>a.link.ready && a.sessions.length===2,"reconnect to restarted host")
    assert.equal(a.e.game_client_ack(a.c),0n)
    const freshA=snapshot(a.e,a.e.game_client_local(a.c))
    assert.equal(freshA.x,0n)
    assert.equal(freshA.z,0n)
    assert.equal(freshA.value,0n)
    assert.deepEqual(snapshot(a.e,findStar(a.e,a.c)),star0,"restarted host restores initial target")

    tA+=50_000n
    assert.ok(a.link.frame(tA))
    tA+=100_000n
    assert.ok(a.link.frame(tA))
    await until(()=>a.e.game_client_ack(a.c)===6n,"post-reconnect idle acks")
    assert.equal(a.e.game_entity_x(a.e.game_client_local(a.c)),0n,"no latched X motion across reconnect")
    assert.equal(a.e.game_entity_z(a.e.game_client_local(a.c)),0n,"no latched Z motion across reconnect")
    assert.equal(a.e.game_entity_x(a.e.game_client_entity(a.c,0n)),0n)
    assert.equal(a.e.game_entity_z(a.e.game_client_entity(a.c,0n)),0n)

    // Starting at rest with every seat taken must not award a point.
    const all=[a]
    while (all.length<8) all.push(await join())
    for (const p of all.slice(1)) {
        p.link.frame(0n)
        p.link.frame(16_667n)
    }
    await until(()=>all.slice(1).every(p=>p.e.game_client_ack(p.c)===1n),"eight idle players")
    assert.equal(snapshot(a.e,findStar(a.e,a.c)).value,0n)
    for (const p of all) assert.equal(p.e.game_entity_value(p.e.game_client_local(p.c)),0n)

    // Fresh input works normally after reconnect.
    assert.equal(a.link.input(1),true)
    assert.equal(a.link.input(0),true)
    tA+=16_667n
    const movedZ=a.e.game_entity_z(a.link.frame(tA))
    assert.ok(movedZ<0n,"fresh input predicts after reconnect")
    await until(()=>a.e.game_client_ack(a.c)===7n,"post-reconnect input ack")
    assert.equal(a.e.game_entity_z(a.e.game_client_entity(a.c,0n)),movedZ,"server confirms post-reconnect input")
} finally {
    for (const link of links) link.close()
    await host.stop()
}
console.log("Online game passed on Wasm WebSockets: prediction, server-only scoring, contention, late join, tap/release, teardown and reconnect.")
