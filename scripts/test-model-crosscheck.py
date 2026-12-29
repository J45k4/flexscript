#!/usr/bin/env python3
"""Compare native proofs and concrete counterexamples with an independent Z3."""

import argparse
from collections import Counter
import os
from pathlib import Path
import random
import re
import subprocess
import tempfile


TIMEOUT = "(set-option :timeout 3000)\n"
HEADER = "(set-logic QF_AUFNIA)\n" + TIMEOUT
DECLARATIONS = """(declare-const x Int)
(declare-const y Int)
(declare-const z Int)
(declare-const p Bool)
(declare-const q Bool)
(declare-const a (Array Int Int))
"""


def model(name, premise, claim):
    return (
        f'(echo "{name}")\n(push)\n{DECLARATIONS}(assert {premise})\n(check-sat)\n'
        f'(assert (not {claim}))\n(check-sat)\n(pop)\n'
    )


class Problems:
    """Mix known laws with arbitrary nested predicates, including false ones."""

    def __init__(self, seed):
        self.pick = random.Random(seed).choice

    def term(self, depth):
        if not depth:
            return self.pick(["x", "y", "z", "x", "y", "z", "0", "1", "(- 1)", "2", "(- 3)", "3"])
        op = self.pick(["ite", "+", "-", "div", "mod", "select", "*"])
        n = depth - 1
        if op == "ite":
            return f"(ite {self.predicate(n)} {self.term(n)} {self.term(n)})"
        if op == "select":
            return f"(select (store a {self.term(n)} {self.term(n)}) {self.term(n)})"
        if op in ("div", "mod"):
            return f"({op} {self.term(n)} {self.pick([2, 3, 4, 5])})"
        if op == "*":
            n = 0  # Keep products within the supported polynomial degree.
        return f"({op} {self.term(n)} {self.term(n)})"

    def predicate(self, depth):
        if not depth:
            return self.pick(["p", "q", "(< x y)", "(= z x)", "(> z 1)", "(= x y)", "(>= x y)", "(not p)"])
        op = self.pick(["=", "=>", "and", "or", "xor", "<", ">=", "<=", "=", "distinct", "ite"])
        n = depth - 1
        if op == "ite":
            return f"(ite {self.predicate(n)} {self.predicate(n)} {self.predicate(n)})"
        child = self.predicate if op in ("=>", "and", "or", "xor") else self.term
        return f"({op} {child(n)} {child(n)})"

    def law(self):
        e, q, d = self.predicate(2), self.term(1), self.pick([2, 3, 11, 1000])
        return self.pick([
            self.predicate(3),
            f"(= {q} (+ (* (div {q} {d}) {d}) (mod {q} {d})))",
            f"(=> {e} (not (not {e})))",
            f"(= {e} (not {self.predicate(1)}))",
            f"(= (select (store a x {q}) y) (ite (= x y) {q} (select a y)))",
            f"(= (store (store a x y) z {q}) (store (store a z {q}) x y))",
            f"(=> (and {e} {self.predicate(2)}) {self.predicate(2)})",
            f"(xor {e} {self.predicate(1)})",
            f"(=> (<= x y) (<= (+ {q} x) (+ {q} y)))",
        ])

    def case(self, name):
        premise = self.pick([
            "true", "(<= (- 3) x y 4)", "(and (= z (+ x y)) (<= (- 3) x y 3))",
            "(and (distinct x y) (= p (> x 0)))", "(and (<= 0 x 3) (<= 1 y 5))",
        ])
        return model(name, premise, self.law())


def numeral(value):
    return f"(- {value[1:]})" if value.startswith("-") else value


def boundaries(rng, group, i):
    """Alternate valid laws and deliberate errors on wide operands and maps."""
    a = rng.getrandbits(rng.randrange(65, 321)) + 1
    d = rng.getrandbits(rng.randrange(1, 111)) + 1
    x = numeral(str(a * rng.choice([1, -1])))
    y = numeral(str(rng.randrange(-5000, 5000)))
    if y == str(a):
        y = "0"
    bad = i % 2
    premise = "true"
    if group == "signed":
        premise = f"(= x {x})"
        claim = f"(= x (+ (* (div x {d}) {d}) (mod x {d}) {bad}))"
    elif group == "division":
        premise = "(and (<= 0 x 1000) (<= (- 100000) y 100000))"
        den = f"(+ x {d})"
        claim = (f"(and (<= 0 (mod y {den})) (< (mod y {den}) {den}) "
                 f"(= y (+ (* (div y {den}) {den}) (mod y {den}) {bad})))")
    elif group == "map-order":
        premise = "(= x y)" if bad else "(distinct x y)"
        claim = f"(= (store (store a x {a}) y {y}) (store (store a y {y}) x {a}))"
    elif group == "key":
        claim = f"(= (select a (+ x {x} y)) (select a (+ y x {x} {bad})))"
    elif group == "receipt":
        premise = "(distinct x y)"
        update = f"(ite (or p (not q)) a (store a x (+ (select a x) {a})))"
        seen = "p" if bad else "(or p q)"
        replay = f"(ite (or {seen} (not q)) once (store once x (+ (select once x) {a})))"
        claim = f"(let ((once {update})) (and (= once {replay}) (= (select once y) (select a y))))"
    elif group == "product":
        premise = f"(and (<= 0 x {a}) (<= 0 y {d}))"
        claim = f"(<= (* x y) (* {a - bad} {d}))"
    else:
        raise ValueError(group)
    name = f"{group}-{i}"
    return name, model(name, premise, claim)


