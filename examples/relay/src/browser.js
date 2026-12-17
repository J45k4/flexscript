import { connectOnline } from "/client.js"
import { bindControls } from "/controls.js"

const canvas=document.querySelector("canvas")
const ctx=canvas.getContext("2d")
const status=document.querySelector("#status")
const notice=document.querySelector("#notice")
const lit=document.querySelector("#lit")
const players=document.querySelector("#players")
const you=document.querySelector("#you")
const now=()=>BigInt(Math.floor(performance.now()*1000))
const color=n=>"#"+n.toString(16).padStart(6,"0")
const {instance}=await WebAssembly.instantiateStreaming(fetch("/relay.wasm"))
const e=instance.exports
let clearControls
const scheme=location.protocol==="https:" ? "wss:" : "ws:"
const link=connectOnline(e,scheme+"//"+location.host+"/game",{
    status(state,code,reason) {
        if (state!=="online") clearControls?.()
        status.dataset.online=state==="online"
        status.textContent=state
        notice.hidden=state==="online"
        if (state==="connecting") notice.textContent="Joining the circuit…"
        if (state==="offline") {
            const terminal=code===4002 || code===1008
            notice.textContent=reason || (terminal?"Incompatible session. Reload to try again.":"Connection lost. Rejoining…")
            players.textContent="0"
            lit.textContent="– / 8"
            you.textContent="–"
        }
    }
})

const c=link.client
clearControls=bindControls(link,canvas)

// Thin Canvas 2D command device. The Flexscript view supplies screen
// coordinates, alpha, palette and draw order in nine 64-bit words per op.
function draw(count) {
    const dpr=Math.min(devicePixelRatio,2)
    const w=Math.round(canvas.clientWidth*dpr), h=Math.round(canvas.clientHeight*dpr)
    if (w!==canvas.width || h!==canvas.height) {canvas.width=w;canvas.height=h}
    ctx.setTransform(w/1200,0,0,h/640,0,0)
    ctx.clearRect(0,0,1200,640)
    ctx.lineCap="round"
    ctx.textAlign="center"
    ctx.font="bold 15px ui-monospace, monospace"
    const data=new Int32Array(e.memory.buffer,Number(e.relay_commands()),count*18)
    for (let i=0;i<data.length;i+=18) {
        const op=data[i], tint=color(data[i+2]), x=data[i+6], y=data[i+8]
        const a=data[i+10], b=data[i+12], d=data[i+14], f=data[i+16]
        ctx.globalAlpha=data[i+4]/1000
        ctx.fillStyle=ctx.strokeStyle=tint
        ctx.beginPath()
        if (op===1) {
            ctx.lineWidth=d
            ctx.moveTo(x,y)
            ctx.lineTo(a,b)
            ctx.stroke()
        } else if (op===5) {
            ctx.moveTo(x,y)
            ctx.lineTo(a,b)
            ctx.lineTo(d,f)
            ctx.fill()
        } else if (op===6) {
            ctx.fillText(b?"YOU":"P"+a,x,Math.max(17,y))
        } else {
            if (op===4) {
                const gradient=ctx.createRadialGradient(x,y,0,x,y,a)
                gradient.addColorStop(0,tint)
                gradient.addColorStop(1,tint+"00")
                ctx.fillStyle=gradient
            }
            ctx.arc(x,y,a,0,Math.PI*2)
            if (op===3) {ctx.lineWidth=b;ctx.stroke()}
            else ctx.fill()
        }
    }
}
function frame() {
    const t=now()
    if (link.frame(t)) {
        draw(Number(e.relay_view(c,t)))
        const n=e.relay_lights()
        lit.textContent=n+" / 8"
        players.textContent=e.relay_players()
        you.textContent="You · "+e.game_entity_value(e.game_client_local(c))
        you.style.color=color(e.relay_color(e.game_client_self(c)))
        notice.hidden=n!==8n
        if (!notice.hidden) notice.textContent="Circuit complete!"
    }
    requestAnimationFrame(frame)
}
requestAnimationFrame(frame)
