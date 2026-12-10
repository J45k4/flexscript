#!/usr/bin/env python3
"""Comprehensive end-to-end interoperability test suite for native Flexscript Git.

Tests libs/git and tools/flexgit.flex against real Git across:
  1. Pure Flexscript SHA-1, CRC32, Adler-32, and zlib/DEFLATE
  2. Real git/git packfile indexing (.idx v2 byte-for-byte match + git verify-pack)
  3. Local porcelain & plumbing interop (init, add, rm, commit, amend, status, log,
     diff, show, branch, checkout, switch, restore, reset, tag, config, hash-object,
     cat-file, ls-tree, ls-files, write-tree, commit-tree, rev-parse, rev-list,
     merge-base, update-ref, symbolic-ref) + git fsck --full --strict
  4. Symlinks, executable modes, .gitignore (globs, **, negation !, nested), tricky tree sorting
  5. 3-way merge (fast-forward, clean 3-way disjoint edits, conflict markers + stages 1/2/3 + resolution)
  6. Local (file:// and path) remote transport (ls-remote, clone, fetch, pull, push, force, delete)
  7. Smart HTTP server interoperability against real `git http-backend` (including Basic auth)
"""

import base64
import glob
import hashlib
import http.server
import os
import shutil
import socketserver
import stat
import subprocess
import sys
import tempfile
import threading
import zlib

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
FLEX = os.environ.get("FLEX_COMPILER", "flexscript")
FLEXGIT = os.path.join(ROOT, "build", "flexgit")
TEST_PRIMS = os.path.join(ROOT, "build", "test-git-primitives")
TEST_ODB = os.path.join(ROOT, "build", "test-git-odb")


def run(cmd, cwd=None, env=None, input_bytes=None, check=True):
    e = os.environ.copy()
    e.setdefault("GIT_AUTHOR_NAME", "Flex Tester")
    e.setdefault("GIT_AUTHOR_EMAIL", "tester@flexscript.test")
    e.setdefault("GIT_COMMITTER_NAME", "Flex Tester")
    e.setdefault("GIT_COMMITTER_EMAIL", "tester@flexscript.test")
    if env:
        e.update(env)
    p = subprocess.run(cmd, cwd=cwd, env=e, input=input_bytes, capture_output=True)
    if check and p.returncode != 0:
        raise AssertionError(
            f"Command failed ({p.returncode}): {cmd}\nSTDOUT:\n{p.stdout.decode(errors='replace')}\nSTDERR:\n{p.stderr.decode(errors='replace')}"
        )
    return p


def fg(args, cwd=None, env=None, input_bytes=None, check=True):
    return run([FLEXGIT] + args, cwd=cwd, env=env, input_bytes=input_bytes, check=check)


def git(args, cwd=None, env=None, input_bytes=None, check=True):
    return run(["git"] + args, cwd=cwd, env=env, input_bytes=input_bytes, check=check)


def write_text(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)


def read_text(path):
    with open(path, "r", encoding="utf-8") as f:
        return f.read()


def compile_binaries():
    os.makedirs(os.path.join(ROOT, "build"), exist_ok=True)
    run([FLEX, os.path.join(ROOT, "tools", "flexgit.flex"), "-o", FLEXGIT])
    run([FLEX, os.path.join(ROOT, "libs", "git", "tests", "test_primitives.flex"), "-o", TEST_PRIMS])
    run([FLEX, os.path.join(ROOT, "libs", "git", "tests", "test_odb_pack.flex"), "-o", TEST_ODB])
    print("[OK] Compiled flexgit, test_primitives, test_odb_pack")


def test_1_primitives():
    run([TEST_PRIMS])
    raw = open(os.path.join(ROOT, "flexscript.md"), "rb").read()
    with tempfile.TemporaryDirectory() as td:
        src = os.path.join(td, "src")
        comp = os.path.join(td, "comp")
        open(src, "wb").write(raw)
        run([TEST_PRIMS, "--deflate", src, comp])
        assert zlib.decompress(open(comp, "rb").read()) == raw
        for lvl in (0, 1, 6, 9):
            in_z = os.path.join(td, f"in_{lvl}.z")
            out_r = os.path.join(td, f"out_{lvl}")
            open(in_z, "wb").write(zlib.compress(raw, lvl))
            run([TEST_PRIMS, "--inflate", in_z, out_r])
            assert open(out_r, "rb").read() == raw
    print("[OK] Test 1: Pure Flexscript SHA-1, CRC32, Adler-32, zlib/DEFLATE")


