// Reusable Canvas 2D browser adapter for games using libs/game/online.flex.
// All view policy, coordinate mapping, interpolation and palette selection
// live in Flexscript (libs/game/net/view.flex); JS owns only browser devices.
import { connectOnline } from "/client.js"
import { bindControls } from "/controls.js"

const canvas=document.querySelector("canvas")
const ctx=canvas.getContext("2d")
const statusEl=document.querySelector("#status")
const playersEl=document.querySelector("#players")
const playerLabel=document.querySelector("#player-label")
const youKey=document.querySelector(".you-key")
const targetKey=document.querySelector("#target-key")
const youEl=document.querySelector("#you")
const youDot=document.querySelector("#you-dot")
const noticeEl=document.querySelector("#notice")
const noticeText=document.querySelector("#notice-text")

const nowUs=()=>BigInt(Math.floor(performance.now()*1000))
const hex=n=>"#"+(n&0xffffff).toString(16).padStart(6,"0")

// Static ambient motes in logical arena coordinates.
const motes=Array.from({length:36},(_,i)=>({
    x:(i*197+i*i*29+67)%1140+30,
    y:(i*89+i*i*13+41)%580+30,
    r:0.9+(i%3)*0.45,
    phase:i*0.91
}))

function roundRectPath(x,y,w,h,r) {
    ctx.beginPath()
    ctx.moveTo(x+r,y)
    ctx.arcTo(x+w,y,x+w,y+h,r)
    ctx.arcTo(x+w,y+h,x,y+h,r)
    ctx.arcTo(x,y+h,x,y,r)
    ctx.arcTo(x,y,x+w,y,r)
    ctx.closePath()
}

function starPath(cx,cy,outerR,innerR,rot) {
    ctx.beginPath()
    for (let i=0;i<10;i++) {
        const r=i&1 ? innerR : outerR
        const a=rot-Math.PI/2+i*Math.PI/5
        const px=cx+Math.cos(a)*r, py=cy+Math.sin(a)*r
        if (i===0) ctx.moveTo(px,py)
        else ctx.lineTo(px,py)
    }
    ctx.closePath()
}

function drawBackdrop(W,H,sec) {
    ctx.clearRect(0,0,W,H)

    // Subtle minor and major arena grid.
    ctx.lineWidth=1
    ctx.strokeStyle="rgba(148,195,255,0.045)"
    ctx.beginPath()
    for (let x=40;x<W;x+=40) {ctx.moveTo(x,0);ctx.lineTo(x,H)}
    for (let y=40;y<H;y+=40) {ctx.moveTo(0,y);ctx.lineTo(W,y)}
    ctx.stroke()

    ctx.strokeStyle="rgba(148,195,255,0.085)"
    ctx.beginPath()
    for (let x=200;x<W;x+=200) {ctx.moveTo(x,0);ctx.lineTo(x,H)}
    for (let y=160;y<H;y+=160) {ctx.moveTo(0,y);ctx.lineTo(W,y)}
    ctx.stroke()

    // Center reticle and arena ring.
    const cx=W/2, cy=H/2
    ctx.strokeStyle="rgba(148,195,255,0.11)"
    ctx.beginPath()
    ctx.arc(cx,cy,76,0,Math.PI*2)
    ctx.moveTo(cx-18,cy);ctx.lineTo(cx+18,cy)
    ctx.moveTo(cx,cy-18);ctx.lineTo(cx,cy+18)
    ctx.stroke()

    // Framed arena inset and corner ticks.
    const pad=24, tick=18
    roundRectPath(pad,pad,W-pad*2,H-pad*2,14)
    ctx.strokeStyle="rgba(130,184,255,0.12)"
    ctx.stroke()

    ctx.strokeStyle="rgba(76,232,255,0.34)"
    ctx.lineWidth=1.8
    ctx.beginPath()
    ctx.moveTo(pad,pad+tick);ctx.lineTo(pad,pad);ctx.lineTo(pad+tick,pad)
    ctx.moveTo(W-pad-tick,pad);ctx.lineTo(W-pad,pad);ctx.lineTo(W-pad,pad+tick)
    ctx.moveTo(pad,H-pad-tick);ctx.lineTo(pad,H-pad);ctx.lineTo(pad+tick,H-pad)
    ctx.moveTo(W-pad-tick,H-pad);ctx.lineTo(W-pad,H-pad);ctx.lineTo(W-pad,H-pad-tick)
    ctx.stroke()

    // Subtle breathing motes.
    ctx.fillStyle="#a8ccff"
    for (const m of motes) {
        ctx.globalAlpha=0.07+0.07*Math.sin(sec*1.1+m.phase)
        ctx.beginPath()
        ctx.arc(m.x,m.y,m.r,0,Math.PI*2)
        ctx.fill()
    }
    ctx.globalAlpha=1
}

