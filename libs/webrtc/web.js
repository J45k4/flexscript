// Browser device for import "webrtc". Signaling belongs to the application.
// Never keep a Wasm memory view across an await or an allocating export.
export function connectWebRTC(instance, {
    configuration = {}, label = "flexscript", gatherMs = 5000, connectMs = 120000
} = {}) {
    const e = instance.exports
    if (e.rtc_available()) throw Error("WebRTC adapter already connected")
    if (typeof RTCPeerConnection !== "function") {
        return {available:false, pump() {}, close() {}}
    }
    const encoder = new TextEncoder()
    const decoder = new TextDecoder("utf-8", {fatal:true})
    const slots = Array(Number(e.rtc__capacity()))
    const options = [{ordered:true}, {ordered:false}, {ordered:false, maxRetransmits:0}]
    const descriptionError = 1n, connectionError = 2n, channelError = 3n
    const view = (p,n) => new Uint8Array(e.memory.buffer, Number(p), Number(n))
    let closed = false

    function current(peer) {
        return !closed && slots[peer.slot] === peer && e.rtc__active(peer.slot) === peer.id
    }
    function dispose(peer) {
        clearTimeout(peer.gather)
        clearTimeout(peer.connect)
        slots[peer.slot] = undefined
        const {channel,pc} = peer
        if (channel?.readyState === "open") {
            // Let SCTP finish the stream reset before closing DTLS. Closing
            // both immediately can report a transport error to the other end.
            const timeout = setTimeout(() => pc.close(),1500)
            channel.onclose = () => { clearTimeout(timeout); pc.close() }
            channel.close()
        } else pc.close()
    }
    function end(peer,reason) {
        if (slots[peer.slot] !== peer) return
        e.rtc__end(peer.id,reason)
        dispose(peer)
    }
    function waitForConnection(peer) {
        peer.connect = setTimeout(() => end(peer,connectionError), connectMs)
    }
    function local(peer) {
        const {pc,id} = peer
        if (!current(peer) || !peer.gathering) return
        clearTimeout(peer.gather)
        peer.gathering = false
        const sdp = pc.localDescription?.sdp
        if (!sdp || !/^a=candidate:/m.test(sdp)) return end(peer,connectionError)
        const bytes = encoder.encode(sdp)
        const at = e.rtc__local(id,BigInt(bytes.length))
        if (!at) return dispose(peer)
        view(at,bytes.length).set(bytes)
        if (pc.localDescription.type === "answer") waitForConnection(peer)
    }
    function bind(peer,channel) {
        if (!current(peer)) return channel.close()
        const {id} = peer
        const spec = options[Number(e.rtc__mode(id))]
        if (peer.channel || channel.label !== label || channel.ordered !== spec.ordered ||
            channel.maxPacketLifeTime !== null || channel.maxRetransmits !== (spec.maxRetransmits ?? null)) {
            channel.close()
            return end(peer,channelError)
        }
        peer.channel = channel
        channel.binaryType = "arraybuffer"
        channel.onclose = () => end(peer,0n)
        channel.onerror = () => end(peer,channelError)
        channel.onmessage = ({data}) => {
            if (!current(peer)) return
            const n = data instanceof ArrayBuffer ? data.byteLength : 0
            const at = e.rtc__incoming(id,BigInt(n))
            if (!at) return dispose(peer)
            view(at,n).set(new Uint8Array(data))
        }
        function open() {
            if (!current(peer) || peer.ready) return
            if (!e.rtc__opened(id)) return end(peer,channelError)
            clearTimeout(peer.connect)
            peer.ready = true
        }
        channel.onopen = open
        if (channel.readyState === "open") open()
    }
    async function negotiate(peer,op) {
        const {pc,id} = peer
        try {
            if (op === 1n) {
                bind(peer,pc.createDataChannel(label,options[Number(e.rtc__mode(id))]))
            } else {
                const sdp = decoder.decode(view(e.rtc__remote(id),e.rtc__remote_size(id)))
                if (op === 3n) waitForConnection(peer)
                await pc.setRemoteDescription({type:op === 2n ? "offer" : "answer",sdp})
                if (op === 3n || !current(peer)) return
            }
            // Finish creating the local description before installing it.
            // In particular a rapid cancel/re-offer must not race the browser
            // setting up the new transport's certificate.
            const description = op === 1n ? await pc.createOffer() : await pc.createAnswer()
            if (!current(peer)) return
            await pc.setLocalDescription(description)
            if (!current(peer)) return
            // Non-trickle ICE. A blocked STUN server should not prevent LAN play.
            peer.gathering = true
            peer.gather = setTimeout(() => local(peer),gatherMs)
            if (pc.iceGatheringState === "complete") local(peer)
        } catch {
            end(peer,descriptionError)
        }
    }
    function start(slot,id) {
        const pc = new RTCPeerConnection(configuration)
        const peer = {pc,slot,id}
        slots[slot] = peer
        pc.onicegatheringstatechange = () => {
            if (pc.iceGatheringState === "complete") local(peer)
        }
        pc.onconnectionstatechange = () => {
            if (pc.connectionState === "failed") end(peer,connectionError)
            if (pc.connectionState === "closed") end(peer,0n)
        }
        pc.ondatachannel = ({channel}) => bind(peer,channel)
        pc.ontrack = () => end(peer,descriptionError)
        return peer
    }
    function pump() {
        if (closed) return
        for (let i=0; i<slots.length; i++) {
            const slot = BigInt(i)
            const id = e.rtc__active(slot)
            let peer = slots[i]
            if (peer && peer.id !== id) {
                dispose(peer)
                peer = undefined
            }
            if (!id) continue
            try {
                peer ??= start(slot,id)
                const op = e.rtc__take(id)
                if (op) negotiate(peer,op)
                const channel = peer.channel
                while (peer.ready && channel.readyState === "open" && channel.bufferedAmount < 65536) {
                    const at = e.rtc__front(id)
                    if (!at) break
                    channel.send(view(at,e.rtc__front_size(id)))
                    e.rtc__sent(id)
                }
            } catch {
                if (peer) end(peer,channelError)
                else e.rtc__end(id,connectionError)
            }
        }
    }
    function close() {
        if (closed) return
        closed = true
        for (let i=0; i<slots.length; i++) {
            const id = e.rtc__active(BigInt(i))
            if (id) e.rtc__end(id,0n)
            if (slots[i]) dispose(slots[i])
        }
        e.rtc__attach(0n)
    }
    e.rtc__attach(1n)
    return {available:true,pump,close}
}
