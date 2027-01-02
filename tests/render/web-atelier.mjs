// Runs in the bundled page, with the same DOM actions as an editor user.
export async function exerciseAtelier(photo, fallback) {
    const $ = sel => document.querySelector(sel)
    const assert = (ok,reason) => {if (!ok) throw Error(reason+" "+$("#status").textContent)}
    const frame = () => new Promise(requestAnimationFrame)
    const wait = async (fn,reason) => {
        for (let i=0;i<600;i++) {
            if (fn()) return
            await frame()
        }
        assert(false,reason)
    }
    await wait(()=>$("#loading").hidden,"initialization")
    const canvas=$("canvas"), ctx=canvas.getContext("2d")
    const backend=fallback==="software"?"Software":fallback==="webgl2"?"WebGL 2":"WebGPU"
    const check = () => {
        assert($("#meter").textContent.startsWith(backend),"backend "+$("#meter").textContent)
        if (!fallback) assert($("#meter").textContent.includes("Ray tracing"),"dynamic scene should keep tracing")
        assert(document.documentElement.scrollWidth<=innerWidth,"horizontal overflow")
        assert(!$("#status").textContent.includes("Couldn’t"),"render")
    }
    check()
    const read=()=>ctx.getImageData(0,0,canvas.width,canvas.height).data
    const changed = async (before,fraction=0.01)=>{
        await wait(()=>{
            const after=read()
            if (after.length!==before.length) return true
            // Cream print and gold fabric can have the same red value.
            // Count each changed pixel once, regardless of which channel
            // carries the contrast or where a thin stroke lands.
            let diff=0
            const limit=before.length/4*fraction
            for (let i=0;i<after.length;i+=4) {
                if (Math.abs(after[i]-before[i])>36 || Math.abs(after[i+1]-before[i+1])>36 ||
                    Math.abs(after[i+2]-before[i+2])>36) {
                    if (++diff>limit) return true
                }
            }
            return false
        },"character did not change")
        check()
    }
    const input=(el,n)=>{
        el.value=n
        el.dispatchEvent(new Event("input",{bubbles:true}))
        el.dispatchEvent(new Event("change",{bubbles:true}))
    }
    const button=(group,i)=>$(group+" button:nth-of-type("+i+")").click()
    // Keep browser downloads in memory. The command-line driver can opt
    // into writing the exact source and profile for a compiler check.
    const downloads=new Map()
    const click=HTMLAnchorElement.prototype.click
    HTMLAnchorElement.prototype.click=function() {
        if (!this.download) return click.call(this)
        downloads.set(this.download,fetch(this.href).then(r=>r.blob()))
    }
    const sheet=read()
    button(".view",1)
    await changed(sheet)
    const original=read()
    assert($("#slider0").value==="1810","initial profile")
    input($("#slider1"),520)
    // At wide aspect ratios the shoulders occupy less than 1% of the
    // viewport. Still require hundreds of high-contrast pixel changes.
    await changed(original,0.003)
    $("#undo").click()
    assert($("#slider1").value==="374","undo")
    $("#redo").click()
    assert($("#slider1").value==="520","redo")
    $("#duplicateBtn").click()
    button("#destinations",1)
    assert($("#slider1").value==="520" && $(".view button:nth-child(3)").ariaPressed==="true","duplicate and compare")
    const measurements=()=>Array.from(document.querySelectorAll("#fields input[type=range]"),el=>el.value).join(",")
    const before=measurements()
    $("#vary").click()
    assert(before!==measurements(),"vary the copy")
    $("#undo").click()
    assert(before===measurements(),"undo the build in one step")
    input($("#slider1"),378)
    button(".cast",1)
    assert($("#slider1").value==="520","editing a copy cannot change the original")
    button(".cast",2)
    $("#undo").click()
    assert($("#slider1").value==="520","destination has its own history")
    $("#undo").click()
    assert($("#slider1").value==="411","second character")
    button(".cast",1)
    button(".view",1)
    assert($("#slider1").value==="520","preserve edits")
    $("#source").click()
    const source=$("#snippet").textContent
    assert(source.includes("fn create_kai(e)") && source.includes("HUMAN_SHOULDERS,520") &&
        source.includes("HUMAN_HAIR_TOUSLED") && source.includes("0xc98964") &&
        source.includes("HUMAN_FLIGHT") && source.includes("HUMAN_SLING") &&
        source.includes("HUMAN_FACE_WIDTH,278") && source.includes("HUMAN_MOUTH_WIDTH,608"),"recipe parameters")
    $("#saveSource").click()
    assert(await (await downloads.get("kai.flex")).text()===source,"source export")
    $("#recipe [data-close]").click()
    $("#save").click()
    const data=await downloads.get("Kai.human")
    assert(data?.size===352,"binary export")
    window.atelierTestFiles=[source,Array.from(new Uint8Array(await data.arrayBuffer()))]
    $("#reset").click()
    assert($("#slider1").value==="374","reset")
    const load=file=>{
        const dt=new DataTransfer()
        dt.items.add(new File([file],"edited.human"))
        $("#file").files=dt.files
        $("#file").dispatchEvent(new Event("change"))
    }
    load(data)
    await wait(()=>$("#slider1").value==="520","import")
    load(new Uint8Array(data.size))
    await wait(()=>$("#status").textContent.includes("Invalid character"),"invalid file feedback")
    assert($("#slider1").value==="520","invalid import cannot change the person")
    $("#undo").click()
    assert($("#slider1").value==="374","undo import")
    const body=read()
    button(".cast",4)
    assert($("#slider0").value==="1660","fourth independent character")
    button(".view",5)
    button(".tabs",5)
    assert($('[title="Bag · Tote"]').ariaPressed==="true","market bag")
    await changed(body)
    const pair=read()
    $('[title="Print · Waves"]').click()
    // The thin ink strokes cover only a small part of the rear half.
    await changed(pair,0.0004)
    $(".toggle").click()
    assert($(".toggle").ariaPressed==="true","vest on")
    $("#undo").click()
    assert($(".toggle").ariaPressed==="false","vest off")
    button(".tabs",4)
    button(".outfits",1)
    assert($('[title="Top · Flight"]').ariaPressed==="true","quick outfit")
    button(".tabs",1)
    assert($("#slider0").value==="1660","change outfit without resizing")
    $("#reset").click()
    button(".cast",1)
    button(".view",1)
    const full=read()
    button(".tabs",2)
    input($("#slider12"),490)
    await changed(full)
    const initialFace=read()
    input($("#slider38"),1000)
    await changed(initialFace,0.001)
    $("#undo").click()
    assert($("#slider38").value==="278","undo face width")
    const v2=new Uint8Array(await data.arrayBuffer()).slice(0,312)
    v2[6]=2
    load(v2)
    await wait(()=>$("#slider38").value==="500","load an older face")
    for(let i=39;i<=42;i++) assert($("#slider"+i).value==="500","migrated controls")
    $("#undo").click()
    assert($("#slider38").value==="278","undo a migrated profile")
    button(".tabs",3)
    button(".choices",4)
    button(".tabs",4)
    button(".choices",3)
    button(".view",2)
    await frame()
    const portrait=read()
    button("#poses",3)
    assert($(".view button").getAttribute("aria-pressed")==="true","walk reveals the legs")
    assert($("#play").getAttribute("aria-label")==="Pause animation","walk starts on selection")
    await wait(()=>Number($("#scrub").value)>220,"walk clock stopped")
    const moving=read()
    await changed(moving,0.003)
    $("#play").click()
    const paused=$("#scrub").value
    await frame()
    await frame()
    assert($("#scrub").value===paused,"pause holds the stride")
    input($("#scrub"),120)
    await changed(portrait)
    const stride=read()
    input($("#scrub"),650)
    await changed(stride)
    const solo=read()
    button(".view",3)
    await changed(solo)
    assert($("#elapsed").textContent==="0.65 s","scrub")
    button(".view",1)
    button("#poses",2)
    $("#reset").click()
    button(".tabs",1)
    await frame()
    await frame()
    check()
    if (photo) {
        $("#capture").click()
        $("#capture").click()
        await wait(()=>$("#status").textContent.includes("canceled"),"cancel photo")
        assert(!downloads.has("Kai.png"),"canceled export")
        $("#capture").click()
        await wait(()=>$("#status").textContent.includes("Saved"),"export")
        const png=await downloads.get("Kai.png")
        assert(png?.type==="image/png" && png.size>4096,"PNG received")
        const decoded=await createImageBitmap(png)
        assert(decoded.width>160 && decoded.height>160,"decoded photo size")
        decoded.close()
    }
    HTMLAnchorElement.prototype.click=click
    return "Atelier "+$("#meter").textContent+" variants, profile I/O, source, history, wardrobe, turnaround, portrait, walk and lineup passed"+(photo?" including PNG and cancellation":"")
}
