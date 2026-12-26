// Validate a decoded checkpoint from trusted host storage, including the
// in-flight batch. The live host still owns authorization and journal lookup.
import "context.flex";

fn agl_batch_valid(o,p,seen) {
    let items=agj_get(p,"items");let calls=agj_get(p,"calls");let results=agj_get(p,"results");
    if agj_count(items)<1 || agj_count(calls)<1 || agj_count(results)<0 ||
       agj_count(results)>=agj_count(calls) {return 0;}
    // Re-derive names, arguments and IDs from the original provider items.
    let raw=j_object();
    if agl_chat(o) {
        if agj_count(items)!=1 {return 0;}
        let choice=j_object();agj_set(choice,"message",agj_copy(agj_at(agj_items(items),0)));
        let choices=j_array();agj_push(choices,choice);agj_set(raw,"choices",choices);
    }else {
        agj_put(raw,"status","completed");agj_set(raw,"output",agj_copy(items));
    }
    let reply=j_object();
    if agl_decode(o,raw,seen,reply) || !agj_equal(calls,j_get(reply,"calls")) {return 0;}
    let v=agj_items(results);let list=agj_items(calls);let i=0;
    while i<load64(v) {
        let r=agj_at(v,i);let field="output";if agl_chat(o) {field="content";}
        let expected=agl_result_item(o,agj_at(list,i),agent_text(r,field));
        if !agj_equal(expected,r) {return 0;}
        i=i+1;
    }
    agl_remember(seen,calls);return 1;
}
// Compacted items cannot be re-derived from the remaining history. Restore
// exactly that prefix, then verify every subsequent ID against actual calls.
fn agl_restore_ids(s,seen) {
    let saved=agj_get(s,"seen");let count=agent_number(s,"compacted_calls");
    if agj_kind(agj_get(s,"compacted_calls"))!=1 || count<0 || count>agj_count(saved) ||
       (count && agent_number(s,"compacted_round")<0) {return 0;}
    let ids=agj_items(saved);let i=0;
    while i<count {
        let id=agj_at(ids,i);
        if agj_kind(id)!=2 || !agj_id(j_value(id)) || agj_contains(seen,j_value(id)) {return 0;}
        agj_push(seen,agj_copy(id));i=i+1;
    }
    return 1;
}
fn agent_restore(options,s) {
    if agent_number(s,"version")!=1 || agent_options_error(options) ||
       !agj_equal(options,agj_get(s,"options")) {return 0;}
    let phase=agent_text(s,"phase");let round=agent_number(s,"round");let seq=agent_number(s,"seq");
    let budget=agent_number(s,"budget");let compacted=agent_number(s,"compacted_round");
    let initial=agl_limit(options,"max_rounds",16);
    if agj_kind(agj_get(s,"round"))!=1 || agj_kind(agj_get(s,"seq"))!=1 ||
       agj_kind(agj_get(s,"budget"))!=1 || agj_kind(agj_get(s,"compacted_round"))!=1 ||
       agj_kind(agj_get(s,"tokens"))!=1 || agent_number(s,"tokens")<0 || round<0 || seq<round ||
       seq==9223372036854775807 || compacted< -1 || compacted>round || budget<initial || budget>1000000000 ||
       (!initial && budget) || (budget && round>budget) {return 0;}
    let batch=agj_eq(phase,"tools") || agj_eq(phase,"tool") || agj_eq(phase,"uncertain");
    let cancelled=agj_eq(phase,"cancelled");let model=agj_eq(phase,"model");
    let compact=agj_eq(phase,"compact") || agj_eq(phase,"compact_ready");
    if !batch && !cancelled && !model && !compact && !agj_eq(phase,"ready") &&
       !agj_eq(phase,"limit") && !agj_eq(phase,"done") && !agj_eq(phase,"failed") {return 0;}
    if agj_eq(phase,"failed") {
        if !agj_word(agent_text(s,"error")) || seq<=round {return 0;}
        model=agj_is(s,"failed_operation","model");compact=agj_is(s,"failed_operation","compact");
        if !model && !compact {return 0;}
    }
    if (model && budget && round==budget) || (compact && (agl_chat(options) || round==compacted)) ||
       (agj_eq(phase,"uncertain") && (!agj_is(s,"failed_operation","tool") || !agj_word(agent_text(s,"error")))) ||
       (agj_eq(phase,"limit") && (!budget || budget!=round)) ||
       (agj_eq(phase,"done") && (!round || !agj_word(agent_text(s,"answer")))) ||
       ((model || agj_eq(phase,"compact")) && seq<=round) {return 0;}
    let seen=j_array();
    if !agl_restore_ids(s,seen) || !agl_seed(options,agj_get(s,"history"),seen,compacted>=0) {return 0;}
    let p=agj_get(s,"pending");
    if batch || (cancelled && agj_kind(p)==4) {
        if !round || !agl_batch_valid(options,p,seen) {return 0;}
        let claimed=agj_eq(phase,"tool") || agj_eq(phase,"uncertain");
        if seq-round<agj_count(j_get(p,"results"))+claimed {return 0;}
    }else if agj_kind(p)!=0 {return 0;}
    if !agj_equal(j_get(s,"seen"),seen) {return 0;}
    return s;
}
