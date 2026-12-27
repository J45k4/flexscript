#!/usr/bin/env python3
"""Compare whole-program Linux C++ output against the native IR backend."""

import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "tests" / "linux-cxx"
COMPILER = Path(os.environ.get("FLEX_COMPILER", ROOT / "build/flex")).resolve()
CXX = os.environ.get("CXX", "clang++")
FLAGS = ["-std=c++17", "-O3", "-fno-fast-math", "-ffp-contract=off",
         "-fno-math-errno", "-Werror=return-type"]


def run(cmd, **kwargs):
    return subprocess.run(cmd, check=True, timeout=90, cwd=ROOT, **kwargs)


def main():
    os.environ.setdefault("FLEXSCRIPT_LIB", str(ROOT / "libs"))
    with tempfile.TemporaryDirectory(prefix="flex-linux-cxx-") as directory:
        work = Path(directory)
        cpp, exe, native = (work / f for f in ("app.cpp", "app", "native"))
        callback = ROOT / "tests/tooling/native-callback.flex"
        library = work / "callback.so"
        run(["cc", "-O2", "-fPIC", "-shared", callback.with_suffix(".c"), "-o", library])
        strings = work / "strings.flex"
        strings.write_text(r'''
fn read_second() {return "ab\0cd";}
fn main() {
    let a="ab\0cd";let b=read_second();store8(a,90);
    if load8(a+2) || load8(a+4)!=100 || load8(a+5) {return 1;}
    syscall(1,1,b,6,0,0,0);return a==b;
}
''')
        checks = 0

        def compare(src, flags, argv, status, output=b"", iterations=1):
            nonlocal checks
            run([COMPILER, *flags, src, "-o", native])
            run([COMPILER, "--target", "linux-cxx", *flags, src, "-o", cpp])
            assert not cpp.stat().st_mode & 0o111
            run([CXX, *FLAGS, cpp, "-ldl", "-o", exe])
            for program in (native, exe):
                for _ in range(iterations):
                    result = subprocess.run([program, *argv], capture_output=True, timeout=10)
                    assert (result.returncode, result.stdout, result.stderr) == (status, output, b""), (
                        src, flags, program, result
                    )
                    checks += 1

        compare(FIXTURES / "program.flex", [], ["arg"], 41, b"ABCD"*5)
        assert "// unreachable\n" not in cpp.read_text()
        compare(FIXTURES / "program.flex",
                ["--lowering-mode", "reference", "--native-link", "all", "--ir-opt", "none"],
                ["arg"], 40, b"ABCD"*5)
        assert "// unreachable\n" in cpp.read_text()
        compare(callback, [], [library], 0)
        compare(strings, ["--native-literals", "writable"], [], 0, b"ab\0cd\0")
        compare(strings, ["--native-literals", "shared"], [], 1, b"Zb\0cd\0")
        compare(FIXTURES / "threads.flex", [], [], 0, iterations=10)

        for flags, source in (
            ([], "fn no_main(){return 0;}"),
            ([], "fn main(x){return x;}"),
            ([], "fn main(){return undefined();}"),
            (["--native-pipeline", "direct"], "fn main(){return 0;}"),
            (["--target", "cpu-cxx"], "fn main(){return 0;}"),
            (["--language", "ir"], "fn main(){return 0;}"),
        ):
            strings.write_text(source)
            cpp.write_text("unchanged")
            result = subprocess.run([COMPILER, "--target", "linux-cxx", *flags, strings, "-o", cpp],
                                    capture_output=True, timeout=10)
            assert result.returncode == 1 and result.stderr, result
            assert cpp.read_text() == "unchanged"
            checks += 1
        print(f"Linux C++ and native program checks passed ({checks})")


if __name__ == "__main__":
    main()
