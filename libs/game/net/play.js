// Bun device for a single compiled game. Only explicit assets are public.
// The host and every browser get identical bytes, even during a rebuild.
import { serveOnline } from "./host.js"

export async function playOnline(file,{
    page=import.meta.dir+"/index.html", script=import.meta.dir+"/browser.js",
    wasmPath="/game.wasm", ...options
}={}) {
    const bytes=await Bun.file(file).arrayBuffer()
    const {instance}=await WebAssembly.instantiate(bytes)
    const routes=new Map([
        ["/",Bun.file(page)],
        ["/browser.js",Bun.file(script)],
        ["/client.js",Bun.file(import.meta.dir+"/client.js")],
        ["/controls.js",Bun.file(import.meta.dir+"/controls.js")],
    ])
    return serveOnline(instance.exports,{
        ...options,
        fetch(req) {
            const path=new URL(req.url).pathname
            if (path===wasmPath) return new Response(bytes,{headers:{
                "Content-Type":"application/wasm","Cache-Control":"no-store"
            }})
            const asset=routes.get(path)
            return asset ? new Response(asset,{headers:{"Cache-Control":"no-store"}})
                : new Response("Not found",{status:404})
        }
    })
}

if (import.meta.main) {
    const hostname=process.env.GAME_HOST || "127.0.0.1"
    const server=await playOnline(process.argv[2],{hostname,port:Number(process.env.GAME_PORT ?? 5374)})
    console.log("Open http://"+hostname+":"+server.port+"/ in two tabs")
    for (const signal of ["SIGINT","SIGTERM"]) process.once(signal,()=>server.stop())
}