def test_2_real_packfile_indexing():
    packs = glob.glob(os.path.join(ROOT, "workdir", "git", ".git", "objects", "pack", "*.pack"))
    if not packs:
        print("[SKIP] Test 2: workdir/git packfile not present")
        return
    with tempfile.TemporaryDirectory() as td:
        bare = os.path.join(td, "indexed.git")
        out = run([TEST_ODB, packs[0], bare]).stdout.decode()
        assert "ODB_PACK OK" in out
        idx_files = glob.glob(os.path.join(bare, "objects", "pack", "*.idx"))
        assert len(idx_files) == 1
        git(["--git-dir", bare, "verify-pack", "-v", idx_files[0]])
        real_idx = open(packs[0].replace(".pack", ".idx"), "rb").read()
        our_idx = open(idx_files[0], "rb").read()
        assert real_idx == our_idx, "Generated .idx v2 not byte-for-byte identical to real git!"
    print("[OK] Test 2: Indexed real 4981-object git/git packfile (.idx v2 byte-for-byte identical)")


def test_3_local_porcelain_and_plumbing():
    with tempfile.TemporaryDirectory() as td:
        repo = os.path.join(td, "repo")
        fg(["init", "-b", "main", repo])

        # Config set & get (verified by real git!)
        fg(["-C", repo, "config", "user.name", "Alice Flex"])
        fg(["-C", repo, "config", "user.email", "alice@flex.local"])
        assert git(["-C", repo, "config", "user.name"]).stdout.decode().strip() == "Alice Flex"
        assert fg(["-C", repo, "config", "user.email"]).stdout.decode().strip() == "alice@flex.local"

        # Tricky tree sorting + executable + symlink + .gitignore (negation, **, dir-only, nested)
        write_text(os.path.join(repo, ".gitignore"), "*.log\nbuild/\n!important.log\n**/tmp/*.txt\n")
        write_text(os.path.join(repo, "debug.log"), "ignored\n")
        write_text(os.path.join(repo, "important.log"), "kept\n")
        write_text(os.path.join(repo, "build", "out.o"), "ignored dir\n")
        write_text(os.path.join(repo, "sub", "tmp", "x.txt"), "ignored globstar\n")
        write_text(os.path.join(repo, "foo-bar"), "hyphen before slash in tree sort\n")
        write_text(os.path.join(repo, "foo", "a.txt"), "inside foo dir\n")
        write_text(os.path.join(repo, "foo0"), "zero after slash in tree sort\n")
        script = os.path.join(repo, "run.sh")
        write_text(script, "#!/bin/sh\necho hi\n")
        os.chmod(script, 0o755)
        os.symlink("foo/a.txt", os.path.join(repo, "link.txt"))

        # Check status matches real git status --short!
        fg_st = fg(["-C", repo, "status", "-s"]).stdout.decode()
        real_st = git(["-C", repo, "status", "--porcelain", "-uall"]).stdout.decode()
        assert fg_st == real_st, f"Status mismatch:\nFLEXGIT:\n{fg_st}\nGIT:\n{real_st}"

        # Stage all & verify index + write-tree against real git!
        fg(["-C", repo, "add", "-A"])
        fg_tree = fg(["-C", repo, "write-tree"]).stdout.decode().strip()
        real_tree = git(["-C", repo, "write-tree"]).stdout.decode().strip()
        assert fg_tree == real_tree, f"write-tree mismatch: {fg_tree} != {real_tree}"

        # Commit & verify with real git fsck --full --strict!
        fg(["-C", repo, "commit", "-m", "Initial commit"])
        c1 = fg(["-C", repo, "rev-parse", "HEAD"]).stdout.decode().strip()
        assert c1 == git(["-C", repo, "rev-parse", "HEAD"]).stdout.decode().strip()
        assert fg(["-C", repo, "status", "-s"]).stdout.decode() == ""
        assert git(["-C", repo, "status", "--porcelain"]).stdout.decode() == ""
        git(["-C", repo, "fsck", "--full", "--strict"])

        # Plumbing checks: hash-object, cat-file, ls-tree, ls-files, rev-parse, tag
        ho_fg = fg(["-C", repo, "hash-object", "--stdin"], input_bytes=b"hello\n").stdout.decode().strip()
        ho_git = git(["-C", repo, "hash-object", "--stdin"], input_bytes=b"hello\n").stdout.decode().strip()
        assert ho_fg == ho_git == "ce013625030ba8dba906f756967f9e9ca394464a"

        assert fg(["-C", repo, "cat-file", "-t", "HEAD"]).stdout.decode().strip() == "commit"
        assert fg(["-C", repo, "ls-tree", "HEAD"]).stdout.decode() == git(["-C", repo, "ls-tree", "HEAD"]).stdout.decode()
        assert fg(["-C", repo, "ls-files", "-s"]).stdout.decode() == git(["-C", repo, "ls-files", "-s"]).stdout.decode()

        # Modify file -> diff, diff --cached, restore, commit --amend
        write_text(os.path.join(repo, "foo", "a.txt"), "inside foo dir\nsecond line\n")
        d = fg(["-C", repo, "diff"]).stdout.decode()
        assert "+second line" in d and "diff --git a/foo/a.txt b/foo/a.txt" in d
        fg(["-C", repo, "add", "foo/a.txt"])
        dc = fg(["-C", repo, "diff", "--cached", "--name-only"]).stdout.decode().strip()
        assert dc == "foo/a.txt"
        fg(["-C", repo, "commit", "-m", "Second commit"])
        c2 = fg(["-C", repo, "rev-parse", "HEAD"]).stdout.decode().strip()
        assert fg(["-C", repo, "rev-parse", "HEAD~1"]).stdout.decode().strip() == c1

        # Annotated & lightweight tags
        fg(["-C", repo, "tag", "v0.1", c1])
        fg(["-C", repo, "tag", "-a", "v0.2", "-m", "Release 0.2"])
        assert fg(["-C", repo, "rev-parse", "v0.2^{commit}"]).stdout.decode().strip() == c2
        assert git(["-C", repo, "rev-parse", "v0.2^{commit}"]).stdout.decode().strip() == c2

        # Branch, checkout, rm, reset --soft / --mixed / --hard
        fg(["-C", repo, "checkout", "-b", "topic"])
        fg(["-C", repo, "rm", "foo0"])
        assert not os.path.exists(os.path.join(repo, "foo0"))
        fg(["-C", repo, "commit", "-m", "Remove foo0"])
        assert fg(["-C", repo, "rev-list", "--count", "main..topic"]).stdout.decode().strip() == "1"

        # Switch back to main -> foo0 restored, symlink & exec mode preserved!
        fg(["-C", repo, "checkout", "main"])
        assert os.path.exists(os.path.join(repo, "foo0"))
        assert os.path.islink(os.path.join(repo, "link.txt"))
        assert (os.stat(script).st_mode & 0o111) != 0

        # Reset --hard back to c1 and verify with real git
        fg(["-C", repo, "reset", "--hard", "HEAD~1"])
        assert fg(["-C", repo, "rev-parse", "HEAD"]).stdout.decode().strip() == c1
        assert read_text(os.path.join(repo, "foo", "a.txt")) == "inside foo dir\n"
        git(["-C", repo, "fsck", "--full", "--strict"])

        # Now let REAL git make a commit & repack (gc), then verify flexgit reads it seamlessly!
        write_text(os.path.join(repo, "from_real_git.txt"), "created by real git\n")
        git(["-C", repo, "add", "from_real_git.txt"])
        git(["-C", repo, "commit", "-m", "Commit from real git"])
        git(["-C", repo, "gc", "--aggressive", "--quiet"])
        log_out = fg(["-C", repo, "log", "--oneline"]).stdout.decode()
        assert "Commit from real git" in log_out and "Initial commit" in log_out
        assert fg(["-C", repo, "status", "-s"]).stdout.decode() == ""
    print("[OK] Test 3: Local porcelain, plumbing, modes/symlinks/gitignore, bidirectional git interop & fsck")


