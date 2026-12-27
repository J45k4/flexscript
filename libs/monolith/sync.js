// The verified decisions use flags and safe integers in both runtimes.
// Application callbacks are synchronous and receive a separate projection.
import {
    mono_sync_accept, mono_sync_visible, mono_sync_ready, mono_sync_identity, mono_sync_attempt,
    mono_sync_ack, mono_sync_reference, mono_sync_link, mono_sync_rebase,
} from "./sync-decisions.js"

export const OPTIMISTIC = 1
export const OFFLINE = 2

// Resources opt in by path. Collections use POST, individual records use
// PATCH or DELETE, and extra actions must be explicitly named. Local IDs
// are unique across resources in a client. Reference fields are typed.
export function defineSync({ resources, prepare, apply, userId = snapshot => snapshot.user.id }) {
    const paths = new Map()
    for (const [name, rule] of Object.entries(resources)) {
        const { path, mode, group = name, methods = ["POST", "PATCH", "DELETE"], create = [], member = [], references = {} } = rule
        if (!/^\/[\w-]+(?:\/[\w-]+)*$/.test(path) || paths.has(path) || !name || !group ||
            !Number.isInteger(mode) || !mono_sync_accept(mode, true)) throw new Error("Invalid sync resource.")
        for (const [field, resource] of Object.entries(references)) {
            if (!/^(body\.)?[a-zA-Z_]\w*$/.test(field) || !Object.hasOwn(resources, resource)) throw new Error("Invalid sync reference.")
        }
        paths.set(path, { name, path, mode, group, methods, create, member, references })
    }
    function match(path, method) {
        if (typeof path !== "string") return
        const parts = path.split("/")
        let action = ""
        let id = null
        let rule = paths.get(path)
        if (!rule) {
            if (!/^-?\d+$/.test(parts.at(-1))) action = parts.pop()
            if (/^-?\d+$/.test(parts.at(-1))) {
                const text = parts.pop()
                id = Number(text)
                if (!Number.isSafeInteger(id) || !id || id < -2147483647 || String(id) !== text) return
            }
            rule = paths.get(parts.join("/"))
            if (!rule || (!action && !id) || path.endsWith("/")) return
        }
        if (!rule.methods.includes(method)) return
        if (action) {
            if (method !== "POST" || !(id ? rule.member : rule.create).includes(action)) return
        } else if (id ? method !== "PATCH" && method !== "DELETE" : method !== "POST") return
        return { ...rule, id, action }
    }
    const eligible = (path, method) => Boolean(match(path, method))
    const newState = snapshot => ({ snapshot: structuredClone(snapshot), client: crypto.randomUUID(), queue: [], next: -1, error: "" })

    function references(entry, rule, visit) {
        for (const [field, resource] of Object.entries(rule.references)) {
            const nested = field.startsWith("body.")
            const parent = nested ? entry.body : entry
            const key = nested ? field.slice(5) : field
            if (Object.hasOwn(parent, key)) visit(parent, key, resource)
        }
    }

    // A group can depend on a creation from a different group. Keep only
    // references to projections actually applied in this pass. A missing
    // parent suppresses the entire dependent chain, without dropping it.
    function unresolved(entry, rule, local, versions) {
        const missing = (id, name) => id < 0 && local?.get(id) !== name
        if (missing(rule.id, rule.name)) return true
        if (entry.base_operation_id && versions?.get(entry.base_operation_id) !== rule.name) return true
        let absent = false
        references(entry, rule, (parent, key, type) => { if (missing(parent[key], type)) absent = true })
        return absent
    }

    function viewOf(state) {
        const snapshot = structuredClone(state.snapshot)
        const blocked = new Set()
        const local = new Map()
        const versions = new Map()
        for (const entry of state.queue) {
            const rule = match(entry.path, entry.method)
            if (!rule) continue
            const missing = unresolved(entry, rule, local, versions)
            if (mono_sync_visible(rule.mode, blocked.has(rule.group), Boolean(entry.error), missing)) {
                apply(snapshot, structuredClone(entry), null, rule)
                if (entry.local_id) local.set(entry.local_id, rule.name)
                versions.set(entry.id, rule.name)
            }
            if (entry.error || missing) blocked.add(rule.group)
        }
        return snapshot
    }

    function enqueue(state, path, method, input, now = new Date().toISOString(), online = true) {
        const rule = match(path, method)
        if (!rule || !mono_sync_accept(rule.mode, online)) throw new Error("This change needs a connection.")
        if (state.queue.length >= 10000 || (!rule.id && state.next < -2147483647)) throw new Error("Sync your saved changes before adding more.")
        const entry = {
            id: crypto.randomUUID(), path, method, body: structuredClone(input), time: now,
            local_id: rule.id ? null : state.next,
        }
        prepare?.(viewOf(state), entry, rule)
        // Only earlier creations of the declared resource can provide a local ID.
        function check(value, name) {
            if (value == null || value >= 0) return
            if (!state.queue.some(op => op.local_id === value && match(op.path, op.method)?.name === name)) {
                throw new Error("Unresolved local record.")
            }
        }
        check(rule.id, rule.name)
        references(entry, rule, (parent, key, name) => check(parent[key], name))
        if (entry.base_operation_id && !state.queue.some(op => op.id === entry.base_operation_id && match(op.path, op.method)?.name === rule.name)) {
            throw new Error("Unresolved prior version.")
        }
        if (new TextEncoder().encode(JSON.stringify(entry)).length > 180000) throw new Error("This change is too large to save offline.")
        if (!rule.id) state.next--
        state.queue.push(entry)
        return structuredClone(entry)
    }

    function nextChange(state) {
        const blocked = new Set()
        for (const entry of state.queue) {
            const rule = match(entry.path, entry.method)
            if (!rule) continue
            const waiting = !entry.attempt && unresolved(entry, rule)
            if (mono_sync_ready(blocked.has(rule.group), Boolean(entry.error), waiting)) return entry
            blocked.add(rule.group)
        }
    }

    function belongs(state, entry) {
        const request = entry.attempt
        return mono_sync_identity(request.account === state.snapshot.account, request.client_id === state.client,
            request.user_id === userId(state.snapshot), request.operations?.length === 1 && request.operations[0]?.id === entry.id)
    }

    // Persist the returned envelope in the same transaction as the queue
    // change before any network I/O. A retry never uses a fresh session.
    function attempt(state, session, expectedId) {
        const entry = nextChange(state)
        if (!entry || (expectedId && expectedId !== entry.id)) return
        const active = !entry.attempt || belongs(state, entry)
        const action = mono_sync_attempt(active, Boolean(entry.attempt), Boolean(session))
        if (!action) return
        if (action === 1) {
            const { time, error, title, ...payload } = entry
            entry.attempt = {
                account: state.snapshot.account, user_id: userId(state.snapshot), client_id: state.client,
                sync_session: session, operations: [structuredClone(payload)],
            }
        }
        return structuredClone(entry.attempt)
    }

    function rewrite(later, entry, source, row, revision) {
        const rule = match(later.path, later.method)
        if (!rule) return
        const attempted = Boolean(later.attempt)
        const same = rule.name === source.name
        if (entry.local_id) {
            const actual = mono_sync_reference(attempted, same, rule.id, entry.local_id, row.id)
            if (actual !== rule.id) later.path = rule.path + "/" + actual + (rule.action ? "/" + rule.action : "")
            references(later, rule, (parent, key, type) => {
                parent[key] = mono_sync_reference(attempted, type === source.name, parent[key], entry.local_id, row.id)
            })
        }
        if (mono_sync_link(attempted, same, later.base_operation_id === entry.id)) {
            later.base_operation_id = null
            later.expected_updated_at = row.updated_at ?? null
        } else if (revision && mono_sync_rebase(attempted, same, Boolean(later.base_operation_id),
            rule.id ?? 0, revision.id, later.expected_updated_at === revision.before)) {
            later.expected_updated_at = revision.after
        }
    }

    function acknowledge(state, answer, expectedId = answer?.id) {
        const entry = state.queue.find(row => row.id === expectedId)
        if (!entry || !Number.isInteger(answer?.status)) return 0
        const rule = match(entry.path, entry.method)
        const request = entry.attempt
        const active = request && belongs(state, entry)
        const same = answer.id === entry.id
        const row = answer.result
        const valid = rule && Number.isSafeInteger(row?.id) && row.id > 0 && (!rule.id || row.id === rule.id)
        const action = mono_sync_ack(Boolean(active), Boolean(request), same, answer.status, Boolean(valid))
        if (action === -1) entry.error = answer.error || "Review this change before retrying."
        if (action !== 1) return action
        const snapshot = structuredClone(state.snapshot)
        // The application can confirm a second revision of the same type.
        // Keep this together with snapshot publication and queue rewriting.
        const revision = apply(snapshot, structuredClone(entry), structuredClone(row), rule)?.revision
        if (revision && (!Number.isSafeInteger(revision.id) || revision.id <= 0 || revision.id === row.id ||
            typeof revision.before !== "string" || !revision.before || typeof revision.after !== "string" ||
            !revision.after || revision.before === revision.after)) return 0
        const remaining = state.queue.filter(item => item !== entry)
        for (const later of remaining) rewrite(later, entry, rule, row, revision)
        state.snapshot = snapshot
        state.queue = remaining
        state.error = ""
        return action
    }

    return { eligible, newState, viewOf, enqueue, nextChange, attempt, acknowledge }
}