function drawStar(x,y,id,pulse,sec) {
    const breathe=Math.sin(sec*3.4+id*1.7)
    const tilt=Math.sin(sec*2.1+id)*0.14

    // Relocation / spawn shimmer ring.
    if (pulse>0) {
        const p=pulse/1000
        ctx.strokeStyle="#ffd966"
        ctx.globalAlpha=p*0.75
        ctx.lineWidth=2.5*p+0.5
        ctx.beginPath()
        ctx.arc(x,y,16+(1-p)*46,0,Math.PI*2)
        ctx.stroke()
        ctx.globalAlpha=1
    }

    // Warm golden glow.
    const glowR=52+breathe*4
    const glow=ctx.createRadialGradient(x,y,4,x,y,glowR)
    glow.addColorStop(0,"rgba(255,212,82,0.38)")
    glow.addColorStop(0.45,"rgba(255,176,40,0.14)")
    glow.addColorStop(1,"rgba(255,176,40,0)")
    ctx.fillStyle=glow
    ctx.beginPath()
    ctx.arc(x,y,glowR,0,Math.PI*2)
    ctx.fill()

    // Rotating compass halo ticks.
    const haloR=25+breathe*1.4
    const spin=sec*0.65+id
    ctx.strokeStyle="rgba(255,218,108,0.42)"
    ctx.lineWidth=1.4
    ctx.beginPath()
    for (let i=0;i<4;i++) {
        const a=spin+i*Math.PI/2
        const c=Math.cos(a), s=Math.sin(a)
        ctx.moveTo(x+c*(haloR-3),y+s*(haloR-3))
        ctx.lineTo(x+c*(haloR+3),y+s*(haloR+3))
    }
    ctx.stroke()

    // Faceted 5-point gold star.
    const outerR=18.5+breathe*0.8, innerR=8.4+breathe*0.35
    const fill=ctx.createLinearGradient(x,y-outerR,x,y+outerR)
    fill.addColorStop(0,"#fff6c4")
    fill.addColorStop(0.48,"#ffc947")
    fill.addColorStop(1,"#e58912")
    starPath(x,y,outerR,innerR,tilt)
    ctx.fillStyle=fill
    ctx.fill()
    ctx.lineWidth=1.5
    ctx.strokeStyle="#fff7d6"
    ctx.stroke()

    // Crisp inner gleam.
    starPath(x,y,7.5,3.5,tilt)
    ctx.fillStyle="rgba(255,253,235,0.58)"
    ctx.fill()
}

function drawObject(x,y,tint,value,pulse,sec) {
    if (pulse>0) {
        const p=pulse/1000
        ctx.strokeStyle=tint
        ctx.globalAlpha=p*0.7
        ctx.lineWidth=2
        ctx.beginPath()
        ctx.arc(x,y,14+(1-p)*38,0,Math.PI*2)
        ctx.stroke()
        ctx.globalAlpha=1
    }

    const glow=ctx.createRadialGradient(x,y,2,x,y,36)
    glow.addColorStop(0,tint+"48")
    glow.addColorStop(1,tint+"00")
    ctx.fillStyle=glow
    ctx.beginPath()
    ctx.arc(x,y,36,0,Math.PI*2)
    ctx.fill()

    const r=13+Math.sin(sec*2.6)*0.7
    ctx.beginPath()
    ctx.moveTo(x,y-r);ctx.lineTo(x+r,y);ctx.lineTo(x,y+r);ctx.lineTo(x-r,y)
    ctx.closePath()
    ctx.fillStyle="#0a162a"
    ctx.fill()
    ctx.lineWidth=2.2
    ctx.strokeStyle=tint
    ctx.stroke()

    ctx.beginPath()
    ctx.arc(x,y,4.2,0,Math.PI*2)
    ctx.fillStyle=tint
    ctx.fill()

    if (value!==0n) {
        ctx.font="700 11px ui-monospace,SFMono-Regular,Menlo,monospace"
        ctx.textAlign="center"
        ctx.textBaseline="middle"
        ctx.fillStyle=tint
        ctx.fillText(String(value),x,y+24)
    }
}

