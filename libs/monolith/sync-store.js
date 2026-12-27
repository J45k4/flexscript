// One store instance per page. The state record keeps the confirmed snapshot,
// pending operations, client ID and temporary ID counter together. Version 1
// also accepts records created before revisions and activation epochs existed.
import { mono_sync_refresh, mono_sync_release } from "./sync-decisions.js"

export function syncTransport(prefix = "/api/offline/", send = globalThis.fetch) {
    return async (path, body) => {
        const response = await send(prefix + path, {
            cache: "no-store", credentials: "same-origin", signal: AbortSignal.timeout(12000),
            ...body && { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) },
        })
        if (response.status === 401) throw new Error("Sign in again to sync this account.")
        if (!response.ok) throw new Error((await response.json()).error || "Could not sync changes.")
        return response.json()
    }
}

/**
 * @typedef {{indexedDB: IDBFactory, navigator: {onLine: boolean, locks?: LockManager},
 *   BroadcastChannel?: typeof BroadcastChannel, document?: Document,
 *   addEventListener?: typeof addEventListener}} SyncPlatform
 */
export function createSyncStore({
    name, model, request = syncTransport(), snapshotPath = () => "snapshot",
    onSynced = () => {}, platform = /** @type {SyncPlatform} */ (globalThis), interval = 30000,
}) {
    if (!name || !model) throw new Error("A sync store needs a name and a model.")
    let opening, scope, busy, loading, channel, timer, events
    let notify = () => {}
    const online = () => platform.navigator.onLine !== false
    const epochKey = ["activation"]
    const database = () => opening ??= new Promise((resolve, reject) => {
        const open = platform.indexedDB.open(name, 1)
        open.onupgradeneeded = () => open.result.createObjectStore("data")
        open.onsuccess = () => resolve(open.result)
        open.onerror = () => reject(open.error)
    })

    // IndexedDB callbacks stay synchronous. In particular no request or
    // notification may escape a read-modify-write until oncomplete fires.
    async function transaction(run, write = false) {
        const db = await database()
        return new Promise((resolve, reject) => {
            const tx = db.transaction("data", write ? "readwrite" : "readonly")
            let result, error
            tx.oncomplete = () => resolve(result)
            tx.onabort = () => reject(error || tx.error || new Error("Device storage unavailable."))
            const store = tx.objectStore("data")
            function read(id, next) {
                const query = store.get(id)
                query.onsuccess = () => {
                    try { result = next(query.result) }
                    catch (e) { error = e; tx.abort() }
                }
            }
            run(store, read)
        })
    }

    // Revive the existing scope for a second tab of the same account. A
    // logout or switch creates a fresh epoch, even on an A -> B -> A switch.
    function activate(account) {
        return transaction((store, read) => read("active", active => {
            const key = account || active
            if (!key || key === "active" || typeof key !== "string") return
            read(epochKey, previous => {
                let epoch = previous
                if (active !== key || !epoch) {
                    epoch = crypto.randomUUID()
                    store.put(key, "active")
                    store.put(epoch, epochKey)
                }
                return { key, epoch }
            })
        }), true)
    }

    function inspect(expected, run, write = false) {
        if (!expected || expected !== scope) return
        return transaction((store, read) => read("active", active => {
            if (active !== expected.key) return
            read(epochKey, epoch => {
                if (epoch !== expected.epoch || scope !== expected) return
                read(active, state => {
                    if (scope !== expected || (state && state.snapshot.account !== active)) return
                    return run(state, store)
                })
            })
        }), write)
    }

    const readState = () => inspect(scope, state => state)
    const activeAccount = () => transaction((store, read) => read("active", active => active))

    function announce(expected, state) {
        if (scope !== expected) return
        channel?.postMessage({ key: expected.key })
        notify(state)
    }

    function persist(store, key, state) {
        state.revision = (state.revision || 0) + 1
        store.put(state, key)
    }

    async function change(expected, mutate, publish = true) {
        const result = await inspect(expected, (state, store) => {
            if (!state) return
            const value = mutate(state)
            persist(store, expected.key, state)
            return { state, value }
        }, true)
        if (!result || expected !== scope) return
        if (publish) announce(expected, result.state)
        return result
    }

    async function loadSnapshot(expected) {
        const before = await inspect(expected, state => ({ state }))
        if (!before || before.state?.queue.length || scope !== expected) return before?.state
        const revision = before.state?.revision ?? 0
        const snapshot = await request(snapshotPath(before.state?.snapshot))
        const saved = await inspect(expected, (state, store) => {
            if (!mono_sync_refresh(scope === expected, snapshot.account === expected.key,
                revision === (state?.revision ?? 0), state?.queue.length ?? 0)) return
            const data = state ?? model.newState(snapshot)
            data.snapshot = snapshot
            data.error = ""
            persist(store, expected.key, data)
            return data
        }, true)
        if (saved && expected === scope) announce(expected, saved)
        return saved
    }

    function refreshSnapshot() {
        if (!scope || !online() || busy) return
        if (!loading) loading = loadSnapshot(scope).finally(() => { loading = null })
        return loading
    }

    async function send(expected) {
        let applied = false
        while (scope === expected && online()) {
            const state = await readState()
            if (!state) break
            const next = model.nextChange(state)
            if (!next) break
            // A successful write can use the last slot of a generation.
            // Discover a session for each new entry, never for a retry.
            const session = next.attempt ? undefined : (await request("sync")).sync_session
            // A simultaneous tab can advance the queue while we wait for the
            // session. Freeze only the entry we actually selected.
            const saved = await change(expected, current => model.attempt(current, session, next.id), false)
            if (!saved) break
            const payload = saved.value
            if (!payload) {
                if (model.nextChange(saved.state)?.id !== next.id) continue
                throw new Error("Missing sync session.")
            }
            if (payload.account !== expected.key || payload.client_id !== saved.state.client || payload.operations[0]?.id !== next.id) {
                throw new Error("This change belongs to a different device or account.")
            }
            const response = await request("sync", payload)
            const answer = response.results?.[0]
            if (answer?.id !== next.id || !Number.isInteger(answer.status)) throw new Error("Could not confirm the saved change.")
            if (answer.status >= 500) throw new Error(answer.error || "Server unavailable.")
            const ack = await change(expected, current => model.acknowledge(current, answer, next.id))
            if (!ack || !ack.value) break
            if (ack.value === 1) applied = true
        }
        if (applied && expected === scope) onSynced()
    }

    function exclusive(expected, task) {
        const locks = platform.navigator.locks
        return locks ? locks.request(name + "-" + expected.key, task) : task()
    }

    async function sync() {
        if (busy || !scope || !online()) return busy
        const expected = scope
        const work = exclusive(expected, () => send(expected))
        busy = work.catch(async error => {
            const message = error.name === "TypeError" ? "Connection lost. Changes are saved here." : error.message
            await change(expected, state => { state.error = message })
        }).finally(() => { busy = null })
        return busy
    }

    async function save(path, method, body) {
        const expected = scope
        const saved = await change(expected, state => model.enqueue(state, path, method, body, undefined, online()))
        if (!saved) throw new Error("Open this account online to refresh the device copy.")
        // Catch a save committed while the previous drain was finishing.
        void sync().then(async () => {
            const state = await readState()
            if (scope === expected && state && !state.error && model.nextChange(state)) await sync()
        })
        return saved.value
    }

    async function retry() {
        await change(scope, state => {
            for (const op of state.queue) delete op.error
            state.error = ""
        })
        await sync()
    }

    async function discard() {
        const expected = scope
        if (!expected) return
        await busy
        await exclusive(expected, () => change(expected, state => { state.queue = []; state.error = "" }))
        if (expected !== scope) return
        await refreshSnapshot()
        onSynced()
    }

    async function deactivate() {
        const expected = scope
        // undefined is a new login page. null is a retired or closed tab.
        const phase = expected === undefined ? 0 : expected === null ? -1 : 1
        scope = null
        if (phase < 0) return
        const released = platform.indexedDB && await transaction((store, read) => read("active", active => {
            read(epochKey, epoch => {
                if (!mono_sync_release(phase, expected?.key === active, expected?.epoch === epoch)) return
                store.delete("active")
                store.delete(epochKey)
                return true
            })
        }), true)
        if (released && platform.BroadcastChannel) {
            const outgoing = channel ?? new platform.BroadcastChannel(name + "-device")
            outgoing.postMessage({ signedOut: true })
            if (!channel) outgoing.close()
        }
        notify(null)
    }

    async function start(account, listener) {
        if (!platform.indexedDB) return
        if (scope || events) throw new Error("Sync store already started.")
        const expected = await activate(account)
        if (!expected) return
        scope = expected
        notify = listener
        if (platform.BroadcastChannel) {
            channel = new platform.BroadcastChannel(name + "-device")
            channel.onmessage = async () => {
                const current = await inspect(expected, state => ({ state }))
                if (expected !== scope) return
                if (!current) { scope = null; notify(null) }
                else if (current.state) notify(current.state)
            }
            channel.postMessage({ key: expected.key })
        }
        const previous = await readState()
        if (previous && expected === scope) notify(previous)
        try { await refreshSnapshot() }
        catch (error) { if (!previous) throw error }
        if (scope !== expected) return
        const resume = () => { if (!platform.document?.hidden) void sync() }
        events = new AbortController()
        const options = { signal: events.signal }
        platform.addEventListener?.("online", resume, options)
        platform.addEventListener?.("pageshow", resume, options)
        platform.document?.addEventListener("visibilitychange", resume, options)
        if (interval > 0) timer = setInterval(resume, interval)
        await sync()
    }

    function close() {
        scope = null
        events?.abort()
        channel?.close()
        clearInterval(timer)
        opening?.then(db => db.close(), () => {})
    }

    return { start, close, activeAccount, readState, refreshSnapshot, save, sync, retry, discard, deactivate }
}
