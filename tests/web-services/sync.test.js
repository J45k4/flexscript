import { expect, test } from "bun:test"
import { defineSync, OFFLINE, OPTIMISTIC } from "../../libs/monolith/sync.js"
import * as policy from "../../libs/monolith/sync-decisions.js"

const mode = OFFLINE | OPTIMISTIC
const model = defineSync({
    resources: {
        books: { path: "/books", mode },
        notes: { path: "/notes", references: { "body.book_id": "books" }, mode },
        drafts: { path: "/drafts", mode: OPTIMISTIC },
        audit: { path: "/audit", methods: ["POST"], mode: OFFLINE },
    },
    prepare(snapshot, op, rule) {
        const base = snapshot[rule.name].find(row => row.id === rule.id)
        op.base_operation_id = base?.pending ?? null
    },
    apply(snapshot, op, result, rule) {
        const key = rule.id ?? op.local_id
        const rows = snapshot[rule.name]
        const row = result ?? { ...rows.find(row => row.id === key), ...op.body, id: key, pending: op.id }
        snapshot[rule.name] = [...rows.filter(row => row.id !== key), row]
    },
})
const initial = () => model.newState({ account: "A", user: { id: 5 }, books: [], notes: [], drafts: [], audit: [] })

test("sync is opt-in and admission is independent of optimistic display", () => {
    const state = initial()
    for (const path of ["/book", "/books/", "/books/-0", "/books/01", "/books/1/", "/books/1/stop", "/books/invite", "/books/99999999999999999"]) {
        expect(model.eligible(path, "PATCH")).toBe(false)
    }
    expect(model.eligible("/audit/1", "DELETE")).toBe(false)
    expect(() => model.enqueue(state, "/drafts", "POST", {}, undefined, false)).toThrow()
    expect(() => model.enqueue(state, "/unregistered", "POST", {})).toThrow()
    model.enqueue(state, "/audit", "POST", {}, undefined, false)
    model.enqueue(state, "/drafts", "POST", { text: "preview" })
    expect(model.viewOf(state).audit).toEqual([])
    expect(model.viewOf(state).drafts[0].text).toBe("preview")
    expect(state.snapshot.drafts).toEqual([])
    const { operations: [first] } = model.attempt(state, "session")
    expect(model.acknowledge(state, { id: first.id, status: 200, result: { id: 10 } })).toBe(1)
    expect(model.viewOf(state).audit).toEqual([{ id: 10 }])
})

test("rejection rolls back dependent projections across groups, preserving unrelated work", () => {
    const state = initial()
    const original = structuredClone(state.snapshot)
    const book = model.enqueue(state, "/books", "POST", { title: "Work" })
    const note = model.enqueue(state, "/notes", "POST", { book_id: book.local_id, text: "Draft" })
    model.enqueue(state, "/notes/" + note.local_id, "PATCH", { text: "Revised" })
    const other = model.enqueue(state, "/drafts", "POST", { text: "Independent" })
    expect(model.viewOf(state).notes[0].text).toBe("Revised")
    const first = model.attempt(state, "initial")
    expect(model.acknowledge(state, { id: book.id, status: 409, error: "Conflict" })).toBe(-1)
    expect(state.snapshot).toEqual(original)
    expect(model.viewOf(state).books).toEqual([])
    expect(model.viewOf(state).notes).toEqual([])
    expect(model.viewOf(state).drafts[0].text).toBe("Independent")
    expect(model.nextChange(state).id).toBe(other.id)
    delete state.queue[0].error
    expect(model.attempt(state, "replacement")).toEqual(first)
    expect(model.viewOf(state).notes[0].text).toBe("Revised")
})

test("typed local IDs resolve only before first send and never touch other numeric fields", () => {
    const state = initial()
    const book = model.enqueue(state, "/books", "POST", {})
    const note = model.enqueue(state, "/notes", "POST", { book_id: book.local_id, delta: -1 })
    model.enqueue(state, "/notes/" + note.local_id, "PATCH", { text: "Next" })
    expect(() => model.enqueue(state, "/notes", "POST", { book_id: note.local_id })).toThrow()
    expect(() => model.enqueue(state, "/books/" + note.local_id, "PATCH", {})).toThrow()
    const request = model.attempt(state, "start")
    request.operations[0].id = "external edit"
    expect(model.attempt(state, "later").operations[0].id).toBe(book.id)
    model.acknowledge(state, { id: book.id, status: 200, result: { id: 12 } })
    const payload = model.attempt(state, "next")
    expect(payload.operations[0].body).toEqual({ book_id: 12, delta: -1 })
    expect(model.attempt(structuredClone(state), "different")).toEqual(payload)
    model.acknowledge(state, { id: note.id, status: 200, result: { id: 3, book_id: 12, updated_at: "v2" } })
    const edit = model.attempt(state, "again").operations[0]
    expect(edit.path).toBe("/notes/3")
    expect(edit.base_operation_id).toBeNull()
    expect(edit.expected_updated_at).toBe("v2")
})

