#!/usr/bin/env bash
# The normal suite runs native Flexscript and its proof checker offline.
# INTEROP=1 also checks Python standard-library results and an OpenSSL peer.
set -euo pipefail
cd "$(dirname "$0")/../.."
compiler=${FLEXSCRIPT:-${FLEX_COMPILER:-build/orbit/flexscript}}
if [[ -z ${FLEXSCRIPT:-}${FLEX_COMPILER:-} && ! -x "$compiler" ]]; then compiler=flexscript; fi
compiler=$(realpath "$(command -v "$compiler")")
export FLEXSCRIPT_LIB="$PWD/libs"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Keep cryptographic primitives separate from host or vendor FFI.
if grep -nE '\bffi_[a-z0-9_]+\(' libs/crypto*.flex libs/crypto/*.flex; then
    echo 'Unexpected foreign call in native crypto' >&2
    exit 1
fi
for pipeline in ir direct; do
    count=0
    for source in libs/crypto/tests/*.flex; do
        name=$(basename "$source" .flex)
        printf 'Testing %s (%s)\n' "$name" "$pipeline"
        "$compiler" --native-pipeline "$pipeline" "$source" -o "$tmp/$name"
        if command -v readelf >/dev/null && readelf -l "$tmp/$name" | grep -E 'INTERP|DYNAMIC'; then
            echo "Unexpected dynamic dependency in $name" >&2
            exit 1
        fi
        PATH='' "$tmp/$name"
        count=$((count+1))
    done
    # Exercise the native entry points with hardware lowering disabled.
    "$compiler" --native-pipeline "$pipeline" --lowering-mode reference libs/crypto/tests/aes.flex -o "$tmp/fallback"
    PATH='' "$tmp/fallback" | grep -F 'AES-GCM portable + fallback'
    # Check exact ML-KEM object extents and the failure contract when
    # the runtime denies entropy. Keep both paths in the offline suite.
    "$compiler" --native-pipeline "$pipeline" --native-safety checked --native-allow random \
        libs/crypto/tests/mlkem.flex -o "$tmp/mlkem-checked"
    PATH='' "$tmp/mlkem-checked" --checked-objects
    "$compiler" --native-pipeline "$pipeline" --native-safety checked \
        libs/crypto/tests/mlkem.flex -o "$tmp/mlkem-denied"
    PATH='' "$tmp/mlkem-denied" --denied-random
    printf 'Passed %s crypto test programs, AES fallback and checked ML-KEM with and without randomness (%s)\n' "$count" "$pipeline"
    "$compiler" --native-pipeline "$pipeline" libs/crypto/examples/seal.flex -o "$tmp/seal"
    PATH='' "$tmp/seal"
done
if [[ ${INTEROP:-0} == 1 ]]; then
    python3 libs/crypto/tests/interop/primitives.py "$compiler"
    python3 libs/crypto/tests/interop/tls13.py "$compiler"
    if openssl list -kem-algorithms 2>/dev/null | grep -i 'ML-KEM-768' >/dev/null; then
        python3 tests/crypto/mlkem.py "$compiler"
    else
        echo 'Skipping ML-KEM OpenSSL comparison (provider lacks ML-KEM-768)'
    fi
fi
if [[ ${PROOFS:-1} == 1 ]]; then
    for path in libs/crypto/proofs/*.flex; do
        file=${path##*/}
        if [[ "$file" != all.flex ]] && ! grep -Fxq "import \"$file\";" libs/crypto/proofs/all.flex; then
            echo "Missing proof import for $file" >&2
            exit 1
        fi
    done
    echo 'Verifying crypto contracts without trusted external assumptions'
    # Specialize the two short-buffer paths to every supported byte length.
    # Each input byte remains symbolic. Fixed disjoint addresses make alias
    # resolution tractable. Keep the aggregate in this same verification run.
    {
        echo 'import "crypto/proofs/all.flex";'
        for ((n=16; n<=64; n++)); do
            cat <<EOF
requires writable_bytes(4096,$n) && readable_bytes(8192,$n);
reads bytes(4096,$n),bytes(8192,$n);
modifies bytes(4096,$n);
ensures result==4096;
ensures forall k in 0..$n: load8(4096+k)==old(load8(8192+k));
fn check_copy_$n() {return cr_copy(4096,8192,$n);}
EOF
            if ((n<=32)); then
                cat <<EOF
requires readable_bytes(4096,$n) && readable_bytes(8192,$n);
reads bytes(4096,$n),bytes(8192,$n);
modifies nothing;
ensures result==(forall i in 0..$n: load8(4096+i)==load8(8192+i));
fn check_equal_$n() {return crypto_equal(4096,8192,$n);}
EOF
            fi
        done
    } > "$tmp/crypto-proofs.flex"
    # The complete 25-lane Keccak round needs a larger symbolic circuit.
    "$compiler" verify "$tmp/crypto-proofs.flex" --no-trusted \
        --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
fi