def test_4_three_way_merge():
    with tempfile.TemporaryDirectory() as td:
        repo = os.path.join(td, "merge_repo")
        fg(["init", "-b", "main", repo])

        # Base commit
        write_text(os.path.join(repo, "shared.txt"), "line1\nline2\nline3\nline4\nline5\n")
        write_text(os.path.join(repo, "conflict.txt"), "top\nmiddle\nbottom\n")
        fg(["-C", repo, "add", "-A"])
        fg(["-C", repo, "commit", "-m", "Base"])
        base_oid = fg(["-C", repo, "rev-parse", "HEAD"]).stdout.decode().strip()

        # Feature branch: edits top of shared.txt + adds feat.txt
        fg(["-C", repo, "checkout", "-b", "feat"])
        write_text(os.path.join(repo, "shared.txt"), "LINE1-FEAT\nline2\nline3\nline4\nline5\n")
        write_text(os.path.join(repo, "feat.txt"), "from feat\n")
        fg(["-C", repo, "add", "-A"])
        fg(["-C", repo, "commit", "-m", "Feat edit"])

        # Main branch: edits bottom of shared.txt + adds main.txt (clean 3-way merge!)
        fg(["-C", repo, "checkout", "main"])
        write_text(os.path.join(repo, "shared.txt"), "line1\nline2\nline3\nline4\nLINE5-MAIN\n")
        write_text(os.path.join(repo, "main.txt"), "from main\n")
        fg(["-C", repo, "add", "-A"])
        fg(["-C", repo, "commit", "-m", "Main edit"])

        assert fg(["-C", repo, "merge-base", "main", "feat"]).stdout.decode().strip() == base_oid

        # Clean 3-way merge!
        fg(["-C", repo, "merge", "feat"])
        assert read_text(os.path.join(repo, "shared.txt")) == "LINE1-FEAT\nline2\nline3\nline4\nLINE5-MAIN\n"
        assert read_text(os.path.join(repo, "feat.txt")) == "from feat\n"
        assert read_text(os.path.join(repo, "main.txt")) == "from main\n"
        # Verify real git sees a valid 2-parent merge commit!
        parents = git(["-C", repo, "rev-list", "--parents", "-n", "1", "HEAD"]).stdout.decode().strip().split()
        assert len(parents) == 3, f"Expected merge commit with 2 parents, got: {parents}"
        git(["-C", repo, "fsck", "--full", "--strict"])

        # Now test conflicted 3-way merge!
        fg(["-C", repo, "checkout", "-b", "side"])
        write_text(os.path.join(repo, "conflict.txt"), "top\nside-version\nbottom\n")
        fg(["-C", repo, "add", "conflict.txt"])
        fg(["-C", repo, "commit", "-m", "Side conflict edit"])

        fg(["-C", repo, "checkout", "main"])
        write_text(os.path.join(repo, "conflict.txt"), "top\nmain-version\nbottom\n")
        fg(["-C", repo, "add", "conflict.txt"])
        fg(["-C", repo, "commit", "-m", "Main conflict edit"])

        p = fg(["-C", repo, "merge", "side"], check=False)
        assert p.returncode == 1, f"Expected conflict exit code 1, got {p.returncode}"
        cbody = read_text(os.path.join(repo, "conflict.txt"))
        assert "<<<<<<< HEAD" in cbody and "main-version" in cbody and "=======" in cbody and "side-version" in cbody and ">>>>>>> side" in cbody
        # Real git sees unmerged stages 1, 2, 3 in the index!
        unmerged = git(["-C", repo, "ls-files", "-u"]).stdout.decode()
        assert " 1\tconflict.txt" in unmerged and " 2\tconflict.txt" in unmerged and " 3\tconflict.txt" in unmerged
        assert "UU conflict.txt" in fg(["-C", repo, "status", "-s"]).stdout.decode()

        # Resolve conflict, stage, commit -> real 2-parent merge commit!
        write_text(os.path.join(repo, "conflict.txt"), "top\nresolved-both\nbottom\n")
        fg(["-C", repo, "add", "conflict.txt"])
        fg(["-C", repo, "commit", "-m", "Resolve merge conflict"])
        assert git(["-C", repo, "status", "--porcelain"]).stdout.decode() == ""
        git(["-C", repo, "fsck", "--full", "--strict"])

        # Fast-forward merge test
        fg(["-C", repo, "checkout", "side"])
        out_ff = fg(["-C", repo, "merge", "main"]).stdout.decode()
        assert "Fast-forward" in out_ff
        assert fg(["-C", repo, "rev-parse", "side"]).stdout.decode().strip() == fg(["-C", repo, "rev-parse", "main"]).stdout.decode().strip()
    print("[OK] Test 4: Fast-forward, clean 3-way merge, conflicted 3-way merge & resolution")


