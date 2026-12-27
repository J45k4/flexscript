#!/bin/sh
# Every premise must be reachable and every negated property impossible.
set -eu
sdk=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
compiler=${1:-"$sdk/build/flexscript"}
set -- sync-commit sync-outbox sync-activation sync-dependencies sync-access sync-order sync-projection sync-capacity sync-version
check() {
    sh "$sdk/scripts/verify-models.sh" "$compiler" "$sdk/tests/web-services/sync.smt2" "$@"
}
check - "$@"

# Mutate one transition at a time. In particular, sync-order needs a
# nonconstant map and sync-capacity needs a queue at the admission limit.
check sync-commit --replace '(or receipt durable)' '(or receipt (and durable (>= point 4)))' "$@"
check sync-outbox --replace '(ite freeze bytes old-bytes)' '(ite attempt bytes old-bytes)' "$@"
check sync-activation --replace '(and (= original current) (= generation next-generation))' '(= original current)' "$@"
check sync-dependencies --replace '(and (not attempted) (= kind k) (= v id))' '(and (= kind k) (= v id))' "$@"
check sync-access --replace '(and was-visible still-visible)' 'was-visible' "$@"
check sync-order --replace '(and (= (select blocked group) 0) (not wait))' '(and (= (select blocked other) 0) (not wait))' "$@"
check sync-projection --replace '(store saved target proposed)' '(store saved other proposed)' "$@"
check sync-capacity --replace '(< entries 10000)' '(<= entries 10000)' "$@"
check sync-version --replace '(ite (>= prev now) (+ prev 1) now)' '(ite (> prev now) (+ prev 1) now)' "$@"
echo "Replayed nine deliberate failures across all nine sync models."
