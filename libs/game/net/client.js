// Browser or Bun WebSocket adapter. Owns one ordered connection at a time.
// The application pumps flush() after queuing local controls. Acks also
// flush any backlog for which the replica has just regained wire credit.
export function connectGame(e,client,url,{
    received=()=>{}, status=()=>{}, retryMs=1000
}={}) {
    if (!client || !Number.isFinite(retryMs) || retryMs<0) throw Error("Invalid game client")
    const offset=Number(e.game_net_buffer(client))
    const capacity=Number(e.game_net_capacity(client))
    const size=Number(e.game_net_input_bytes())
    let socket,timer,ready=false
    function flush() {
        if (!ready || socket?.readyState!==WebSocket.OPEN) return
        let p
        while ((p=e.game_client_output(client))) {
            socket.send(new Uint8Array(e.memory.buffer,Number(p),size))
            e.game_client_sent(client)
        }
    }
    function open() {
        e.game_client_reset(client)
        const link=socket=new WebSocket(url)
        let invalid=false
        link.binaryType="arraybuffer"
        status("connecting")
        link.onmessage=({data})=>{
            if (link!==socket || link.readyState!==WebSocket.OPEN) return
            let kind=0
            if (data instanceof ArrayBuffer && data.byteLength<=capacity) {
                new Uint8Array(e.memory.buffer,offset,data.byteLength).set(new Uint8Array(data))
                kind=Number(e.game_client_receive(client,BigInt(offset),BigInt(data.byteLength)))
            }
            if (!kind) {
                ready=false
                invalid=true
                link.close(4002,"Incompatible or invalid world update")
                return
            }
            received(kind)
            // A game can leave while validating its own baseline or edits.
            if (link!==socket) return
            if (kind===1 && !ready) {
                ready=true
                status("online")
            }
            flush()
        }
        link.onclose=({code,reason})=>{
            if (link!==socket) return
            ready=false
            e.game_client_reset(client)
            // Some peers report only a generic close on protocol failure.
            if (invalid) {
                status("offline",4002,"Incompatible or invalid world update")
                return
            }
            if (retryMs && code!==4002 && code!==1008) timer=setTimeout(open,retryMs)
            status("offline",code,reason)
        }
    }
    open()
    return {
        flush,
        get ready(){return ready},
        close() {
            clearTimeout(timer)
            const old=socket
            socket=null
            ready=false
            e.game_client_reset(client)
            old?.close()
        }
    }
}

// All gameplay, edge handling, fixed steps and replay run in Flexscript.
// Pass time in monotonic microseconds or use the platform clock.
export function connectOnline(e,url,{status,received,retryMs}={}) {
    const client=e.game_open(0n)
    const controls=e.game_online_controls()
    const now=()=>BigInt(Math.floor(performance.now()*1000))
    let last=0n
    const link=connectGame(e,client,url,{
        retryMs,
        status(state,code,reason) {
            if (state!=="online") {
                last=0n
                e.game_online_reset(controls)
                e.game_reset?.(client)
            }
            status?.(state,code,reason)
        },
        received(kind) {
            const time=now()
            if (kind===1) last=time
            e.game_received?.(client,BigInt(kind),time)
            received?.(kind,client)
        }
    })
    return {
        client,
        get ready(){return link.ready},
        get lastSnapshot(){return last},
        input(keys,yaw=0,pitch=0) {
            return link.ready && !!e.game_online_sample(controls,BigInt(keys),BigInt(yaw),BigInt(pitch))
        },
        point(x,z,active=true) {
            return link.ready && !!e.game_online_point(controls,BigInt(x),BigInt(z),active?1n:0n)
        },
        frame(time=now()) {
            if (!link.ready || !e.game_online_frame(client,controls,BigInt(time))) return 0n
            link.flush()
            return e.game_client_local(client)
        },
        close() {
            link.close()
            last=0n
            e.game_online_reset(controls)
            e.game_reset?.(client)
        }
    }
}