def bindings(lines):
    values = {}
    for line in lines:
        if line == "  concrete replay: premises and negated claim satisfied":
            break
        name, value = line.strip().split(" = ")
        entry = re.fullmatch(r"a\[(-?\d+)\]", name)
        if entry:
            values["a"] = f'(store {values["a"]} {numeral(entry[1])} {numeral(value)})'
        elif name == "a" and value == "constant map 0":
            values[name] = "((as const (Array Int Int)) 0)"
        elif name in ("x", "y", "z", "p", "q") and name not in values:
            values[name] = numeral(value)
        else:
            raise ValueError(f"Unexpected assignment {line}")
    else:
        raise ValueError("Missing concrete replay")
    if set(values) != set("xyzpqa"):
        raise ValueError(f"Incomplete witness {values}")
    return "".join(f"(assert (= {k} {v}))\n" for k, v in values.items())


def check_batch(options, path, cases, alternating=False):
    path.write_text(HEADER + "".join(cases.values()))
    native = subprocess.run(
        [options.compiler, "verify", path, "--no-trusted"], stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT, text=True, timeout=30,
    )
    lines = iter(native.stdout.splitlines())
    expected, replay, counts = [], {}, Counter()
    for index, (name, case) in enumerate(cases.items()):
        result = next(lines, "")
        if result == f"PROVED model {name} (premises replayed, negation refuted)":
            counts["proofs"] += 1
            expected.extend((name, "sat", "unsat"))
        elif result == f"COUNTEREXAMPLE model {name}":
            counts["examples"] += 1
            expected.extend((name, "sat", "sat"))
            # Recheck the exact printed assignment as well as the unbound problem.
            replay[name] = case.replace("(check-sat)", bindings(lines) + "(check-sat)", 1)
        else:
            raise RuntimeError(f"{result}\n{HEADER}{case}")
        if alternating and (name in replay) != bool(index % 2):
            raise RuntimeError(f"Unexpected boundary result {result}\n{case}")
    summary = f'Verified models: {counts["proofs"]}/{len(cases)}; trusted external assumptions: none'
    if list(lines) != [summary] or native.returncode != int(bool(replay)):
        raise RuntimeError(native.stdout)
    for name in replay:
        expected.extend((name, "sat", "sat"))
    if replay:
        with path.open("a") as out:
            # Z3 4.8.12 rejects (as const ...) under QF_AUFNIA.
            # Keep the original queries in their declared logic, then start
            # a fresh context for the exact array assignments from bindings().
            out.write("(reset)\n(set-logic ALL)\n" + TIMEOUT)
            out.writelines(replay.values())
    oracle = subprocess.run([options.z3, path], text=True, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, timeout=60)
    if oracle.returncode or oracle.stdout.splitlines() != expected:
        raise RuntimeError(f"Z3 mismatch\n{path.read_text()}\nExpected {expected}\nGot {oracle.stdout}")
    return counts


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", default="build/flexscript")
    parser.add_argument("--z3", default=os.environ.get("Z3", "z3"))
    parser.add_argument("--cases", type=int, default=2400)
    parser.add_argument("--seed", type=int, default=433112)
    parser.add_argument("--boundary-pairs", type=int, default=12, help="Positive/negative pairs per group")
    options = parser.parse_args()
    if options.cases < 1 or options.boundary_pairs < 0:
        parser.error("--cases must be positive and --boundary-pairs must be nonnegative")
    root = Path(__file__).resolve().parents[1]
    subprocess.run(
        ["sh", root / "scripts/verify-models.sh", options.compiler,
         root / "tests/proof-models/digits.smt2", "-", "limb-product", "limb-division"],
        env={**os.environ, "Z3": options.z3, "FLEXSCRIPT_MODELS_NATIVE_ONLY": "0"},
        timeout=60, check=True,
    )
    problems = Problems(options.seed)
    counts = Counter()
    with tempfile.TemporaryDirectory() as work:
        path = Path(work) / "generated.smt2"
        for i in range(0, options.cases, 24):
            names = (f"case-{n}" for n in range(i, min(i + 24, options.cases)))
            cases = {name: problems.case(name) for name in names}
            counts.update(check_batch(options, path, cases))
        print(f'{options.cases} cases (seed {options.seed}), {counts["proofs"]} proofs and '
              f'{counts["examples"]} concrete counterexamples confirmed by Z3.')
        rng = random.Random(916973)
        for group in ("signed", "division", "map-order", "key", "receipt", "product"):
            pairs = options.boundary_pairs
            counts = Counter()
            for i in range(0, pairs * 2, 12):
                cases = dict(boundaries(rng, group, n) for n in range(i, min(i + 12, pairs * 2)))
                counts.update(check_batch(options, path, cases, alternating=True))
            if counts["proofs"] != pairs or counts["examples"] != pairs:
                raise RuntimeError(f"Unexpected boundary results for {group} {counts}")
            if pairs:
                print(f"{group} passed {pairs} proof and counterexample pairs.")


if __name__ == "__main__":
    main()
