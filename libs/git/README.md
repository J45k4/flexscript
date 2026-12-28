# Native Flexscript Git library (`libs/git`) and `flexgit` CLI

`import "git";` (or `import "libs/git.flex";` from the repository root) provides
a native Linux x86-64 Git implementation written in ordinary Flexscript, along
with the standalone CLI at [`tools/flexgit.flex`](../../tools/flexgit.flex).

All local repository algorithms — **SHA-1**, **CRC32**, **Adler-32**, **RFC 1950/1951
zlib/DEFLATE** (inflate + LZ77/Huffman deflate), **loose objects**, **packfile v2 &
`.idx` v1/v2** (reading, `OFS_DELTA`/`REF_DELTA` resolution, thin-pack fixing,
indexing, and packing), **dircache index v2/v3/v4**, **`.gitignore` globbing**,
**Myers O(ND) diff**, **commit-graph traversal**, **merge-base**, and **3-way
merge** — are implemented in pure Flexscript with zero C crypto or zlib dependencies.
Smart HTTP/HTTPS remote transport uses [`libs/http`](../http/README.md) (OpenSSL 3
TLS verification via `lib/tls.flex` and system DNS via `lib/net.flex`).
[Git over SSH](ssh.md) uses the [native SSH client](../ssh/README.md)
and the same pack reader and writer as the other transports.

## Building the CLI

```sh
flexscript tools/flexgit.flex -o build/flexgit
./build/flexgit --help
```

For SSH and local repositories only, build
[`tools/flexgit-ssh.flex`](../../tools/flexgit-ssh.flex) with a current
compiler. The [static profile](ssh.md#choose-a-build) removes the dynamic
loader and shared library dependencies.

## Supported CLI commands

Global options: `-C <path>`, `--version`, `--help`.

- **Porcelain**: `init`, `clone`, `status`, `add`, `rm`, `restore`, `commit`,
  `log`, `diff`, `show`, `branch`, `checkout`, `switch`, `reset`, `merge`, `tag`,
  `config`, `remote`, `ls-remote`, `fetch`, `pull`, `push`.
- **Plumbing**: `hash-object`, `cat-file`, `ls-tree`, `ls-files`, `write-tree`,
  `commit-tree`, `rev-parse`, `rev-list`, `merge-base`, `index-pack`,
  `update-ref`, `symbolic-ref`.

## Git over SSH

Provision the server key in `~/.ssh/known_hosts` independently and configure
a private key or an explicit local agent. Both URL forms work with named
remotes and the existing Git library calls.

```sh
build/flexgit ls-remote ssh://git@example.org:2222/srv/project.git
build/flexgit clone git@example.org:team/project.git
build/flexgit -C project fetch origin
build/flexgit -C project pull origin main
build/flexgit -C project push origin HEAD:main
```

See the [SSH guide](ssh.md) for aliases, identities, jump hosts, status
checks, protocol limits and the disposable interoperability tests.

## Module architecture

| Module | Purpose |
| --- | --- |
| `core.flex` | Slab arena allocator, mmap dynamic buffers/vectors, string/path helpers, Linux x86-64 syscall I/O |
| `native_x86.flex` | CPUID-gated private x86-64/SSSE3 kernels (SHA-1, slice-by-8 CRC32, SIMD Adler-32, full DEFLATE inflate/LZ77 deflate, Myers diff, untracked walker, and Linux `clone` thread workers) with portable fallbacks |
| `hash.flex` | Pure Flexscript SHA-1 (streaming + one-shot), CRC32, Adler-32, 20-byte OID helpers |
| `zlib.flex` | Pure Flexscript RFC 1950/1951 inflate (stored/fixed/dynamic Huffman) and LZ77+Huffman deflate |
| `config.flex` | Git INI config parser and atomic writer (`.git/config`, `~/.gitconfig`) |
| `refs.flex` | Repository discovery, `init`, loose + `packed-refs`, symbolic refs, reflog, identity |
| `pack.flex` | Packfile v2 & `.idx` v1/v2 mmap reader, delta applier, `index-pack` (with thin-pack fix), pack builder |
| `odb.flex` | Unified loose+pack ODB, short-SHA expansion, tree/commit/tag codecs, `rev-parse` |
| `index.flex` | Git index v2/v3/v4 reader, v2 atomic writer (`index.lock`), `write-tree`, `read-tree` |
| `ignore.flex` | `.gitignore` and `.git/info/exclude` glob matcher (`*`, `?`, `[...]`, `**`, `!`, `/`) |
| `worktree.flex` | Working tree scanner, `add`, `rm`, `status`, `checkout`/`switch`, `restore`, `reset` |
| `diff.flex` | Myers O(ND) diff, unified patch, `--stat`, `--name-only`, worktree/index/tree diffs |
| `merge.flex` | OID hash sets, `rev-list`/log walker, object reachability, `merge-base`, 3-way line & tree merge |
| `pktline.flex` | Git wire pkt-line framing, capability/symref parsing, sideband-64k demuxing |
| `ssh*.flex` | Git URL parsing, strict SSH login, exec framing, negotiation and streaming pack transfer |
| `remote.flex` | Fetch, clone, pull and push over SSH, Smart HTTP(S) and local (`file://`) remotes |

## Verification

```sh
python3 libs/git/tests/test_interop.py
```

Verifies primitives, packfile `.idx` v2 byte-for-byte identity against real `git`,
full local porcelain/plumbing interoperability with `git fsck --full --strict`,
3-way clean and conflicted merges, local remotes, and Smart HTTP(S) `ls-remote`,
`clone`, `fetch`, `pull`, `push` (including Basic auth, non-fast-forward rejection,
`--force`, and `--delete`) against real `git http-backend`.
The [SSH source checks](proofs/README.md) cover protocol and command
encoding decisions separately.
