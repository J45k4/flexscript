#!/usr/bin/env python3
"""Portable and native ribbon regression tests."""

import argparse
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class RibbonParity(unittest.TestCase):
    def test_existing_ribbon_arithmetic(self):
        with tempfile.TemporaryDirectory(prefix="flex-physics-ribbon-") as temporary:
            folder = Path(temporary)
            standard = folder / "ribbon.so"
            folded = folder / "ribbon-folded.so"
            for output, flags in ((standard, []), (folded, ["-DPHYSICS_FOLDED_RIBBON_SHEAR"])):
                self.run_checked([
                    OPTIONS.cc, "-std=c11", "-O2", "-shared", "-fPIC", "-fno-fast-math", "-ffp-contract=off",
                    *flags, "libs/physics/native/ribbon.c", "-o", str(output),
                ])
            binary = folder / "ribbon"
            self.run_checked([OPTIONS.compiler, "libs/physics/tests/ribbon.flex", "-o", str(binary)])
            self.run_checked([str(binary), str(standard), str(folded)])

    def run_checked(self, arguments):
        result = subprocess.run(arguments, cwd=ROOT, timeout=120, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", default=str(ROOT / "build/flex"))
    parser.add_argument("--cc", default=os.environ.get("CC", "cc"))
    OPTIONS, unittest_args = parser.parse_known_args()
    unittest.main(argv=[__file__, *unittest_args])
