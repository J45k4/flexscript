#!/usr/bin/env bash
# Native programs use temporary files, Unix socketpairs and loopback only.
# INTEROP=1 also exercises the system's OpenSSH tools as independent peers.
set -euo pipefail
cd "$(dirname "$0")/../.."
compiler=${FLEXSCRIPT:-${FLEX_COMPILER:-build/orbit/flexscript}}
if [[ -z ${FLEXSCRIPT:-}${FLEX_COMPILER:-} && ! -x "$compiler" ]]; then compiler=flexscript; fi
compiler=$(realpath "$(command -v "$compiler")")
export FLEXSCRIPT_LIB="$PWD/libs"
export PYTHONDONTWRITEBYTECODE=1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

if grep -nE '\bffi_[a-z0-9_]+\(' libs/ssh.flex libs/ssh/*.flex libs/ssh/examples/*.flex; then
    echo 'Unexpected foreign call in SSH' >&2
    exit 1
fi
compile() {
    "$compiler" --native-pipeline "$pipeline" "${@:3}" "$1" -o "$tmp/$2"
    if command -v readelf >/dev/null; then
        readelf -W -l "$tmp/$2" > "$tmp/program-headers"
        if grep -E 'INTERP|DYNAMIC|LOAD .*W *E|GNU_STACK .*E ' "$tmp/program-headers" \
                || ! grep -Eq 'GNU_STACK .* RW ' "$tmp/program-headers"; then
            echo "Unsafe stack, writable executable segment or dynamic dependency in $2" >&2
            exit 1
        fi
    fi
}
for pipeline in ir direct; do
    count=0
    for source in libs/ssh/tests/*.flex; do
        name=$(basename "$source" .flex)
        printf 'Testing %s (%s)\n' "$name" "$pipeline"
        compile "$source" "$name"
        PATH='' "$tmp/$name"
        count=$((count+1))
    done
    compile libs/ssh/examples/client.flex flexssh
    compile libs/ssh/examples/echo-server.flex echo-server
    compile libs/ssh/examples/launcher.flex flexssh-sandbox
    compile libs/ssh/examples/worker.flex flexssh-worker --native-safety checked \
        --native-allow socket:3 --native-allow socket:4 --native-allow clock --native-allow random
    printf 'Passed %s native SSH tests and built four static examples (%s)\n' "$count" "$pipeline"
done
if [[ ${INTEROP:-0} == 1 ]]; then
    for check in transcript keys hosts enroll config agent net ciphers mfa sk multiplex tunnels control sftp interop sandbox cli; do
        python3 "tests/ssh/$check.py" "$compiler"
    done
fi
if [[ ${ARM64_INTEROP:-0} == 1 ]]; then
    python3 tests/ssh/arm64-interop.py "$compiler"
fi
if [[ ${FIDO_INTEROP:-0} == 1 ]]; then
    python3 tests/ssh/cli_sk.py "$compiler"
fi
if [[ ${PROOFS:-1} == 1 ]]; then
    for source in libs/ssh/proofs/*.flex; do
        name=${source##*/}
        if [[ $name != all.flex ]] && ! grep -Fxq "import \"$name\";" libs/ssh/proofs/all.flex; then
            echo "Missing proof import for $name" >&2
            exit 1
        fi
    done
    echo 'Checking SSH source contracts'
    "$compiler" verify libs/ssh/proofs/all.flex --no-trusted --defer-memory-aliases \
        --circuit-gates=524287 --circuit-words=131072
    "$compiler" verify tests/ssh/arm64-proof.flex --no-trusted --defer-memory-aliases \
        --circuit-gates=524287 --circuit-words=131072
fi
