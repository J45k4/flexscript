#!/usr/bin/env python3
"""Independent x86 branch encoding boundaries and native execution checks."""
import os
from pathlib import Path
import struct
import subprocess
import tempfile

from native_elf_check import native_code


def main():
    compiler = str(Path(os.environ.get("FLEX_COMPILER", "build/flex")).resolve())
    checks = 0
    with tempfile.TemporaryDirectory(prefix="flex-short-branches-") as work:
        source = Path(work) / "test.flex"
        binary = Path(work) / "test"

        def compile_run(text, expected=42, mode=None):
            nonlocal checks
            source.write_text(text)
            # Keep constant control-flow fixtures intact while measuring exact
            # native branch-distance boundaries in the IR-based pipeline.
            args = [compiler, "--ir-opt", "none"]
            if mode:
                args += ["--native-link", mode]
            subprocess.run(args + [str(source), "-o", str(binary)], check=True)
            result = subprocess.run([str(binary)], timeout=10, capture_output=True)
            assert result.returncode == expected, (text[:200], result)
            # Guard initialization changes the length of the entry stub.
            # Follow its argv setup and relative call to main within the code.
            code = native_code(binary.read_bytes())
            call = bytes.fromhex("488d44241050e8")
            at = code.index(call) + len(call)
            start = at + 4 + struct.unpack_from("<i", code, at)[0]
            assert at + 4 <= start < len(code)
            checks += 1
            return code[start:]

        def condition_branch(code, value):
            # MOV EAX,imm32; TEST RAX,RAX follows the function prologue.
            test = b"\xb8" + struct.pack("<I", value) + b"\x48\x85\xc0"
            return code.index(test) + len(test)

        def branch(code, at, conditional, distance):
            nonlocal checks
            short = -128 <= distance <= 127
            opcode = 0x74 if conditional else 0xEB
            if short:
                assert code[at] == opcode, (at, distance, code[at:at + 8].hex())
                actual = struct.unpack_from("<b", code, at + 1)[0]
                width = 2
            else:
                prefix = b"\x0f\x84" if conditional else b"\xe9"
                assert code[at:at + len(prefix)] == prefix
                actual = struct.unpack_from("<i", code, at + len(prefix))[0]
                width = len(prefix) + 4
            assert actual == distance, (distance, actual)
            checks += 1
            return at + width

        def filler(size):
            # Five-byte unsigned and seven-byte signed MOV immediates give
            # exact code distances without depending on literal-data layout.
            for signed in range(5):
                rest = size - signed * 7
                if rest >= 0 and rest % 5 == 0:
                    return "1;" * (rest // 5) + "0xffffffffffffffff;" * signed
            raise AssertionError(f"unrepresentable filler size {size}")

        for mode in (None, "all"):
            for body_size in (0, 5, 7, 120, 125, 126, 127, 128, 129, 200, 1000):
                payload = filler(body_size)
                for condition in (0, 1):
                    code = compile_run(f'fn main(){{if {condition} {{{payload}}}return 42;}}', mode=mode)
                    branch(code, condition_branch(code, condition), True, body_size)
                code = compile_run(f'fn main(){{if 1 {{1;}}else{{{payload}}}return 42;}}', mode=mode)
                then = branch(code, condition_branch(code, 1), True, 5 + (2 if body_size <= 127 else 5))
                branch(code, then + 5, False, body_size)
            # The outer branch fits only after the inner branch shrinks,
            # exercising relaxation through more than one iteration.
            for size in (116, 117, 118, 119, 127, 128):
                code = compile_run('fn main(){if 1 {if 1 {' + filler(size) + '}}return 42;}', mode=mode)
                inner = branch(code, condition_branch(code, 1), True, size + (10 if size <= 127 else 14))
                branch(code, inner + 8, True, size)
            # Keep the guarded return outside the loop. The short back edge
            # spans the eight-byte condition, two short jumps and the filler.
            for size in (115, 116, 117, 118, 122, 123):
                code = compile_run('fn main(){while 0 {' + filler(size) + '}return 42;}', mode=mode)
                at = condition_branch(code, 0)
                back_size = 2 if 8 + 2 + size + 2 <= 128 else 5
                body = branch(code, at, True, size + back_size)
                branch(code, body + size, False, (at - 8) - (body + size + back_size))
            for n in (0, 20, 100, 200, 1000):
                compile_run('global value=0;fn step(){value=value+1;return value;}fn main(){let n=0;while n<6 {"' + "x" * n + '";n=n+1;if n==2 {step();}else{value=value+n;}if n==5 || n==6 {value=value+1;}}return value+20;}', expected=42, mode=mode)
            compile_run('global count=0;fn bump(){count=count+1;return 1;}fn main(){if (0 && bump()) || (1 && bump()) {if count!=1{return 9;}}if 1 || bump() {return count+41;}return 8;}', mode=mode)
        # Exceeding the planning budget retains valid long branches rather
        # than imposing a new source-language limit or emitting partial plans.
        code = compile_run('fn main(){' + 'if 0 {}' * 131073 + 'return 42;}')
        at = condition_branch(code, 0)
        assert code[at:at + 2] == b"\x0f\x84", "oversized branch plan must fall back to long encodings"
        checks += 1
    print(f"Short branches: {checks} encoding, execution, boundary and fallback checks pass")


if __name__ == "__main__":
    main()
