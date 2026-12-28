"""Offline OpenSSH security-key file checks. No token, agent or network."""

import base64
import os
from pathlib import Path
import resource
import signal
import stat
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[2]
ED = b"sk-ssh-ed25519@openssh.com"
EC = b"sk-ecdsa-sha2-nistp256@openssh.com"
POINTS = {
    ED: bytes.fromhex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a"),
    EC: bytes.fromhex("046b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296"
                      "4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5"),
}
BEGIN = b"-----BEGIN OPENSSH PRIVATE KEY-----"
END = b"-----END OPENSSH PRIVATE KEY-----"


def word(n):
    return n.to_bytes(4, "big")


def field(data):
    return word(len(data)) + data


def public(kind, rp=b"ssh:", point=None, curve=b"nistp256"):
    return (field(kind) + (field(curve) if kind == EC else b"")
            + field(POINTS[kind] if point is None else point) + field(rp))


def line(kind, blob):
    return kind + b" " + base64.b64encode(blob) + b"\n"


def record(blob, key_id=b"x", flags=1, comment=b"", *, inner=None, reserved=b"",
           check=b"ABCD", count=1, extra_pad=0):
    preamble = b"openssh-key-v1\0" + field(b"none") * 2 + field(b"") + word(count)
    private = (check * 2 + (blob if inner is None else inner) + bytes([flags])
               + field(key_id) + field(reserved) + field(comment))
    private += bytes(range(1, 1 + (-len(private) % 8) + extra_pad))
    return preamble + field(blob) + field(private)


def armor(data, eol=b"\n"):
    text = base64.b64encode(data)
    return eol.join([BEGIN, *(text[i:i + 70] for i in range(0, len(text), 70)), END, b""])


def put(path, data):
    path.write_bytes(data)
    path.chmod(0o600)
    return path


def check(peer, src, expected=b"", *, password=b"", target=None, **options):
    args = [peer, src]
    if target is not None:
        args.append(target)
    got = subprocess.run(args, input=password, cwd=peer.parent, env={"PATH": ""},
                         stdout=subprocess.PIPE, timeout=15, check=True, **options).stdout
    if got != expected:
        raise AssertionError(f"{peer.name}: {src} -> {target}: got {len(got)}, expected {len(expected)}")


def check_saved(path, blob, key_id, flags):
    st = path.stat(follow_symlinks=False)
    if (st.st_mode != stat.S_IFREG | 0o600 or st.st_uid != os.geteuid() or st.st_nlink != 1):
        raise AssertionError("wrong identity file type, mode, owner or link count")
    text = path.read_bytes()
    raw = base64.b64decode(b"".join(text.splitlines()[1:-1]), validate=True)
    p = 47 + len(blob)
    expected = armor(record(blob, key_id, flags, check=raw[p:p + 4]))
    if text != expected:
        raise AssertionError("wrong OpenSSH checks, public data, flags, ID, armor or padding")


def keygen(tmp, *args):
    env = {"HOME": str(tmp), "PATH": os.defpath, "LC_ALL": "C", "SSH_ASKPASS_REQUIRE": "never"}
    return subprocess.run(["ssh-keygen", "-q", *args], env=env, cwd=tmp, stdin=subprocess.DEVNULL,
                          stdout=subprocess.PIPE, check=True, timeout=15).stdout


def interop(peer, tmp, kind):
    # Cycle through every encrypted padding length, a minimum-length file,
    # a maximum-size credential, binary IDs, UTF-8 RP IDs, and both UV states.
    cases = [(b"ssh:", b"x", 1), (b"ssh:" + b"A" * 251, bytes(range(256)) * 4, 37),
             ("ssh:työ".encode(), b"\0ABC\xff", 33), (b"ssh:fixture", b"v" * 32, 5)]
    for i, (rp, key_id, flags) in enumerate(cases):
        blob = public(kind, rp)
        expected = line(kind, blob)
        src = put(tmp / "identity", armor(record(blob, key_id, flags, b"original"), b"\r\n"))
        dst = tmp / f"saved-{kind.decode()}-{i}"
        check(peer, src, expected, target=dst, umask=0o777)
        check_saved(dst, blob, key_id, flags)
        if keygen(tmp, "-y", "-P", "", "-f", dst) != expected:
            raise AssertionError("OpenSSH did not reproduce the exact authorized_keys line")
        # ssh-keygen rewraps a handle without contacting its authenticator.
        keygen(tmp, "-p", "-a", "1", "-Z", "aes256-ctr", "-P", "", "-N", "fixture", "-f", dst)
        check(peer, dst)
        check(peer, dst, password=b"wrong")
        check(peer, dst, password=b"fixture\0")
        copy = dst.with_name(dst.name + ".plain")
        check(peer, dst, expected, password=b"fixture", target=copy)
        check_saved(copy, blob, key_id, flags)
        check(peer, copy, expected)
    blob = public(kind)
    for n in range(16):
        path = put(tmp / "padding", armor(record(blob, comment=b"z" * n)))
        keygen(tmp, "-p", "-a", "1", "-Z", "aes256-ctr", "-P", "", "-N", "fixture", "-f", path)
        check(peer, path, line(kind, blob), password=b"fixture")
    path = put(tmp / "cipher", armor(record(blob)))
    keygen(tmp, "-p", "-a", "1", "-Z", "aes128-ctr", "-P", "", "-N", "fixture", "-f", path)
    check(peer, path, password=b"fixture")
    # Use OpenSSH's default bcrypt cost with a passphrase longer than the
    # traditional Blowfish password limit. Changing its last byte must fail.
    password = "test" * 25
    path = put(tmp / "default", armor(record(blob)))
    keygen(tmp, "-p", "-Z", "aes256-ctr", "-P", "", "-N", password, "-f", path)
    check(peer, path, line(kind, blob), password=password.encode())
    check(peer, path, password=password[:-1].encode() + b"x")


