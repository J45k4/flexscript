#!/bin/sh
# Check the full transcript. A missing model, unknown result, timeout or
# unrelated compiler failure cannot satisfy a deliberate negative control.
set -eu
compiler=$1
model=$2
fault=$3
shift 3
work=$(mktemp -d "${TMPDIR:-/tmp}/flex-models.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
# Change exactly one literal fragment in a disposable copy. Keep every other
# claim in the file so a fault must break precisely the expected property.
if [ "${1:-}" = --replace ]; then
    if [ "$fault" = - ] || ! awk -v before="$2" -v after="$3" '
        {
            pos=index($0,before)
            if (pos) {
                rest=substr($0,pos+length(before))
                if (index(rest,before)) duplicate=1
                $0=substr($0,1,pos-1) after rest
                changes++
            }
            print
        }
        END {if (before=="" || before==after || duplicate || changes!=1) exit 1}
    ' "$model" > "$work/fault.smt2"; then
        echo "Expected a unique substitution for $fault in $model" >&2
        exit 1
    fi
    model="$work/fault.smt2"
    shift 3
fi
count=$#
expected_exit=0
for name do
    if [ "$name" = "$fault" ]; then
        printf 'COUNTEREXAMPLE model %s\n  concrete replay: premises and negated claim satisfied\n' "$name"
        expected_exit=1
    else
        printf 'PROVED model %s (premises replayed, negation refuted)\n' "$name"
    fi
done > "$work/expected"
if [ "$fault" != - ] && [ "$expected_exit" = 0 ]; then
    echo "Missing negative control target $fault" >&2
    exit 1
fi
printf 'Verified models: %s/%s; trusted external assumptions: none\n' "$((count-expected_exit))" "$count" >> "$work/expected"
status=0
"$compiler" verify "$model" --no-trusted > "$work/native" 2>&1 || status=$?
# Only concrete assignments between the two replay markers are variable.
awk '
    /^COUNTEREXAMPLE model / {witness=1}
    /^  concrete replay:/ {witness=0}
    witness && /^  [a-zA-Z_][a-zA-Z_0-9-]* = (-?[0-9]+|true|false|constant map -?[0-9]+)$/ {next}
    witness && /^  [a-zA-Z_][a-zA-Z_0-9-]*\[-?[0-9]+\] = -?[0-9]+$/ {next}
    {print}
' "$work/native" > "$work/summary"
if [ "$status" != "$expected_exit" ] || ! cmp -s "$work/summary" "$work/expected"; then
    cat "$work/native" >&2
    echo "Unexpected native verification result for $model (control $fault)" >&2
    if ! grep -Eq '^(PROVED|COUNTEREXAMPLE|UNPROVED)( |:)' "$work/native"; then
        echo "Check that the compiler supports native SMT model verification." >&2
    fi
    exit 1
fi
if [ "$fault" = - ]; then
    cat "$work/native"
else
    # Bind the actual replayed inputs inside the affected push/pop frame.
    # Preserve decimal text exactly, including values larger than awk numbers.
    if ! awk -v target="$fault" '
        function numeral(s) {return s ~ /^-/ ? "(- " substr(s,2) ")" : s}
        NR==FNR {
            if ($2!="=") next
            if ($1 in seen) exit 1
            seen[$1]=1
            name=$1
            if (name ~ /\[/) {
                sub(/\[.*/, "", name)
                key=substr($1,length(name)+2,length($1)-length(name)-2)
                if (!(name in value)) exit 1
                value[name]="(store " value[name] " " numeral(key) " " numeral($3) ")"
            } else if ($3=="constant") {
                has_map=1
                value[name]="((as const (Array Int Int)) " numeral($5) ")"
            } else value[name]=numeral($3)
            next
        }
        # Z3 4.8.12 needs its constant-array extension for exact map
        # assignments. Only the replay copy uses the extended logic.
        has_map && $1=="(set-logic" {sub(/QF_AUF[NL]IA/, "ALL")}
        $0=="(echo \"" target "\")" {active=1}
        active && $1=="(declare-const" {
            if (!($2 in value)) exit 1
            declared[$2]=1
        }
        active && $0=="(check-sat)" {
            for (name in value) {
                if (!(name in declared)) exit 1
                print "(assert (= " name " " value[name] "))"
                added=1
            }
            active=0
        }
        {print}
        END {if (!added) exit 1}
    ' "$work/native" "$model" > "$work/replay.smt2"; then
        echo "Incomplete or invalid replay assignment for $fault" >&2
        exit 1
    fi
    sed -n '/^COUNTEREXAMPLE model /,/^  concrete replay:/p' "$work/native"
fi

# Z3 is an independent differential check. An explicitly configured solver
# must work. Native verification always runs, including with no solver on PATH.
if [ "${FLEXSCRIPT_MODELS_NATIVE_ONLY:-0}" = 1 ]; then exit 0; fi
if [ -z "${Z3:-}" ] && ! command -v z3 >/dev/null 2>&1; then
    if [ "$fault" = - ]; then echo "Z3 unavailable. Native model checks completed."; fi
    exit 0
fi
solver=${Z3:-z3}
for name do
    printf '%s\nsat\n' "$name"
    if [ "$name" = "$fault" ]; then echo sat; else echo unsat; fi
done > "$work/oracle"
cross_check() {
    if ! "$solver" "$1" > "$work/result" 2>&1 || ! cmp -s "$work/oracle" "$work/result"; then
        cat "$work/result" >&2
        echo "Z3 disagreed or failed on $model (control $fault)" >&2
        exit 1
    fi
}
cross_check "$model"
if [ "$fault" = - ]; then
    echo "Independent cross-check passed with $("$solver" --version) for $count models."
else
    cross_check "$work/replay.smt2"
    echo "Z3 confirmed the native counterexample for $fault."
fi
