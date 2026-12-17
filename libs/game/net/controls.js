// Browser device for the stock 12 m × 6.4 m arena. A game with another
// camera or action map can call link.input() and link.point() directly.
export function bindControls(link,canvas) {
    const actions={KeyW:1,ArrowUp:1,KeyS:2,ArrowDown:2,KeyA:4,ArrowLeft:4,KeyD:8,ArrowRight:8,Space:16}
    const held=new Set()
    function key(event) {
        if (!Object.hasOwn(actions,event.code) || !link.ready) return
        if (event.type==="keydown" && (event.altKey || event.ctrlKey || event.metaKey)) return
        event.preventDefault()
        if (event.repeat) return
        if (event.type==="keydown") held.add(event.code)
        else held.delete(event.code)
        let mask=0
        for (const code of held) mask|=actions[code]
        link.input(mask)
    }
    let pointer=null
    function aim(event) {
        if (pointer!==event.pointerId) return
        const box=canvas.getBoundingClientRect()
        if (box.width && box.height) {
            link.point(Math.round(((event.clientX-box.left)/box.width-.5)*12000),
                Math.round(((event.clientY-box.top)/box.height-.5)*6400))
        }
    }
    function release() {
        pointer=null
        link.point(0,0,false)
    }
    function clear() {
        held.clear()
        link.input(0)
        release()
    }
    addEventListener("keydown",key)
    addEventListener("keyup",key)
    addEventListener("blur",clear)
    canvas.onpointerdown=event=>{
        if (!link.ready || pointer!==null || event.button!==0) return
        pointer=event.pointerId
        canvas.setPointerCapture(pointer)
        aim(event)
    }
    canvas.onpointermove=aim
    canvas.onlostpointercapture=event=>{if (pointer===event.pointerId) release()}
    return clear
}
