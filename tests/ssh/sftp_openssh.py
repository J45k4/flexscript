"""Exercise the native transfer API with disposable OpenSSH internal-sftp."""
import os
from pathlib import Path
import random
import stat
import subprocess
import sys
import tempfile

from fixture import temporary_peer

ROOT = Path(__file__).resolve().parents[2]


def contents(root):
    result = {}
    for item in root.rglob("*"):
        assert not item.is_symlink()
        result[item.relative_to(root)] = None if item.is_dir() else item.read_bytes()
    return result


def exercise(client, f):
    def transfer(op, local, remote, recursive=0, resume=0, depth=16, expected=0):
        args = [client, str(f.port), f.known, f.user, f.client, op, local, remote,
                str(recursive), str(resume), str(depth)]
        result = subprocess.run(args, stdin=subprocess.DEVNULL, capture_output=True,
                                env={"PATH": ""}, cwd=f.dir, timeout=60)
        if result.returncode != expected or result.stdout or result.stderr:
            raise AssertionError((op, local, remote, recursive, resume, depth,
                                  result.returncode, expected, result.stdout, result.stderr))
        assert not list(f.dir.rglob(".flex-sftp-*"))

    root = f.dir.resolve()
    data = random.Random(1422).randbytes(2 * 1024 * 1024 + 127)
    source, remote, dest = (root / n for n in ("local input", "remote data", "download"))
    source.write_bytes(data)
    transfer("channels", source, remote)
    transfer("upload", source, remote)
    transfer("download", dest, remote)
    assert source.read_bytes() == remote.read_bytes() == dest.read_bytes() == data
    assert (remote.stat().st_mode | dest.stat().st_mode) & 0o077 == 0
    transfer("upload", source, remote, expected=1)
    transfer("download", dest, remote, expected=1)

    prefix = data[:32768 * 2 + 17]
    remote.write_bytes(prefix)
    dest.write_bytes(prefix)
    original_inode = dest.stat().st_ino
    transfer("upload", source, remote, resume=1, depth=5)
    transfer("download", dest, remote, resume=1, depth=7)
    assert remote.read_bytes() == dest.read_bytes() == data
    assert dest.stat().st_ino == original_inode

    sample = data[:98331]
    source.write_bytes(sample)
    for partial in (sample[:90001] + bytes([sample[90001] ^ 1]), sample + b"too long"):
        remote.write_bytes(partial)
        transfer("upload", source, remote, resume=1, expected=1)
        assert remote.read_bytes() == partial
        remote.write_bytes(sample)
        dest.write_bytes(partial)
        transfer("download", dest, remote, resume=1, expected=1)
        assert dest.read_bytes() == partial
    for partial in (sample, b""):
        remote.write_bytes(partial)
        dest.write_bytes(partial)
        transfer("upload", source, remote, resume=1, depth=1)
        transfer("download", dest, remote, resume=1, depth=1)
        assert remote.read_bytes() == dest.read_bytes() == sample

    tree, copy, back = (root / n for n in ("source tree", "remote tree", "back"))
    deep = tree / "a folder" / "文件"
    (deep / "empty").mkdir(parents=True)
    (deep / "binary").write_bytes(data[:263117])
    (deep / "zero").touch()
    (tree / ".hidden").write_bytes(b"hidden")
    (tree / "-leading dash").write_bytes(b"dash")
    # OpenSSH normally splits a directory after one hundred entries.
    for i in range(105):
        (tree / f"part-{i:03d}").write_bytes(bytes([i]))
    transfer("upload", tree, copy, expected=1)
    assert not copy.exists()
    transfer("upload", tree, copy, recursive=1)
    transfer("download", back, copy, expected=1)
    assert not back.exists()
    transfer("download", back, copy, recursive=1)
    assert contents(tree) == contents(copy) == contents(back)
    for node in (copy, back):
        for p in (node, *node.rglob("*")):
            assert p.stat().st_mode & 0o077 == 0
        (node / "part-077").unlink()
        (node / "a folder" / "文件" / "binary").write_bytes(data[:63331])
        (node / "unrelated").write_bytes(b"keep")
    transfer("upload", tree, copy, recursive=1, resume=1)
    transfer("download", back, copy, recursive=1, resume=1)
    assert contents(copy) == contents(back) == {**contents(tree), Path("unrelated"): b"keep"}

    # Neither a source nor a destination may escape by way of a parent
    # symlink, dangling link, FIFO, or symlink *inside* the copied tree.
    outside = root / "outside"
    outside.mkdir()
    target = outside / "target"
    target.write_bytes(sample[:101])
    link = root / "link"
    link.symlink_to(target)
    dangling = root / "dangling"
    dangling.symlink_to(outside / "missing")
    parent = root / "via-link"
    parent.symlink_to(outside, target_is_directory=True)
    fifo = root / "fifo"
    os.mkfifo(fifo)
    assert stat.S_ISFIFO(fifo.lstat().st_mode)
    for suspect in (link, dangling, fifo, parent / "target"):
        absent = root / "must not create"
        transfer("upload", suspect, absent, recursive=1, expected=1)
        transfer("download", absent, suspect, recursive=1, expected=1)
        transfer("upload", source, suspect, recursive=1, resume=1, expected=1)
        transfer("download", suspect, source, recursive=1, resume=1, expected=1)
        assert not absent.exists() and not (outside / "missing").exists()
        assert target.read_bytes() == sample[:101]

    malicious, clean = (root / n for n in ("unsafe tree", "clean tree"))
    malicious.mkdir()
    clean.mkdir()
    (malicious / "child").symlink_to(target)
    (clean / "child").write_bytes(sample)
    for op in ("upload", "download"):
        transfer(op, malicious, clean, recursive=1, resume=1, expected=1)
        transfer(op, clean, malicious, recursive=1, resume=1, expected=1)
        assert (malicious / "child").is_symlink() and (clean / "child").read_bytes() == sample
        assert target.read_bytes() == sample[:101]
    hardlink = root / "hardlink"
    os.link(target, hardlink)
    transfer("download", hardlink, source, resume=1, expected=1)
    assert target.read_bytes() == sample[:101]

    huge = root / "huge"
    with huge.open("wb") as stream:
        stream.truncate((1 << 30) + 1)
    transfer("upload", huge, absent, expected=1)
    transfer("download", absent, huge, expected=1)
    assert not absent.exists()
    nested = root / "too deep"
    (nested / ("d/" * 32)).mkdir(parents=True)
    transfer("upload", nested, root / "too deep upload", recursive=1, expected=1)
    transfer("download", root / "too deep download", nested, recursive=1, expected=1)


def check_openssh(compiler, pipeline, tmp):
    if not __debug__:
        raise RuntimeError("Run with assertions enabled")
    client = tmp / f"peer-{pipeline}"
    subprocess.run([compiler, "--native-pipeline", pipeline, ROOT / "tests/ssh/sftp-peer.flex", "-o", client],
                   env={**os.environ, "FLEXSCRIPT_LIB": str(ROOT / "libs")}, check=True)
    with temporary_peer() as f, f.server(limit="256K"):
        exercise(client, f)
    print(f"Passed SFTP pipelines, verified resumes, trees and channel selection with OpenSSH ({pipeline})",
          flush=True)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="sftp-peer-") as directory:
        for engine in ("ir", "direct"):
            check_openssh(sys.argv[1], engine, Path(directory))
