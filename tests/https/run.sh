#!/usr/bin/env bash
# Run from any directory. The native suites, executable checks and proofs
# are offline. CLEAN_ROOM=1 uses a private loopback namespace and an empty
# filesystem. INTEROP=1 adds independent disposable loopback-only peers.
set -euo pipefail
cd "$(dirname "$0")/../.."
compiler=${FLEXSCRIPT:-${FLEX_COMPILER:-build/orbit/flexscript}}
if [[ -z ${FLEXSCRIPT:-}${FLEX_COMPILER:-} && ! -x "$compiler" ]]; then compiler=flexscript; fi
compiler=$(realpath "$(command -v "$compiler")")
export FLEXSCRIPT_LIB="$PWD/libs" PYTHONDONTWRITEBYTECODE=1 LC_ALL=C
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
source tests/https-server/peers.sh

# Native Linux static PIE, no interpreter or dynamic loader, no writable
# executable mapping, and an explicitly non-executable stack.
check_elf() {
    readelf -W -h -l "$1" | awk '
        $1=="Type:" { pie=($2=="DYN") }
        $1=="INTERP" || $1=="DYNAMIC" { bad=1 }
        $1=="GNU_STACK" { stack=($7=="RW" && NF==8) }
        $1=="LOAD" {
            flags=""
            for (i=7; i<NF; i++) flags=flags $i
            if (flags ~ /E/) code=1
            if (flags ~ /W/ && flags ~ /E/) bad=1
        }
        END { exit !(pie && code && stack && !bad) }
    ' || { printf 'Unexpected ELF layout in %s\n' "$1" >&2; exit 1; }
}

check_isolated() {
    local mode=$1 peer="$tmp/isolated-$1" name
    "$compiler" --native-pipeline "$mode" tests/https/isolated.flex -o "$peer"
    check_elf "$peer"
    PATH='' "$peer" ca >"$tmp/root.der"
    printf '127.0.0.1 server.test mismatch.test\n' >"$tmp/hosts"
    local -a room=(timeout 30 bwrap --unshare-all --die-with-parent --clearenv --tmpfs /
        --ro-bind "$peer" /peer --ro-bind "$tmp/hosts" /etc/hosts
        --ro-bind "$tmp/root.der" /etc/ssl/certs/ca-certificates.crt)
    printf 'TLS 1.3\n' >"$tmp/expected"
    "${room[@]}" --ro-bind "$tmp/tls-connect-$mode" /client /peer 1 >"$tmp/out"
    cmp "$tmp/expected" "$tmp/out"
    printf 'native TLS' >"$tmp/expected"
    for name in https-get flexhttps; do
        "${room[@]}" --ro-bind "$tmp/$name-$mode" /client /peer 0 >"$tmp/out"
        cmp "$tmp/expected" "$tmp/out"
        "${room[@]}" --ro-bind "$tmp/$name-$mode" /client /peer 2 >"$tmp/out" 2>"$tmp/err"
        [[ ! -s "$tmp/out" && -s "$tmp/err" ]]
    done
    printf 'Passed five isolated native TLS and HTTPS exchanges (%s)\n' "$mode"
}