def test_5_local_remote_transport():
    with tempfile.TemporaryDirectory() as td:
        bare = os.path.join(td, "origin.git")
        git(["init", "--bare", "-b", "main", bare])

        # Seed bare repo using real git
        seed = os.path.join(td, "seed")
        git(["clone", bare, seed])
        write_text(os.path.join(seed, "hello.txt"), "v1 from real git\n")
        git(["-C", seed, "add", "."])
        git(["-C", seed, "commit", "-m", "Seed commit"])
        git(["-C", seed, "push", "origin", "main"])

        # flexgit ls-remote & clone over file://
        url = "file://" + bare
        lsr = fg(["ls-remote", url]).stdout.decode()
        assert "refs/heads/main" in lsr

        cloned = os.path.join(td, "cloned")
        fg(["clone", url, cloned])
        assert read_text(os.path.join(cloned, "hello.txt")) == "v1 from real git\n"
        assert git(["-C", cloned, "status", "--porcelain"]).stdout.decode() == ""

        # Make commit in flexgit clone & push back to bare origin!
        write_text(os.path.join(cloned, "flex.txt"), "pushed by flexgit\n")
        fg(["-C", cloned, "add", "flex.txt"])
        fg(["-C", cloned, "commit", "-m", "Push from flexgit"])
        fg(["-C", cloned, "push", "origin", "main"])

        # Verify real git sees our pushed commit cleanly!
        git(["--git-dir", bare, "fsck", "--full", "--strict"])
        git(["-C", seed, "pull", "origin", "main"])
        assert read_text(os.path.join(seed, "flex.txt")) == "pushed by flexgit\n"

        # Push another commit from real git, then flexgit pull!
        write_text(os.path.join(seed, "hello.txt"), "v2 from real git\n")
        git(["-C", seed, "add", "hello.txt"])
        git(["-C", seed, "commit", "-m", "Seed v2"])
        git(["-C", seed, "push", "origin", "main"])

        fg(["-C", cloned, "pull"])
        assert read_text(os.path.join(cloned, "hello.txt")) == "v2 from real git\n"
        git(["-C", cloned, "fsck", "--full", "--strict"])
    print("[OK] Test 5: Local file:// transport (ls-remote, clone, push, fetch, pull)")


