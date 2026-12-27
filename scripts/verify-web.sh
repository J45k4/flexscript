#!/bin/sh
# Check the production decisions. No installed libraries or live service.
set -eu
sdk=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
compiler=${1:-"$sdk/build/flexscript"}
work=$(mktemp -d "${TMPDIR:-/tmp}/flex-web-proof.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
base="$sdk/tests/web-services/proofs"
export FLEXSCRIPT_LIB="$work/libs"
mkdir -p "$work/proofs" "$work/libs"
cp "$base"/*.flex "$work/proofs/"
for path in auth/policy auth/one-use auth/counters auth/syntax \
    oauth/policy mcp/policy mcp/access http/budget http/server-policy \
    monolith/request-policy monolith/permission-policy monolith/sync-policy monolith/sync-decisions encoding/alphabet datetime/math datetime/page; do
    mkdir -p "$work/libs/$(dirname "$path")"
    cp "$sdk/libs/$path.flex" "$work/libs/$path.flex"
done
# Browser decisions are the same integer expressions as the verified code.
sed 's/^fn /export function /' "$work/libs/monolith/sync-decisions.flex" > "$work/browser.js"
if ! cmp -s "$work/browser.js" "$sdk/libs/monolith/sync-decisions.js"; then
    echo "Regenerate monolith/sync-decisions.js from sync-decisions.flex" >&2
    exit 1
fi
# The schema expander cannot parse inline contracts. Enable verifier-only
# annotations, never substitute any of the executable statements.
for path in auth/syntax mcp/access; do
    sed -E 's#^([[:space:]]*)//% ((requires|reads|modifies|ensures|invariant|decreases) )#\1\2#' \
        "$sdk/libs/$path.flex" > "$work/libs/$path.flex"
done
for path in "$work/proofs"/*.flex; do
    printf 'import "proofs/%s";\n' "$(basename "$path")"
done > "$work/bundle.flex"
if ! "$compiler" verify "$work/bundle.flex" --defer-memory-aliases --no-trusted > "$work/report" 2>&1; then
    cat "$work/report" >&2
    exit 1
fi
cat "$work/report"
grep -Eq '^Verified roots: ([1-9][0-9]*)/\1; trusted external assumptions: none$' "$work/report"
grep -qx 'RESULT auth_credential_prefix' "$work/report"
grep -qx 'RESULT mcp_first_allowed' "$work/report"

# Require every contract and coverage of each production policy function.
awk '
    /^fn / && FILENAME ~ /\/libs\// {split($2, p, "("); functions[p[1]] = 1}
    /^(spec )?fn / && FILENAME ~ /\/proofs\// {split($1 == "fn" ? $2 : $3, p, "("); roots[p[1]] = 1}
    /^RESULT / {delete roots[$2]}
    /checked call closure:/ {for (i = 4; i <= NF; i++) delete functions[$i]}
    END {
        for (f in roots) {print "Missing proof root", f; failed = 1}
        for (f in functions) {print "Unchecked production function", f; failed = 1}
        exit failed
    }
' "$work"/libs/*/*.flex "$work"/proofs/*.flex "$work/report"

# Mutate one production guard at a time in the scratch SDK. The original
# contract must fail with a replay on that exact function, never a parse
# error, missing import, solver timeout, or unrelated failing property.
negative() {
    module=$1
    target=$2
    path=$3
    function_name=$4
    source="$work/libs/$path.flex"
    cp "$source" "$work/clean"
    sed "$5" "$work/clean" > "$source"
    if cmp -s "$work/clean" "$source"; then
        echo "Mutation missed $function_name" >&2
        exit 1
    fi
    awk -v target="$target" '
        BEGIN {RS = ""; ORS = "\n\n"}
        /import "/ || /global / || /spec fn / || index($0, "fn " target "(") {print}
    ' "$work/proofs/$module.flex" > "$work/negative.flex"
    if [ "$target" = "$function_name" ]; then
        # The scanner itself carries the loop contract.
        replay="^  concrete replay: call $function_name( |$)"
    else
        # Other production checks may appear before the mutated call.
        replay="^  concrete replay: call $target( .*)? call $function_name( |$)"
    fi
    if "$compiler" verify "$work/negative.flex" --defer-memory-aliases --no-trusted > "$work/broken" 2>&1 ||
        ! grep -Eq "$replay" "$work/broken"; then
        cat "$work/broken" >&2
        echo "Expected a replayed counterexample for $function_name" >&2
        exit 1
    fi
    mv "$work/clean" "$source"
    echo "Rejected mutation in $function_name"
}
negative credentials auth_credential_prefix auth/syntax auth_credential_prefix 's/let i = 0;/let i = 1;/'
negative access mcp_first_allowed mcp/access mcp_first_allowed 's/let i = 0;/let i = 1;/'
negative access check_granted_scheme mcp/access mcp_granted_scheme 's/if choice == count { return -1; }/if choice == count { return count; }/'
negative challenges check_challenge auth/one-use auth_consume_challenge 's/store64(slot, 0)/store64(slot, expires)/'
negative counters check_rate_take auth/counters auth_rate_take 's/load64(p) + 1/load64(p) + 2/'
negative auth check_session auth/policy auth_session 's/!session || api_key || actor/!session || actor/'
negative auth check_passkeys auth/policy auth_passkeys 's/!enrolling \&\& target/target/'
negative auth check_live auth/policy auth_live 's/expires > now/expires >= now/'
negative auth check_source auth/policy auth_source 's/if has_header {/if has_header \&\& bearer_ok {/'
negative auth check_rate_allowed auth/policy auth_rate_allowed 's/count < limit/count <= limit/'
negative auth check_passkey_counter auth/policy auth_passkey_counter 's/current > previous/current >= previous/'
negative auth check_passkey_flags auth/policy auth_passkey_flags 's/ || !(flags \& 1)//'
negative oauth check_phase oauth/policy oauth_phase 's/!live || consumed || !local_resource/!live || !local_resource/'
negative oauth check_consent oauth/policy oauth_consent_bound 's/same_session \&\& csrf_ok \&\& registered/same_session \&\& registered/'
negative oauth check_exchange oauth/policy oauth_exchange 's/resource_ok \&\& pkce_ok/resource_ok/'
negative oauth check_refresh_allowed oauth/policy oauth_refresh_allowed 's/configured \&\& allow_refresh == 1/configured/'
negative oauth check_refresh_deadline oauth/policy oauth_refresh_deadline 's/return previous;/return auth_deadline(now, lifetime);/'
negative oauth check_refresh oauth/policy oauth_refresh 's/if used { return -1;/if used { return 1;/'
negative oauth check_redirect_transport oauth/policy oauth_redirect_transport 's/http \&\& loopback/http/'
negative mcp check_envelope mcp/policy mcp_envelope 's/id_size <= 1024/id_size <= 1025/'
negative mcp check_allows mcp/policy mcp_allows 's/(!required \&\& !open)/0/'
negative mcp check_selection mcp/policy mcp_select 's/if !mcp_allows(available, selection, 0)/if 0/'
negative mcp check_range mcp/policy mcp_range 's/n <= exclusive/n < exclusive/'
negative budget check_charge http/budget hs_charge 's/if buffer <= 0/if buffer < 0/'
negative budget check_release http/budget http_release 's/used - size/used + size/'
negative http check_framing http/server-policy http_framing 's/if seen \& 2 {/if 0 {/'
negative http check_body_status http/server-policy http_body_status 's/body > limit/body >= limit/'
negative http check_reserve http/server-policy http_can_reserve 's/size <= budget - used/size <= budget/'
negative monolith check_web_guard monolith/request-policy web_access_status 's/!same || cross/!same/'
negative monolith check_form_capacity monolith/request-policy web_field_room 's/count < 64/count <= 64/'
negative permissions check_web_authorize monolith/permission-policy web_authorize 's/guard > 5/guard > 6/'
negative permissions check_web_authorize monolith/permission-policy web_authorize 's/if required { return 403; }/if 0 { return 403; }/'
negative permissions check_web_handler monolith/permission-policy web_permitted_handler 's/status == 200/status != 401/'
negative permissions check_web_subject monolith/permission-policy web_bind_subject 's/store64(subject + 32, granted);/store64(subject + 32, is_admin);/'
negative permissions check_web_registered monolith/permission-policy web_registered_status 's/if load64(subject) != table/if 0/'
negative permissions check_web_authorize monolith/permission-policy web_authorize 's/required \&\& !web_require_scope/0 \&\& !web_require_scope/'
negative permissions check_web_admin_browser monolith/permission-policy web_authorize 's/guard == 3 || guard == 5/guard == 3/'
negative permissions check_web_acl monolith/permission-policy web_require_acl 's/resource == target/1/'
negative permissions check_web_acl monolith/permission-policy web_require_role 's/role <= highest/1/'
negative encoding check_unreserved encoding/alphabet enc_unreserved 's/c == 126/c == 127/'
negative page check_page_skip datetime/page dt_record_match 's/skip - 1/skip + 1/'
negative datetime check_invalid_window datetime/math dt_clip_ms 's/!dt_valid(from) || !dt_valid(to)/!dt_valid(from)/'
negative calendar check_normalized_millis datetime/math dt_fraction 's/1000 + remainder/999 + remainder/'

negative sync check_sync_accept monolith/sync-decisions mono_sync_accept 's/online || mode >= 2/online || mode >= 1/'
negative sync check_sync_visible monolith/sync-decisions mono_sync_visible 's/blocked || failed/blocked/'
negative sync check_sync_visible monolith/sync-decisions mono_sync_visible 's/ || missing//'
negative sync check_sync_identity monolith/sync-decisions mono_sync_identity 's/!account || //'
negative sync check_sync_identity monolith/sync-decisions mono_sync_identity 's/ || !client//'
negative sync check_sync_ready monolith/sync-decisions mono_sync_ready 's/ || unresolved//'
negative sync check_sync_attempt monolith/sync-decisions mono_sync_attempt 's/if (saved) { return 2; }/if (saved) { return 1; }/'
negative sync check_sync_ack monolith/sync-decisions mono_sync_ack 's/ || !matching//'
negative sync check_sync_ack monolith/sync-decisions mono_sync_ack 's/if (!active || !attempted/if (!attempted/'
negative sync check_sync_reference monolith/sync-decisions mono_sync_reference 's/if (attempted || !sameResource/if (!sameResource/'
negative sync check_sync_reference monolith/sync-decisions mono_sync_reference 's/ || !sameResource ||/ ||/'
negative sync check_sync_link monolith/sync-decisions mono_sync_link 's/ || !sameOperation//'
negative sync check_sync_rebase monolith/sync-decisions mono_sync_rebase 's/attempted || !sameResource || based/!sameResource || based/'
negative sync check_sync_rebase monolith/sync-decisions mono_sync_rebase 's/!sameResource || based/based/'
negative sync check_sync_rebase monolith/sync-decisions mono_sync_rebase 's/ || based || !matches/ || !matches/'
negative sync check_sync_rebase monolith/sync-decisions mono_sync_rebase 's/ || !matches)/)/'
negative sync check_sync_rebase monolith/sync-decisions mono_sync_rebase 's/ || target != changed//'
negative sync check_sync_rebase monolith/sync-decisions mono_sync_rebase 's/target <= 0/target < 0/'
negative sync check_sync_refresh monolith/sync-decisions mono_sync_refresh 's/ || !sameRevision//'
negative sync check_sync_refresh monolith/sync-decisions mono_sync_refresh 's/ || pending != 0//'
negative sync check_sync_release monolith/sync-decisions mono_sync_release 's/phase == 0/phase <= 0/'
negative sync check_sync_release monolith/sync-decisions mono_sync_release 's/ || !sameEpoch//'
negative sync check_sync_action monolith/sync-policy mono_sync_action 's/if !current { return -1; }/if !current { return 1; }/'
negative sync check_sync_action monolith/sync-policy mono_sync_action 's/if !identical { return -1; }/if !identical { return 0; }/'
negative sync check_sync_action monolith/sync-policy mono_sync_action 's/if !recorded/if 1/'
negative sync check_sync_owner monolith/sync-policy mono_sync_owner 's/ \&\& actor == owner//'
negative sync check_sync_owner monolith/sync-policy mono_sync_owner 's/ \&\& same_client;//;s/== owner$/== owner;/'
negative sync check_sync_readable monolith/sync-policy mono_sync_readable 's/(snapshot == 1 \&\& current == 1)/(snapshot == 1)/'
negative sync check_sync_version monolith/sync-policy mono_sync_version 's/!related || //'
negative sync check_sync_room monolith/sync-policy mono_sync_room 's/count < 10000/count <= 10000/'
negative sync check_sync_charge monolith/sync-policy mono_sync_charge 's/size > 261888/size > 261889/'
negative sync check_sync_can_stage monolith/sync-policy mono_sync_can_stage 's/ \&\& before == current//'
negative sync check_sync_advance monolith/sync-policy mono_sync_advance 's/previous >= proposed/previous > proposed/'
negative sync check_sync_advance monolith/sync-policy mono_sync_advance 's/previous >= ceiling/previous > ceiling/'
negative sync check_sync_local monolith/sync-policy mono_sync_local 's/local < 0/local <= 0/'
negative sync check_sync_bind monolith/sync-policy mono_sync_bind 's/+ 72, fingerprint/+ 72, resource/'
negative sync check_sync_claim monolith/sync-policy mono_sync_claim 's/store64(ticket + 88, 0)/store64(ticket + 88, 1)/'

sh "$sdk/scripts/verify-sync-models.sh" "$compiler"

# Exercise compiled, unannotated production functions over the entire
# credential byte/position domain, calendar days and Base64url sizes.
FLEXSCRIPT_LIB="$sdk/libs" "$compiler" "$sdk/tests/web-services/exhaustive.flex" -o "$work/exhaustive"
"$work/exhaustive"