def malformed(peer, tmp, kind):
    # Mutations affecting both public copies must still fail validation.
    blob = public(kind)
    point = POINTS[kind]
    bad_blobs = [public(kind, rp) for rp in (b"", b"ssh", b"SSH:", b"web:", b"ssh:\0secret",
                                             b"ssh:\n", b"ssh: ", b"ssh:\x7f", b"ssh:\xff",
                                             b"ssh:" + b"x" * 252)]
    bad_blobs.extend(public(kind, point=p) for p in (bytes(len(point)), point[1:], point + b"x"))
    if kind == EC:
        bad_blobs.extend([public(kind, curve=b"nistp384"), public(kind, point=b"\x02" + point[1:]),
                          public(kind, point=b"\x04" + bytes(64))])
    else:
        bad_blobs.append(public(kind, point=b"\x01" + bytes(31)))
    bad_blobs.extend([blob + field(b""), blob.replace(b"sk-", b"xx-", 1)])
    invalid = [record(b) for b in bad_blobs]
    invalid.extend([record(blob, key_id=b""), record(blob, key_id=bytes(1025)),
                    record(blob, inner=public(kind, b"ssh:other")), record(blob, count=2),
                    record(blob, reserved=b"x"), record(blob, comment=b"a\0b"),
                    record(blob, extra_pad=8), record(blob) + b"\0"])
    path = tmp / "malformed"
    for data in invalid:
        check(peer, put(path, armor(data)))
    for flags in range(256):
        expected = line(kind, blob) if flags in (1, 5, 33, 37) else b""
        check(peer, put(path, armor(record(blob, flags=flags))), expected)
    good = armor(record(blob))
    for text in (good[:-1], good * 2, good + bytes(65537 - len(good)), b"", b" " + good):
        check(peer, put(path, text))


def short_write():
    signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
    resource.setrlimit(resource.RLIMIT_FSIZE, (64, 64))


def file_policy(peer, tmp):
    blob = public(ED)
    expected = line(ED, blob)
    src = put(tmp / "source", armor(record(blob)))
    for mode in (0o400, 0o600, 0o640, 0o604, 0o700, 0o200, 0o1600):
        src.chmod(mode)
        check(peer, src, expected if mode in (0o400, 0o600) else b"")
    src.chmod(0o600)
    link = tmp / "link"
    link.hardlink_to(src)
    check(peer, link)
    check(peer, src)
    link.unlink()
    link.symlink_to(src)
    dangling = tmp / "dangling"
    dangling.symlink_to(tmp / "absent")
    fifo = tmp / "fifo"
    os.mkfifo(fifo, 0o600)
    existing = put(tmp / "existing", b"keep me")
    before = set(tmp.iterdir())
    for path in (tmp, link, dangling, fifo, existing):
        check(peer, path)
        check(peer, src, target=path)
    check(peer, src, target=src)
    check(peer, src, target=tmp / "short", preexec_fn=short_write)
    if (set(tmp.iterdir()) != before or not link.is_symlink() or not dangling.is_symlink()
            or not fifo.is_fifo() or existing.read_bytes() != b"keep me"
            or src.read_bytes() != armor(record(blob))):
        raise AssertionError("failed save changed the destination or left a staged file")
    # Concurrent CREATE must publish exactly one complete file.
    procs = [subprocess.Popen([peer, src, "winner"], cwd=tmp, env={"PATH": ""},
                              stdin=subprocess.DEVNULL, stdout=subprocess.PIPE) for _ in range(8)]
    outputs = [p.communicate(timeout=10)[0] for p in procs]
    if any(p.returncode for p in procs) or outputs.count(expected) != 1 or outputs.count(b"") != 7:
        raise AssertionError("multiple or no winners creating a new identity")
    check_saved(tmp / "winner", blob, b"x", 1)

    # The same valid record is exactly at or just above the armored input
    # limit. Only the number of Base64 line breaks differs.
    body = base64.b64encode(record(blob, comment=b"z" * 48880))
    for width, n in ((32732, 65536), (21824, 65537)):
        text = b"\n".join([BEGIN, *(body[i:i + width] for i in range(0, len(body), width)), END, b""])
        if len(text) != n:
            raise AssertionError("incorrect limit fixture length")
        check(peer, put(tmp / "limit", text), expected if n == 65536 else b"")


def main():
    compiler = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("FLEXSCRIPT", "flexscript")
    for pipeline in ("ir", "direct"):
        with tempfile.TemporaryDirectory(prefix="flex-ssh-sk-", dir="/tmp") as name:
            tmp = Path(name)
            peer = tmp / pipeline
            subprocess.run([compiler, "--native-pipeline", pipeline, ROOT / "libs/ssh/tests/sk-key.flex",
                            "-o", peer], env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")}, check=True)
            for kind in (ED, EC):
                interop(peer, tmp, kind)
                malformed(peer, tmp, kind)
            file_policy(peer, tmp)
            print(f"Passed OpenSSH security-key file interoperability and policy tests ({pipeline})")


if __name__ == "__main__":
    main()