if grep -nE '\bffi_[a-z0-9_]+\(' libs/{tls,http2,https}.flex libs/{tls,http2,https,crypto}/*.flex \
    libs/http/{model,url,wire,response,request,server-policy,io}.flex libs/ui/support.flex \
    libs/ssh/{net,dns,wire,hostkey,hostkey-cert,hostkey-rsa,identity-rsa}.flex \
    libs/fido/rs256.flex tools/flexhttps.flex examples/https-server.flex; then
    echo 'Unexpected foreign call in native HTTPS' >&2
    exit 1
fi

for mode in direct ir; do
    count=0
    for source in libs/{tls,http2,https}/tests/*.flex; do
        name=${source#libs/}; name=${name/\/tests\//-}; name=${name%.flex}
        if [[ ${HTTPS_SERVER_ONLY:-0} == 1 ]]; then
            case "$name" in tls-identity|tls-mtls|tls-server*|http2-server*|https-server*) ;; *) continue ;; esac
        fi
        exe="$tmp/$name-$mode"
        printf 'Testing %s (%s)\n' "$source" "$mode"
        "$compiler" --native-pipeline "$mode" "$source" -o "$exe"
        check_elf "$exe"
        PATH='' "$exe"
        if [[ ${CHECKED:-1} == 1 ]]; then
            args=()
            case "$name" in
                tls-rsa|tls-p384|tls-p521) args=(--checked-objects) ;;
            esac
            "$compiler" --native-pipeline "$mode" --native-safety checked \
                --native-allow random --native-allow clock --native-allow write:1 --native-allow write:2 \
                "$source" -o "$exe-checked"
            PATH='' "$exe-checked" "${args[@]}"
        fi
        count=$((count+1))
    done
    printf 'Passed %s offline test programs (%s, CHECKED=%s)\n' "$count" "$mode" "${CHECKED:-1}"
    clients=(tools/flexhttps.flex)
    if [[ ${HTTPS_SERVER_ONLY:-0} != 1 ]]; then clients+=(examples/{https-get,tls-connect}.flex); fi
    for source in "${clients[@]}"; do
        name=${source##*/}; exe="$tmp/${name%.flex}-$mode"
        "$compiler" --native-pipeline "$mode" "$source" -o "$exe"
        check_elf "$exe"
    done
    server_build "$mode"
    if [[ ${HTTPS_SERVER_ONLY:-0} == 1 ]]; then continue; fi
    PATH='' "$tmp/flexhttps-$mode" --help >"$tmp/help"
    grep -q '^Usage: flexhttps ' "$tmp/help"
    if PATH='' "$tmp/flexhttps-$mode" --http1 --http2 https://localhost/ >"$tmp/out" 2>"$tmp/err"; then
        echo 'Conflicting ALPN flags accepted' >&2
        exit 1
    else
        [[ $? == 2 && ! -s "$tmp/out" && -s "$tmp/err" ]]
    fi
    if [[ ${CLEAN_ROOM:-0} == 1 ]]; then check_isolated "$mode"; fi
    if [[ ${INTEROP:-0} == 1 ]]; then
        for source in tests/https/{verify,v12,hpack-peer,http2-peer,echo,attach,session,reuse}.flex; do
            name=${source##*/}; exe="$tmp/${name%.flex}-$mode"
            "$compiler" --native-pipeline "$mode" "$source" -o "$exe"
            check_elf "$exe"
            args=(--native-allow read:0)
            case "$name" in
                attach.flex)
                    args+=(--native-allow socket:1)
                    for grant in clock random; do
                        "$compiler" --native-pipeline "$mode" --native-safety checked \
                            "${args[@]}" --native-allow "$grant" "$source" -o "$tmp/only-$grant-$mode"
                    done
                    args+=(--native-allow clock --native-allow random) ;;
                v12.flex) args+=(--native-allow write:1 --native-allow random) ;;
                verify.flex|hpack-peer.flex|http2-peer.flex) args+=(--native-allow write:1) ;;
                *) continue ;;
            esac
            "$compiler" --native-pipeline "$mode" --native-safety checked \
                "${args[@]}" "$source" -o "$tmp/checked-${name%.flex}-$mode"
        done
    fi
done
if [[ ${INTEROP:-0} == 1 ]]; then server_interop; fi
if [[ ${INTEROP:-0} == 1 && ${HTTPS_SERVER_ONLY:-0} != 1 ]]; then
    python3 tests/https/trust.py "$compiler"
    python3 tests/https/rsa.py "$compiler"
    python3 tests/https/p384.py "$compiler"
    python3 tests/https/p521.py "$compiler"
    python3 tests/https/verify.py "$tmp"/{verify,checked-verify}-{direct,ir}
    python3 tests/https/v13-reference.py --check
    python3 tests/https/v12.py "$tmp"/{v12,checked-v12}-{direct,ir}
    python3 tests/https/rsa-tls13.py "$compiler"
    python3 tests/https/hpack.py "$tmp"/{hpack-peer,checked-hpack-peer}-{direct,ir}
    node tests/https/http2.mjs "$tmp"/{http2-peer,checked-http2-peer}-{direct,ir}
    python3 tests/https/attach.py "$tmp"/{attach,checked-attach}-{direct,ir}
    python3 tests/https/attach.py --denied "$tmp"/only-{clock,random}-{direct,ir}
    python3 tests/https/tls.py "$tmp"/echo-{direct,ir}
    python3 tests/https/tls.py --connect "$tmp"/tls-connect-{direct,ir}
    python3 tests/https/http1.py "$tmp"/flexhttps-{direct,ir}
    python3 tests/https/web.py "$tmp"/flexhttps-{direct,ir}
    python3 tests/https/session.py "$tmp"/session-{direct,ir}
    python3 tests/https/session.py --reuse "$tmp"/reuse-{direct,ir}
fi
if [[ ${PROOFS:-1} == 1 ]]; then
    for file in libs/{tls,http2,https}/proofs/*.flex; do
        name=${file##*/}
        if [[ $name != all.flex ]] && ! grep -Fxq "import \"$name\";" "${file%/*}/all.flex"; then
            echo "Missing proof import for $file" >&2
            exit 1
        fi
    done
    "$compiler" verify libs/https/proofs/all.flex --no-trusted \
        --defer-memory-aliases --circuit-gates=524287 --circuit-words=131072
fi
