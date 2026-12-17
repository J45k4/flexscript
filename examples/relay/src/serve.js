import { playOnline } from "../../../libs/game/net/play.js"

export function relayServer({hostname="127.0.0.1",port=5374}={}) {
    return playOnline("build/relay/relay.wasm",{
        hostname,port,wasmPath:"/relay.wasm",
        page:import.meta.dir+"/index.html", script:import.meta.dir+"/browser.js"
    })
}

if (import.meta.main) {
    const hostname=process.env.RELAY_HOST || "127.0.0.1"
    const server=await relayServer({hostname,port:Number(process.env.RELAY_PORT ?? 5374)})
    console.log("Relay · open http://"+hostname+":"+server.port+"/ in two tabs")
    for (const signal of ["SIGINT","SIGTERM"]) process.once(signal,()=>server.stop())
}