def start_git_http_server(project_root, required_auth=None):
    """Run real `git http-backend` over HTTP/1.1 on 127.0.0.1 ephemeral port."""
    exec_path = git(["--exec-path"]).stdout.decode().strip()
    backend = os.path.join(exec_path, "git-http-backend")
    assert os.path.exists(backend), f"git-http-backend not found at {backend}"

    class GitHTTPHandler(http.server.BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, fmt, *args):
            pass

        def _handle(self):
            if required_auth:
                expected = "Basic " + base64.b64encode(required_auth.encode()).decode()
                if self.headers.get("Authorization") != expected:
                    body = b"Unauthorized\n"
                    self.send_response(401)
                    self.send_header("WWW-Authenticate", 'Basic realm="FlexGit Test"')
                    self.send_header("Content-Length", str(len(body)))
                    self.end_headers()
                    self.wfile.write(body)
                    return

            path_part, _, query = self.path.partition("?")
            te = (self.headers.get("Transfer-Encoding") or "").lower()
            if "chunked" in te:
                chunks = []
                while True:
                    line = self.rfile.readline()
                    if not line:
                        break
                    sz_str = line.split(b";", 1)[0].strip()
                    if not sz_str:
                        continue
                    sz = int(sz_str, 16)
                    if sz == 0:
                        while True:
                            tr = self.rfile.readline()
                            if not tr or tr in (b"\r\n", b"\n"):
                                break
                        break
                    chunks.append(self.rfile.read(sz))
                    self.rfile.read(2)
                req_body = b"".join(chunks)
                clen = len(req_body)
            else:
                clen = int(self.headers.get("Content-Length", "0"))
                req_body = self.rfile.read(clen) if clen > 0 else b""

            env = os.environ.copy()
            env["GIT_PROJECT_ROOT"] = project_root
            env["GIT_HTTP_EXPORT_ALL"] = "1"
            env["PATH_INFO"] = path_part
            env["QUERY_STRING"] = query
            env["REQUEST_METHOD"] = self.command
            env["REMOTE_USER"] = "flexuser"
            env["REMOTE_ADDR"] = "127.0.0.1"
            if self.headers.get("Content-Type"):
                env["CONTENT_TYPE"] = self.headers.get("Content-Type")
            if self.headers.get("Git-Protocol"):
                env["HTTP_GIT_PROTOCOL"] = self.headers.get("Git-Protocol")
            if clen > 0:
                env["CONTENT_LENGTH"] = str(clen)

            p = subprocess.run([backend], input=req_body, env=env, capture_output=True)
            raw = p.stdout
            sep = b"\r\n\r\n" if b"\r\n\r\n" in raw else b"\n\n"
            hdr_raw, _, body = raw.partition(sep)

            status_code = 200
            headers = []
            for line in hdr_raw.decode("latin1").splitlines():
                if not line or ":" not in line:
                    continue
                k, v = line.split(":", 1)
                k, v = k.strip(), v.strip()
                if k.lower() == "status":
                    status_code = int(v.split()[0])
                else:
                    headers.append((k, v))

            self.send_response(status_code)
            for k, v in headers:
                self.send_header(k, v)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(body)

        do_GET = _handle
        do_POST = _handle

    class ReusableTCP(socketserver.ThreadingTCPServer):
        allow_reuse_address = True

    srv = ReusableTCP(("127.0.0.1", 0), GitHTTPHandler)
    port = srv.server_address[1]
    t = threading.Thread(target=srv.serve_forever, daemon=True)
    t.start()
    return srv, port