test("unattempted, wrong, duplicate, unavailable and stale-account replies never advance the snapshot", () => {
    const state = initial()
    const book = model.enqueue(state, "/books", "POST", { title: "Work" })
    const reply = { id: book.id, status: 200, result: { id: 1 } }
    expect(model.acknowledge(state, reply)).toBe(0)
    const request = model.attempt(state, "first")
    expect(model.acknowledge(state, { ...reply, id: "different" }, book.id)).toBe(0)
    expect(model.acknowledge(state, { ...reply, status: 503 })).toBe(0)
    for (const changed of [{ account: "B" }, { user: { id: 9 } }]) {
        const other = structuredClone(state)
        Object.assign(other.snapshot, changed)
        expect(model.acknowledge(other, reply)).toBe(0)
        expect(model.attempt(other, "wrong account")).toBeUndefined()
    }
    expect(state.snapshot.books).toHaveLength(0)
    expect(model.attempt(state, "second")).toEqual(request)
    expect(model.acknowledge(state, reply)).toBe(1)
    expect(model.acknowledge(state, reply)).toBe(0)
    expect(state.snapshot.books).toHaveLength(1)
    expect(state.queue).toHaveLength(0)
})

test("a secondary revision advances only an unsent edit of that row at its original version", () => {
    const changes = defineSync({
        resources: { books: { path: "/books", mode }, notes: { path: "/notes", mode } },
        apply(snapshot, entry, result) {
            if (!result) return
            snapshot.committed = result.id
            return { revision: result.related }
        },
    })
    const state = changes.newState({ account: "A", user: { id: 5 } })
    const first = changes.enqueue(state, "/books", "POST", {})
    const edit = (path, version, base = null) => {
        changes.enqueue(state, path, "PATCH", {})
        const pending = state.queue.at(-1)
        pending.expected_updated_at = version
        pending.base_operation_id = base
        return pending
    }
    const matched = edit("/books/2", "v1")
    edit("/notes/2", "v1")
    edit("/books/3", "v1")
    edit("/books/2", "older")
    edit("/books/2", "v1", matched.id)
    const sent = edit("/books/2", "v1")
    sent.attempt = { operations: [{ id: sent.id, expected_updated_at: "v1" }] }
    const payload = changes.attempt(state, "session")
    const related = { id: 2, before: "v1", after: "v2" }
    const result = { id: 5, updated_at: "primary", related }
    const reply = { id: first.id, status: 200, result }
    const saved = structuredClone(state)
    for (const invalid of [{ id: 5 }, { id: -2 }, { before: null }, { after: "" }, { after: "v1" }]) {
        expect(changes.acknowledge(state, { ...reply, result: { ...result, related: { ...related, ...invalid } } })).toBe(0)
        expect(state).toEqual(saved)
        expect(changes.attempt(state, "different")).toEqual(payload)
    }
    expect(changes.acknowledge(state, reply)).toBe(1)
    expect(state.snapshot.committed).toBe(5)
    expect(state.queue[0].expected_updated_at).toBe("v2")
    expect(state.queue.slice(1)).toEqual(saved.queue.slice(2))
    expect(changes.acknowledge(state, reply)).toBe(0)
})

test("browser policy agrees with independent flag tables", () => {
    for (let mask = 0; mask < 32; mask++) {
        const [a, b, c, d, e] = [1, 2, 4, 8, 16].map(bit => Boolean(mask & bit))
        for (const m of [-1, 0, 1, 2, 3, 4]) {
            expect(policy.mono_sync_accept(m, a)).toBe(Number(m === 2 || m === 3 || (a && m === 1)))
            expect(policy.mono_sync_visible(m, b, c, d)).toBe(Number((m === 1 || m === 3) && !b && !c && !d))
        }
        expect(policy.mono_sync_ready(a, b, c)).toBe(Number(!a && !b && !c))
        expect(policy.mono_sync_identity(a, b, c, d)).toBe(Number(a && b && c && d))
        expect(policy.mono_sync_attempt(a, b, c)).toBe(!a ? 0 : b ? 2 : Number(c))
        expect(policy.mono_sync_refresh(a, b, c, Number(d))).toBe(Number(a && b && c && !d))
        for (const phase of [-1, 0, 1, 2]) {
            expect(policy.mono_sync_release(phase, a, b)).toBe(Number(phase === 0 || (phase === 1 && a && b)))
        }
        expect(policy.mono_sync_link(a, b, c)).toBe(Number(!a && b && c))
        for (const target of [-1, 0, 1, Number.MAX_SAFE_INTEGER]) {
            const changed = e ? target : 2
            expect(policy.mono_sync_rebase(a, b, c, target, changed, d)).toBe(Number(!a && b && !c && target > 0 && e && d))
        }
        for (const status of [200, 201, 400, 409, 500, 503]) {
            expect(policy.mono_sync_ack(a, b, c, status, d)).toBe(!a || !b || !c || status >= 500 ? 0 : status === 200 && d ? 1 : -1)
        }
        const value = c ? -1 : -2
        const local = d ? -1 : 0
        const actual = e ? Number.MAX_SAFE_INTEGER : 0
        expect(policy.mono_sync_reference(a, b, value, local, actual)).toBe(!a && b && c && d && e ? actual : value)
    }
})