function drawPlayer(W,x,y,id,heading,tint,value,speed,pulse,local,sec) {
    const rad=heading*Math.PI/180000
    const vx=Math.sin(rad), vy=-Math.cos(rad)
    const px=-vy, py=vx

    // Celebratory ring burst when player score changes.
    if (pulse>0) {
        const p=pulse/1000
        ctx.strokeStyle=tint
        ctx.globalAlpha=p*0.8
        ctx.lineWidth=3*p+0.8
        ctx.beginPath()
        ctx.arc(x,y,21+(1-p)*48,0,Math.PI*2)
        ctx.stroke()
        ctx.globalAlpha=1
    }

    // Soft radial aura beneath pilot.
    const glowR=local ? 56 : 44
    const glow=ctx.createRadialGradient(x,y,6,x,y,glowR)
    glow.addColorStop(0,tint+(local ? "4c" : "36"))
    glow.addColorStop(1,tint+"00")
    ctx.fillStyle=glow
    ctx.beginPath()
    ctx.arc(x,y,glowR,0,Math.PI*2)
    ctx.fill()

    // Velocity wake trail when moving.
    if (speed>40) {
        const s=speed/1000
        const len=18+s*26
        const tailX=x-vx*(16+len), tailY=y-vy*(16+len)
        const wake=ctx.createLinearGradient(x-vx*14,y-vy*14,tailX,tailY)
        wake.addColorStop(0,tint+"99")
        wake.addColorStop(1,tint+"00")
        ctx.fillStyle=wake
        ctx.beginPath()
        ctx.moveTo(x-vx*13+px*9,y-vy*13+py*9)
        ctx.lineTo(tailX,tailY)
        ctx.lineTo(x-vx*13-px*9,y-vy*13-py*9)
        ctx.closePath()
        ctx.fill()
    }

    // Distinct rotating tactical ring around local player.
    if (local) {
        const rot=sec*0.75
        ctx.strokeStyle=tint
        ctx.globalAlpha=0.62
        ctx.lineWidth=1.6
        for (let i=0;i<4;i++) {
            const a=rot+i*Math.PI/2
            ctx.beginPath()
            ctx.arc(x,y,29,a,a+0.92)
            ctx.stroke()
        }
        ctx.globalAlpha=1
    }

    // Directional heading chevron on the outer rim.
    ctx.beginPath()
    ctx.moveTo(x+vx*28.5,y+vy*28.5)
    ctx.lineTo(x+vx*19.5+px*6,y+vy*19.5+py*6)
    ctx.lineTo(x+vx*19.5-px*6,y+vy*19.5-py*6)
    ctx.closePath()
    ctx.fillStyle=tint
    ctx.fill()

    // Pilot body disc with subtle lit interior.
    const r=19
    const body=ctx.createRadialGradient(x-5,y-6,2,x,y,r)
    body.addColorStop(0,tint+"33")
    body.addColorStop(1,"#081325")
    ctx.beginPath()
    ctx.arc(x,y,r,0,Math.PI*2)
    ctx.fillStyle=body
    ctx.fill()
    ctx.lineWidth=local ? 3 : 2.3
    ctx.strokeStyle=tint
    ctx.stroke()

    if (local) {
        ctx.beginPath()
        ctx.arc(x,y,r-3,0,Math.PI*2)
        ctx.lineWidth=1
        ctx.strokeStyle="rgba(255,255,255,0.28)"
        ctx.stroke()
    }

    // Visible player score centered inside the disc.
    const scoreText=String(value)
    const fontSize=scoreText.length<=2 ? 14 : scoreText.length===3 ? 12 : 10
    ctx.font=`700 ${fontSize}px ui-monospace,SFMono-Regular,Menlo,monospace`
    ctx.textAlign="center"
    ctx.textBaseline="middle"
    ctx.fillStyle="#f7fbff"
    ctx.fillText(scoreText,x,y+0.5,30)

    // Crisp identity pill above (or below near top edge) player.
    const tag=local ? "YOU" : "P"+id
    ctx.font="700 11px ui-monospace,SFMono-Regular,Menlo,monospace"
    const tw=ctx.measureText(tag).width
    const pw=tw+14, ph=18
    const lx=Math.max(pw/2+8,Math.min(W-pw/2-8,x))
    const offset=local ? 39 : 34
    const ly=y<62 ? y+offset : y-offset

    roundRectPath(lx-pw/2,ly-ph/2,pw,ph,9)
    ctx.fillStyle=local ? "rgba(9,20,38,0.92)" : "rgba(8,16,32,0.84)"
    ctx.fill()
    ctx.lineWidth=local ? 1.4 : 1
    ctx.strokeStyle=local ? tint : tint+"75"
    ctx.stroke()

    ctx.fillStyle=local ? "#ffffff" : tint
    ctx.fillText(tag,lx,ly+0.5)
}

function showError(message) {
    statusEl.dataset.online="false"
    statusEl.dataset.state="offline"
    statusEl.textContent="Offline"
    noticeEl.hidden=false
    noticeEl.dataset.kind="error"
    noticeText.textContent=message
}