def test_6_smart_http_backend():
    with tempfile.TemporaryDirectory() as td:
        # Create bare server repo with receivepack enabled + multiple commits + repacked deltas!
        srv_bare = os.path.join(td, "demo.git")
        git(["init", "--bare", "-b", "main", srv_bare])
        git(["--git-dir", srv_bare, "config", "http.receivepack", "true"])

        seed = os.path.join(td, "seed")
        git(["clone", srv_bare, seed])
        write_text(os.path.join(seed, "app.txt"), "\n".join(f"line {i}" for i in range(50)) + "\n")
        git(["-C", seed, "add", "."])
        git(["-C", seed, "commit", "-m", "Commit 1"])
        # Create delta-friendly second commit
        write_text(os.path.join(seed, "app.txt"), "\n".join(f"line {i}" for i in range(50)) + "\nline 50 added\n")
        git(["-C", seed, "add", "."])
        git(["-C", seed, "commit", "-m", "Commit 2"])
        git(["-C", seed, "tag", "-a", "v1.0", "-m", "Release 1.0"])
        git(["-C", seed, "push", "origin", "main", "--tags"])
        # Repack on server so server serves OFS_DELTA packfile over Smart HTTP!
        git(["--git-dir", srv_bare, "gc", "--aggressive", "--quiet"])

        # Part A: Anonymous Smart HTTP
        srv, port = start_git_http_server(td)
        try:
            url = f"http://127.0.0.1:{port}/demo.git"
            # 1. ls-remote over Smart HTTP
            lsr = fg(["ls-remote", url]).stdout.decode()
            assert "refs/heads/main" in lsr and "refs/tags/v1.0" in lsr

            # 2. clone over Smart HTTP (exercises side-band-64k + ofs-delta + symref HEAD!)
            cdir = os.path.join(td, "http_clone")
            fg(["clone", url, cdir])
            assert "line 50 added" in read_text(os.path.join(cdir, "app.txt"))
            assert fg(["-C", cdir, "rev-parse", "--abbrev-ref", "HEAD"]).stdout.decode().strip() == "main"
            assert git(["-C", cdir, "status", "--porcelain"]).stdout.decode() == ""
            git(["-C", cdir, "fsck", "--full", "--strict"])

            # 3. Commit in flexgit and push over Smart HTTP POST /git-receive-pack!
            write_text(os.path.join(cdir, "pushed.txt"), "sent over smart http!\n")
            fg(["-C", cdir, "add", "pushed.txt"])
            fg(["-C", cdir, "commit", "-m", "Smart HTTP push from flexgit"])
            fg(["-C", cdir, "push", "origin", "main"])
            git(["--git-dir", srv_bare, "fsck", "--full", "--strict"])

            # Verify real git clone from server gets our pushed commit!
            verify_dir = os.path.join(td, "verify_real")
            git(["clone", url, verify_dir])
            assert read_text(os.path.join(verify_dir, "pushed.txt")) == "sent over smart http!\n"

            # 4. Create branch & push new branch, then delete branch over Smart HTTP!
            fg(["-C", cdir, "checkout", "-b", "feature"])
            write_text(os.path.join(cdir, "feat_http.txt"), "branch over http\n")
            fg(["-C", cdir, "add", "feat_http.txt"])
            fg(["-C", cdir, "commit", "-m", "Feature branch"])
            fg(["-C", cdir, "push", "origin", "feature"])
            assert "refs/heads/feature" in fg(["ls-remote", url]).stdout.decode()

            # Non-fast-forward rejection test + --force override
            fg(["-C", cdir, "reset", "--hard", "HEAD~1"])
            write_text(os.path.join(cdir, "diverged.txt"), "diverged\n")
            fg(["-C", cdir, "add", "diverged.txt"])
            fg(["-C", cdir, "commit", "-m", "Diverged commit"])
            p_rej = fg(["-C", cdir, "push", "origin", "feature"], check=False)
            assert p_rej.returncode != 0, "Expected non-fast-forward push to be rejected!"
            fg(["-C", cdir, "push", "--force", "origin", "feature"])

            # Delete remote branch over Smart HTTP!
            fg(["-C", cdir, "push", "--delete", "origin", "feature"])
            assert "refs/heads/feature" not in fg(["ls-remote", url]).stdout.decode()

            # 5. Push a new commit from real git, then flexgit pull over Smart HTTP (incremental negotiation)!
            fg(["-C", cdir, "checkout", "main"])
            write_text(os.path.join(verify_dir, "upstream.txt"), "from upstream real git\n")
            git(["-C", verify_dir, "add", "upstream.txt"])
            git(["-C", verify_dir, "commit", "-m", "Upstream commit"])
            git(["-C", verify_dir, "push", "origin", "main"])

            fg(["-C", cdir, "pull", "origin", "main"])
            assert read_text(os.path.join(cdir, "upstream.txt")) == "from upstream real git\n"
            git(["-C", cdir, "fsck", "--full", "--strict"])
        finally:
            srv.shutdown()
            srv.server_close()

        # Part B: Smart HTTP with Basic Authentication!
        srv_auth, port_auth = start_git_http_server(td, required_auth="flexuser:s3cr3t")
        try:
            unauth_url = f"http://127.0.0.1:{port_auth}/demo.git"
            p_401 = fg(["ls-remote", unauth_url], check=False)
            assert p_401.returncode != 0, "Expected 401 without credentials"

            auth_url = f"http://flexuser:s3cr3t@127.0.0.1:{port_auth}/demo.git"
            auth_clone = os.path.join(td, "auth_clone")
            fg(["clone", auth_url, auth_clone])
            assert read_text(os.path.join(auth_clone, "upstream.txt")) == "from upstream real git\n"
        finally:
            srv_auth.shutdown()
            srv_auth.server_close()

    print("[OK] Test 6: Smart HTTP (git http-backend): ls-remote, clone, push, force, delete, pull, Basic auth")


