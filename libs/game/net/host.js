// Optional Bun device. The Wasm instance owns the room, handles every input
// and selects each recipient's data. Never take a player ID from the wire.
export function serveGame(e, room, {
    hostname="127.0.0.1", port=5374, path="/game", hz=60, snapshotEvery=3,
    join=s=>e.game_server_join(s,0n,0n,0n), step, leave=e.game_server_leave,
    authorize, fetch=()=>new Response("Not found",{status:404}),
}={}) {
    if (!room || typeof step!=="function" || !Number.isInteger(hz) || hz<1 || hz>1000 ||
        !Number.isInteger(snapshotEvery) || snapshotEvery<1 || snapshotEvery>hz) {
        throw Error("Invalid game server, simulation step or tick configuration")
    }
    const clock=e.game_clock(BigInt(hz),8n)
    const period=BigInt(snapshotEvery)
    const clients=new Set()
    const offset=Number(e.game_net_buffer(room))
    const inputBytes=Number(e.game_net_input_bytes())
    const now=()=>BigInt(Math.floor(performance.now()*1000))
    let stopped=false, closing

    function remove(ws) {
        if (clients.delete(ws)) leave(room,ws.data.id)
    }
    function drop(ws,code,reason) {
        remove(ws)
        ws.close(code,reason)
    }
    function send(ws,bytes) {
        // The next snapshot reuses the same scratch, even in this tick.
        const data=new Uint8Array(e.memory.buffer,offset,Number(bytes)).slice()
        if (ws.sendBinary(data)>0) return true
        drop(ws,1013,"Slow receiver")
        return false
    }
    function update(ws) {
        // Bound catch-up work per connection. Deliver history before allowing
        // a client to simulate against the new baseline.
        for (let i=0;i<4;i++) {
            const delta=e.game_server_changes(room,ws.data.id)
            if (!delta) {
                const state=e.game_server_snapshot(room,ws.data.id)
                if (state) send(ws,state)
                else drop(ws,1011,"Invalid server state")
                return
            }
            if (!send(ws,delta)) return
        }
    }
    const host=Bun.serve({
        hostname,port,
        async fetch(req,server) {
            const url=new URL(req.url)
            if (url.pathname!==path) return fetch(req)
            const origin=req.headers.get("origin")
            if (req.method!=="GET" || (origin && origin!==url.origin) ||
                (authorize && !(await authorize(req)))) return new Response("Forbidden",{status:403})
            if (stopped) return new Response("Stopped",{status:503})
            if (!server.upgrade(req,{data:{id:0n}})) return new Response("WebSocket required",{status:426})
        },
        websocket:{
            maxPayloadLength:inputBytes, backpressureLimit:524288, closeOnBackpressureLimit:true,
            open(ws) {
                if (stopped) return ws.close(1001,"Stopped")
                const id=join(room)
                if (!id) return ws.close(1013,"Room full")
                ws.data.id=id
                clients.add(ws)
                update(ws)
            },
            message(ws,message) {
                if (!clients.has(ws)) return
                if (typeof message!=="string" && message.byteLength===inputBytes) {
                    new Uint8Array(e.memory.buffer,offset,inputBytes).set(message)
                    if (e.game_server_input(room,ws.data.id,BigInt(offset),BigInt(inputBytes))) return
                }
                drop(ws,1008,"Invalid control packet")
            },
            close:remove,
        }
    })
    e.game_advance(clock,now())
    const timer=setInterval(()=>{
        let ticks=Number(e.game_advance(clock,now()))
        while (ticks-->0) {
            const tick=e.game_server_step(room)
            step(room,tick)
            if (tick%period===0n) for (const ws of clients) update(ws)
        }
    },Math.max(1,Math.floor(250/hz)))
    return {
        get port(){return host.port},
        get players(){return clients.size},
        stop() {
            if (closing) return closing
            stopped=true
            clearInterval(timer)
            // Bun 1.3.11 can keep counting peers rejected by ws.close()
            // even after both endpoints closed. stop(true) still unbinds
            // and terminates the real sockets, but its promise then hangs.
            const stale=host.pendingWebSockets-clients.size
            const done=host.stop(true)
            for (const ws of clients) remove(ws)
            closing=stale>0 && host.pendingWebSockets===stale ? Promise.resolve() : done
            return closing
        }
    }
}

// The game/online.flex convention. The clock and input budget are shared
// with connectOnline. The optional world tick runs once, even in idle rooms.
export function serveOnline(e,options={}) {
    if (!e.game_open || !e.game_online_step || !e.game_play) {
        throw Error('Import "game/online.flex" and provide game_open(host) and game_play(server,player,cmd)')
    }
    return serveGame(e,e.game_open(1n),{
        join:e.game_join ?? e.game_online_join,
        ...options,
        hz:Number(e.game_online_hz()),snapshotEvery:Number(e.game_online_period()),
        step(s,tick) {
            e.game_tick?.(s,tick)
            e.game_online_step(s,tick)
        }
    })
}