async function start() {
    let instance
    try {
        ;({instance}=await WebAssembly.instantiateStreaming(fetch("/game.wasm")))
    } catch (err) {
        showError("Unable to load game module.")
        throw err
    }

    const e=instance.exports
    if (!e.game_online_view || !e.game_online_view_update) {
        showError("Game module is missing the default online view.")
        return
    }

    const view=e.game_online_view()
    const W=Number(e.game_online_view_width())
    const H=Number(e.game_online_view_height())
    const STRIDE=Number(e.game_online_view_stride())

    let clearControls=()=>{}
    let hadSession=false
    let lastPlayers="", lastYou="", lastColor=""

    const scheme=location.protocol==="https:" ? "wss:" : "ws:"
    const link=connectOnline(e,scheme+"//"+location.host+"/game",{
        status(state,code,reason) {
            const online=state==="online"
            if (!online) {
                clearControls()
                targetKey.hidden=true
                playerLabel.textContent="players"
                e.game_online_view_reset(view)
            } else {
                hadSession=true
            }
            statusEl.dataset.online=String(online)
            statusEl.dataset.state=state
            noticeEl.hidden=online

            if (online) {
                statusEl.textContent="Online"
                return
            }
            if (state==="connecting") {
                statusEl.textContent=hadSession ? "Reconnecting" : "Connecting"
                noticeEl.dataset.kind=hadSession ? "reconnecting" : "connecting"
                noticeText.textContent=hadSession ? "Reconnecting to room…" : "Connecting to room…"
                return
            }
            hadSession=true
            const terminal=code===4002 || code===1008
            statusEl.textContent=terminal ? "Offline" : "Reconnecting"
            noticeEl.dataset.kind=terminal ? "error" : "reconnecting"
            noticeText.textContent=reason
                ? (terminal ? reason : reason+" · Reconnecting…")
                : (terminal ? "Incompatible session. Reload to try again." : "Connection lost · Reconnecting…")
            playersEl.textContent=lastPlayers="0"
            youEl.textContent=lastYou="–"
            youEl.style.color=lastColor=""
            youDot.style.background=""
            youDot.style.boxShadow=""
        }
    })
    clearControls=bindControls(link,canvas)

    function frame() {
        const dpr=Math.min(devicePixelRatio || 1,2)
        const rw=Math.max(1,Math.round(canvas.clientWidth*dpr))
        const rh=Math.max(1,Math.round(canvas.clientHeight*dpr))
        if (canvas.width!==rw || canvas.height!==rh) {
            canvas.width=rw
            canvas.height=rh
        }
        ctx.setTransform(rw/W,0,0,rh/H,0,0)

        const t=nowUs()
        const sec=Number(t)/1e6
        drawBackdrop(W,H,sec)

        const local=link.frame(t)
        if (local) {
            const count=Number(e.game_online_view_update(view,link.client,link.lastSnapshot,t))
            const pText=String(e.game_online_view_players(view))
            if (pText!==lastPlayers) {
                playersEl.textContent=lastPlayers=pText
                playerLabel.textContent=pText==="1"?"player":"players"
            }
            const yText="You · "+e.game_online_view_score(view)
            if (yText!==lastYou) {youEl.textContent=lastYou=yText}
            const myTint=hex(Number(e.game_online_view_color(view)))
            if (myTint!==lastColor) {
                lastColor=myTint
                youEl.style.color=myTint
                youKey.style.borderColor=myTint
                youDot.style.background=myTint
                youDot.style.boxShadow="0 0 10px "+myTint
            }

            if (count>0) {
                let showTarget=false
                const items=new BigInt64Array(
                    e.memory.buffer,
                    Number(e.game_online_view_items(view)),
                    count*STRIDE
                )
                for (let i=0;i<items.length;i+=STRIDE) {
                    const role=Number(items[i])
                    const id=Number(items[i+1])
                    const x=Number(items[i+3])/10
                    const y=Number(items[i+4])/10
                    const heading=Number(items[i+5])
                    const tint=hex(Number(items[i+6]))
                    const value=items[i+7]
                    const speed=Number(items[i+8])
                    const pulse=Number(items[i+9])
                    if (role===3) {
                        showTarget=true
                        drawStar(x,y,id,pulse,sec)
                    }
                    else if (role===4) drawObject(x,y,tint,value,pulse,sec)
                    else if (role===1 || role===2) {
                        drawPlayer(W,x,y,id,heading,tint,value,speed,pulse,role===2,sec)
                    }
                }
                if (targetKey.hidden===showTarget) targetKey.hidden=!showTarget
            }
        }
        requestAnimationFrame(frame)
    }
    requestAnimationFrame(frame)
}

start()
