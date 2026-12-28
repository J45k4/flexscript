# Sourced by tests/https/run.sh. Reuse its compiler, temporary directory
# and ELF checks. Run one case at a time, including in the full suite.
server_isolated() {
    local mode=$1 peer="$tmp/server-pair-$1" v h
    "$compiler" --native-pipeline "$mode" tests/https-server/isolated.flex -o "$peer"
    check_elf "$peer"
    PATH='' "$peer" ca >"$tmp/root.der"
    printf '127.0.0.1 server.test mismatch.test\n' >"$tmp/hosts"
    printf 'native HTTPS' >"$tmp/server-expected"
    printf 'echo\000native\377\r\n' >"$tmp/server-data"
    local -a room=(timeout 25 bwrap --unshare-all --die-with-parent --clearenv --tmpfs /
        --ro-bind "$peer" /peer --ro-bind "$tmp/flexhttps-$mode" /client
        --ro-bind "$tmp/hosts" /etc/hosts --ro-bind "$tmp/root.der" /etc/ssl/certs/ca-certificates.crt)
    for v in --tls12 --tls13; do
        for h in --http1 --http2; do
            "${room[@]}" /peer "$v" "$h" get >"$tmp/out"
            cmp "$tmp/server-expected" "$tmp/out"
            "${room[@]}" /peer "$v" "$h" post <"$tmp/server-data" >"$tmp/out"
            cmp "$tmp/server-data" "$tmp/out"
            "${room[@]}" /peer "$v" "$h" mismatch >"$tmp/out" 2>"$tmp/err"
            [[ ! -s "$tmp/out" && -s "$tmp/err" ]]
        done
    done
    printf 'Passed 12 isolated Flexscript HTTPS server exchanges (%s)\n' "$mode"
}

server_build() {
    local mode=$1 peer source
    local -a grants
    "$compiler" --native-pipeline "$mode" examples/https-server.flex -o "$tmp/https-server-$mode"
    check_elf "$tmp/https-server-$mode"
    PATH='' "$tmp/https-server-$mode" --help >"$tmp/server-help"
    grep -q '^Usage: https-server ' "$tmp/server-help"
    if [[ ${CLEAN_ROOM:-0} == 1 ]]; then server_isolated "$mode"; fi
    if [[ ${INTEROP:-0} != 1 ]]; then return 0; fi
    "$compiler" --native-pipeline "$mode" tests/https-server/metadata.flex -o "$tmp/metadata-$mode"
    check_elf "$tmp/metadata-$mode"
    for peer in identity mtls cache server12 server13 h2-peer; do
        source="tests/https-server/$peer.flex"
        "$compiler" --native-pipeline "$mode" "$source" -o "$tmp/server-$peer-$mode"
        check_elf "$tmp/server-$peer-$mode"
        if [[ ${CHECKED:-1} != 1 ]]; then continue; fi
        grants=(--native-safety checked --native-allow read:0 --native-allow write:1)
        if [[ $peer == identity ]]; then
            "$compiler" --native-pipeline "$mode" "${grants[@]}" "$source" -o "$tmp/denied-identity-$mode"
        fi
        case "$peer" in identity|cache|server12|server13) grants+=(--native-allow random) ;; esac
        "$compiler" --native-pipeline "$mode" "${grants[@]}" "$source" -o "$tmp/checked-server-$peer-$mode"
    done
}

server_interop() {
    local peer
    local -a programs
    python3 -B tests/https-server/identity.py "$tmp"/server-identity-{direct,ir}
    if [[ ${CHECKED:-1} == 1 ]]; then
        python3 -B tests/https-server/identity.py --memory-only "$tmp"/checked-server-identity-{direct,ir}
        python3 -B tests/https-server/identity.py --no-random "$tmp"/denied-identity-{direct,ir}
    fi
    for peer in mtls cache server12 server13 h2-peer; do
        programs=("$tmp"/server-"$peer"-{direct,ir})
        if [[ ${CHECKED:-1} == 1 ]]; then programs+=("$tmp"/checked-server-"$peer"-{direct,ir}); fi
        if [[ $peer == h2-peer ]]; then
            node tests/https-server/h2.mjs "${programs[@]}"
        else
            python3 -B "tests/https-server/$peer.py" "${programs[@]}"
        fi
    done
    python3 -B tests/https-server/live.py "$tmp"/https-server-{direct,ir}
    python3 -B tests/https-server/live.py --metadata "$tmp"/metadata-{direct,ir}
}