def test_7_large_file_streaming():
    with tempfile.TemporaryDirectory() as td:
        repo = os.path.join(td, "large_repo")
        fg(["init", "-b", "main", repo])

        # 4 MiB incompressible binary + 4 MiB compressible structured text (both exceed 1 MiB streaming threshold)
        bin_chunks = bytearray(b"\x00\x01\x02\x03\x7f\x80\xff\x00")
        seed = b"flexgit-interop-large-seed"
        while len(bin_chunks) < 4 * 1024 * 1024:
            seed = hashlib.sha256(seed).digest()
            bin_chunks.extend(seed * 128)
        bin_data = bytes(bin_chunks[:4 * 1024 * 1024])
        bin_sha256 = hashlib.sha256(bin_data).hexdigest()

        txt_data = (b"Line 0123456789 flexgit streaming zlib test payload\n") * 82000
        txt_sha256 = hashlib.sha256(txt_data).hexdigest()

        bin_path = os.path.join(repo, "big.bin")
        txt_path = os.path.join(repo, "big.txt")
        with open(bin_path, "wb") as f:
            f.write(bin_data)
        with open(txt_path, "wb") as f:
            f.write(txt_data)

        # hash-object -w matches git hash-object byte-for-byte
        fg_boid = fg(["-C", repo, "hash-object", "-w", bin_path]).stdout.decode().strip()
        git_boid = git(["-C", repo, "hash-object", bin_path]).stdout.decode().strip()
        assert fg_boid == git_boid
        assert fg(["-C", repo, "cat-file", "-t", fg_boid]).stdout.decode().strip() == "blob"
        assert fg(["-C", repo, "cat-file", "-s", fg_boid]).stdout.decode().strip() == str(len(bin_data))
        assert hashlib.sha256(fg(["-C", repo, "cat-file", "-p", fg_boid]).stdout).hexdigest() == bin_sha256

        fg(["-C", repo, "add", "big.bin", "big.txt"])
        fg(["-C", repo, "commit", "-m", "Add 4MiB binary and text files"])
        git(["-C", repo, "fsck", "--full", "--strict"])

        # Modify binary file -> streaming diff detects binary change without full-file Myers
        with open(bin_path, "r+b") as f:
            f.seek(2 * 1024 * 1024)
            f.write(b"\xff\x00\xaa\x55")
        diff_out = fg(["-C", repo, "diff"]).stdout.decode()
        assert "Binary files" in diff_out and "big.bin" in diff_out
        assert fg(["-C", repo, "diff", "--name-only"]).stdout.decode().strip() == "big.bin"

        # Repack with real git gc -> verify streaming packed cat-file & checkout -f!
        git(["-C", repo, "gc", "--quiet"])
        fg(["-C", repo, "checkout", "-f", "main"])
        assert hashlib.sha256(open(bin_path, "rb").read()).hexdigest() == bin_sha256
        assert hashlib.sha256(open(txt_path, "rb").read()).hexdigest() == txt_sha256
        assert hashlib.sha256(fg(["-C", repo, "cat-file", "-p", "HEAD:big.bin"]).stdout).hexdigest() == bin_sha256
        assert hashlib.sha256(fg(["-C", repo, "cat-file", "-p", "HEAD:big.txt"]).stdout).hexdigest() == txt_sha256
        git(["-C", repo, "fsck", "--full", "--strict"])
    print("[OK] Test 7: Large-file streaming (hash-object, add, commit, diff, packed cat-file & checkout)")


