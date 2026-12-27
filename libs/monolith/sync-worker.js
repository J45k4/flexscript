// Classic service worker helper. The application specifies a public,
// account-independent shell and the navigations that can use its fallback.
function monoSyncShell({ name, revision, files, fallback, navigate }, worker = self) {
    const prefix = name + "-shell-"
    const cacheName = prefix + revision
    const paths = new Set(files)
    if (!name || !revision || !paths.has(fallback) || typeof navigate !== "function") throw new Error("Invalid offline shell.")
    for (const path of paths) {
        const url = new URL(path, worker.location.origin)
        if (url.origin !== worker.location.origin || url.pathname !== path) throw new Error("Expected a local public asset path.")
    }
    worker.addEventListener("install", event => event.waitUntil((async () => {
        const cache = await worker.caches.open(cacheName)
        await cache.addAll([...paths].map(path => new Request(new URL(path, worker.location.origin), {
            cache: "reload", credentials: "omit", redirect: "error",
        })))
        await worker.skipWaiting()
    })()))
    worker.addEventListener("activate", event => event.waitUntil((async () => {
        for (const key of await worker.caches.keys()) {
            if (key.startsWith(prefix) && key !== cacheName) await worker.caches.delete(key)
        }
        await worker.clients.claim()
    })()))
    worker.addEventListener("fetch", event => {
        const { request } = event
        const url = new URL(request.url)
        if (request.method !== "GET" || url.origin !== worker.location.origin) return
        const shell = !url.search && paths.has(url.pathname)
        if (!shell && (request.mode !== "navigate" || !navigate(url))) return
        event.respondWith((async () => {
            const cache = await worker.caches.open(cacheName)
            if (shell) return await cache.match(url.pathname) || worker.fetch(request)
            try { return await worker.fetch(request) }
            catch { return await cache.match(fallback) || Response.error() }
        })())
    })
}
