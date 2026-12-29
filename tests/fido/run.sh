#!/usr/bin/env bash
# No physical devices or existing accounts. INTEROP=1 uses isolated
# socketpairs, test credentials, temporary Git repositories and loopback.
set -euo pipefail
cd "$(dirname "$0")/../.."
compiler=${FLEXSCRIPT:-${FLEX_COMPILER:-build/stage2}}
if [[ -z ${FLEXSCRIPT:-}${FLEX_COMPILER:-} && ! -x "$compiler" ]]; then compiler=flexscript; fi
compiler=$(realpath "$(command -v "$compiler")")
export FLEXSCRIPT_LIB="$PWD/libs" PYTHONDONTWRITEBYTECODE=1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

if grep -nE '\bffi_[a-z0-9_]+\(' libs/fido.flex libs/fido/*.flex libs/fido/examples/*.flex \
    libs/auth/passkeys.flex libs/auth/challenges.flex; then
    echo 'Unexpected foreign call in security-key code' >&2
    exit 1
fi

compile_static() {
    "$compiler" --native-pipeline "$pipeline" "$1" -o "$tmp/$2"
    if command -v readelf >/dev/null; then
        readelf -l "$tmp/$2" >"$tmp/segments"
        if grep -E 'INTERP|DYNAMIC' "$tmp/segments"; then
            echo "Unexpected dynamic dependency in $2" >&2
            exit 1
        fi
    fi
}

for pipeline in direct ir; do
    for source in libs/fido/tests/*.flex; do
        name=$(basename "$source" .flex)
        printf 'Testing %s (%s)\n' "$name" "$pipeline"
        compile_static "$source" "$name"
        PATH='' "$tmp/$name"
    done
    compile_static libs/fido/examples/keygen.flex flexkey
    compile_static libs/fido/examples/approve.flex flexapprove
    compile_static libs/fido/examples/git-sign.flex flexgit-sign
    compile_static tests/fido/webauthn.flex webauthn
    compile_static tests/fido/peer.flex peer
    if [[ ${INTEROP:-0} == 1 ]]; then
        for name in mfa sk-key sk; do
            compile_static "libs/ssh/tests/$name.flex" "$name"
            PATH='' "$tmp/$name"
        done
    fi
    echo "Passed native security-key tests and built static examples ($pipeline)"
done

if [[ ${INTEROP:-0} == 1 ]]; then
    for suite in fido/hid fido/rs256 fido/webauthn ssh/mfa ssh/sk fido/virtual; do
        python3 "tests/$suite.py" "$compiler"
    done
    if [[ -n ${FLEXOS_DIR:-} ]]; then
        python3 "$FLEXOS_DIR/tests/key-session.py" "$PWD" "$compiler"
    fi
fi

if [[ ${PROOFS:-1} == 1 ]]; then
    for source in libs/fido/proofs/*.flex; do
        name=${source##*/}
        if [[ $name != all.flex ]] && ! grep -Fxq "import \"$name\";" libs/fido/proofs/all.flex; then
            echo "Missing proof import for $name" >&2
            exit 1
        fi
    done
    verify_source() {
        echo "Checking $1"
        "$compiler" verify "$1" --no-trusted --defer-memory-aliases \
            --circuit-gates=524287 --circuit-words=131072
    }
    verify_source libs/fido/proofs/all.flex
    verify_source libs/ssh/proofs/mfa.flex
    verify_source libs/ssh/proofs/sk.flex
    if [[ -n ${FLEXOS_DIR:-} ]]; then verify_source "$FLEXOS_DIR/tests/key-proofs.flex"; fi
fi