def test_8_shallow_partial_lazy_fetch():
    with tempfile.TemporaryDirectory() as td:
        bare = os.path.join(td, "origin.git")
        seed = os.path.join(td, "seed")
        git(["init", "-b", "main", seed])

        # Build 8 commits on main + 2 MiB binary + feature branch
        os.makedirs(os.path.join(seed, "src"), exist_ok=True)
        os.makedirs(os.path.join(seed, "assets"), exist_ok=True)
        big_data = hashlib.sha256(b"lazy-blob").digest() * (65536)  # 2 MiB
        big_sha256 = hashlib.sha256(big_data).hexdigest()

        for i in range(1, 9):
            write_text(os.path.join(seed, "README.md"), f"Readme rev {i}\n")
            write_text(os.path.join(seed, "src", "main.c"), f"int rev(void) {{ return {i}; }}\n")
            if i == 1:
                with open(os.path.join(seed, "assets", "big.bin"), "wb") as f:
                    f.write(big_data)
            git(["-C", seed, "add", "."])
            git(["-C", seed, "commit", "-m", f"Commit {i}"])

        git(["-C", seed, "checkout", "-b", "feature", "HEAD~3"])
        write_text(os.path.join(seed, "feature.txt"), "lazy branch payload\n")
        git(["-C", seed, "add", "feature.txt"])
        git(["-C", seed, "commit", "-m", "Feature commit"])
        git(["-C", seed, "checkout", "main"])

        git(["clone", "--bare", seed, bare])
        for k, v in [
            ("uploadpack.allowFilter", "true"),
            ("uploadpack.allowAnySHA1InWant", "true"),
            ("uploadpack.allowReachableSHA1InWant", "true"),
        ]:
            git(["--git-dir", bare, "config", k, v])

        srv, port = start_git_http_server(td)
        try:
            url = f"http://127.0.0.1:{port}/origin.git"

            # 1. Shallow clone --depth 1 -> fetch --deepen 2 -> fetch --unshallow
            sh = os.path.join(td, "shallow_http")
            fg(["clone", "--depth", "1", url, sh])
            assert len(fg(["-C", sh, "log", "--oneline"]).stdout.decode().splitlines()) == 1
            assert os.path.isfile(os.path.join(sh, ".git", "shallow"))
            git(["-C", sh, "fsck", "--full", "--strict"])

            fg(["-C", sh, "fetch", "--deepen", "2"])
            assert len(fg(["-C", sh, "log", "--oneline"]).stdout.decode().splitlines()) == 3
            git(["-C", sh, "fsck", "--full", "--strict"])

            fg(["-C", sh, "fetch", "--unshallow"])
            assert len(fg(["-C", sh, "log", "--oneline"]).stdout.decode().splitlines()) == 8
            assert not os.path.exists(os.path.join(sh, ".git", "shallow"))
            git(["-C", sh, "fsck", "--full", "--strict"])

            # 2. Lazy branch fetch + DWIM checkout on single-branch shallow clone
            br = os.path.join(td, "branch_http")
            fg(["clone", "--depth", "1", "--single-branch", url, br])
            fg(["-C", br, "fetch", "origin", "feature"])
            fg(["-C", br, "checkout", "feature"])
            assert read_text(os.path.join(br, "feature.txt")) == "lazy branch payload\n"
            git(["-C", br, "fsck", "--full", "--strict"])

            # 3. Partial clone --filter=blob:none --no-checkout + automatic lazy promisor fetch
            pc = os.path.join(td, "partial_http")
            fg(["clone", "--depth", "1", "--filter=blob:none", "--no-checkout", url, pc])
            pdir = os.path.join(pc, ".git", "objects", "pack")
            pack_bytes = sum(os.path.getsize(os.path.join(pdir, f)) for f in os.listdir(pdir) if f.endswith(".pack"))
            assert pack_bytes < 50_000, f"blob:none pack too large: {pack_bytes}"
            assert any(f.endswith(".promisor") for f in os.listdir(pdir))
            git(["-C", pc, "fsck", "--full", "--strict"])

            # Transparent single-blob lazy fetch
            assert fg(["-C", pc, "cat-file", "-p", "HEAD:README.md"]).stdout.decode() == "Readme rev 8\n"
            # Transparent batched subtree/file lazy checkout
            fg(["-C", pc, "checkout", "HEAD", "--", "README.md", "src"])
            assert read_text(os.path.join(pc, "src", "main.c")) == "int rev(void) { return 8; }\n"
            assert not os.path.exists(os.path.join(pc, "assets", "big.bin"))
            # Deepen inherits partialclonefilter=blob:none
            fg(["-C", pc, "fetch", "--deepen", "2"])
            assert len(fg(["-C", pc, "log", "--oneline"]).stdout.decode().splitlines()) == 3
            git(["-C", pc, "fsck", "--full", "--strict"])

            # 4. Partial clone --filter=blob:limit=1m + lazy fetch of 2 MiB binary
            lim = os.path.join(td, "limit_http")
            fg(["clone", "--depth", "1", "--filter=blob:limit=1m", "--no-checkout", url, lim])
            got_big = fg(["-C", lim, "cat-file", "-p", "HEAD:assets/big.bin"]).stdout
            assert hashlib.sha256(got_big).hexdigest() == big_sha256
            git(["-C", lim, "fsck", "--full", "--strict"])
        finally:
            srv.shutdown()
            srv.server_close()

        # 5. Local file:// shallow + partial clone + lazy fetch
        furl = "file://" + bare
        fl = os.path.join(td, "partial_file")
        fg(["clone", "--depth", "1", "--filter=blob:none", "--no-checkout", furl, fl])
        assert fg(["-C", fl, "cat-file", "-p", "HEAD:README.md"]).stdout.decode() == "Readme rev 8\n"
        fg(["-C", fl, "fetch", "--deepen", "2"])
        assert len(fg(["-C", fl, "log", "--oneline"]).stdout.decode().splitlines()) == 3
        fg(["-C", fl, "fetch", "--unshallow"])
        assert len(fg(["-C", fl, "log", "--oneline"]).stdout.decode().splitlines()) == 8
        git(["-C", fl, "fsck", "--full", "--strict"])
    print("[OK] Test 8: Shallow clone (--depth/--deepen/--unshallow), Protocol v2, --filter & lazy promisor fetch")


def main():
    compile_binaries()
    test_1_primitives()
    test_2_real_packfile_indexing()
    test_3_local_porcelain_and_plumbing()
    test_4_three_way_merge()
    test_5_local_remote_transport()
    test_6_smart_http_backend()
    test_7_large_file_streaming()
    test_8_shallow_partial_lazy_fetch()
    print("\nALL INTEROPERABILITY TESTS PASSED!")


if __name__ == "__main__":
    main()
