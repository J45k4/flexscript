// One state per run. No timers, I/O, credentials, tool execution or global
// current session. Save the result of agent_next before performing its effect.
import "restore.flex";

fn agl_begin(options,history,tokens) {
    let seen=j_array();if !agl_seed(options,history,seen,0) {return 0;}
    let s=j_object();agj_set(s,"version",agj_num(1));agj_set(s,"options",agj_copy(options));
    agj_set(s,"history",history);agj_set(s,"seen",seen);
    agj_set(s,"round",agj_num(0));agj_set(s,"seq",agj_num(0));
    agj_set(s,"budget",agj_num(agl_limit(options,"max_rounds",16)));
    agj_set(s,"compacted_round",agj_num(-1));agj_set(s,"compacted_calls",agj_num(0));
    agj_set(s,"pending",agj_null());
    if tokens<0 {tokens=agl_base_cost(options)+agl_costs(history);}
    agj_set(s,"tokens",agj_num(tokens));
    agj_put(s,"phase","ready");return s;
}
fn agent_start(options,history) {
    if agent_options_error(options) || agj_kind(history)!=3 {return 0;}
    return agl_begin(options,agj_copy(history),-1);
}
fn agl_same_scope(a,b) {
    return agj_is(a,"scope",agent_text(b,"scope")) && agj_is(a,"protocol",agent_text(b,"protocol")) &&
           agj_is(a,"model",agent_text(b,"model"));
}
// A host must explicitly rebuild portable messages on a change of identity.
fn agent_followup(previous,options,input) {
    let old=agj_get(previous,"options");
    if !agj_is(previous,"phase","done") || agent_options_error(options) || !agl_same_scope(old,options) ||
       agj_is(old,"run_id",agent_text(options,"run_id")) || agj_kind(input)!=3 {return 0;}
    let history=agj_copy(j_get(previous,"history"));agj_append_all(history,input);
    let tokens=agent_number(previous,"tokens");
    if !agj_is(old,"instructions",agent_text(options,"instructions")) ||
       !agj_equal(agj_get(old,"tools"),agj_get(options,"tools")) {
        tokens=tokens-agl_base_cost(old);if tokens<0 {tokens=0;}
        tokens=tokens+agl_base_cost(options);
    }
    return agl_begin(options,history,tokens+agl_costs(input));
}
fn agl_current(s) {
    let p=agj_get(s,"pending");let calls=agj_get(p,"calls");let index=agj_count(agj_get(p,"results"));
    if agj_kind(calls)!=3 {return 0;}
    return agj_at(agj_items(calls),index);
}
fn agl_inflight(phase) {
    return agj_eq(phase,"model") || agj_eq(phase,"compact") || agj_eq(phase,"tool");
}
fn agl_ticket(s,kind) {
    let cmd=j_object();agj_put(cmd,"kind",kind);
    agj_put(cmd,"run_id",agent_text(j_get(s,"options"),"run_id"));
    agj_put(cmd,"scope",agent_text(j_get(s,"options"),"scope"));
    agj_set(cmd,"seq",agj_num(agent_number(s,"seq")));return cmd;
}
fn agl_matches(s,cmd) {
    let phase=agent_text(s,"phase");if agj_eq(phase,"uncertain") {phase="tool";}
    if !agl_inflight(phase) || !agj_is(cmd,"run_id",agent_text(agj_get(s,"options"),"run_id")) ||
       !agj_is(cmd,"scope",agent_text(agj_get(s,"options"),"scope")) ||
       agent_number(cmd,"seq")!=agent_number(s,"seq") {return 0;}
    if !agj_is(cmd,"kind",phase) && !((agj_is(cmd,"kind","pending") || agj_is(cmd,"kind","uncertain")) &&
       agj_is(cmd,"operation",phase)) {return 0;}
    return !agj_eq(phase,"tool") || agj_is(cmd,"call_id",agent_text(agl_current(s),"call_id"));
}
fn agl_can_compact(s) {
    return !agl_chat(j_get(s,"options")) && agent_number(s,"compacted_round")!=agent_number(s,"round");
}
// Claim a single effect. Repeated polls, including after a restart, return a
// correlation ticket only. They never hand out the same work a second time.
fn agent_claim(s) {
    if agj_kind(s)!=4 {return 0;}
    let phase=agent_text(s,"phase");let o=j_get(s,"options");
    if agl_inflight(phase) || agj_eq(phase,"uncertain") {
        let kind="pending";
        if agj_eq(phase,"uncertain") {kind=phase;phase="tool";}
        let wait=agl_ticket(s,kind);agj_put(wait,"operation",phase);
        if agj_eq(phase,"tool") {agj_put(wait,"call_id",agent_text(agl_current(s),"call_id"));}
        if agj_len(agent_text(s,"error")) {agj_put(wait,"error",agent_text(s,"error"));}
        return wait;
    }
    if agj_eq(phase,"ready") {
        let budget=agent_number(s,"budget");let at=agent_number(o,"compact_at");
        if budget && agent_number(s,"round")>=budget {phase="limit";agj_put(s,"phase",phase);}
        else if at && agent_number(s,"tokens")>=at && agl_can_compact(s) {phase="compact_ready";}
    }
    if agj_eq(phase,"ready") || agj_eq(phase,"compact_ready") || agj_eq(phase,"tools") {
        let kind="model";if agj_eq(phase,"tools") {kind="tool";}
        if agj_eq(phase,"compact_ready") {kind="compact";}
        agj_set(s,"seq",agj_num(agent_number(s,"seq")+1));agj_put(s,"phase",kind);
        let cmd=agl_ticket(s,kind);
        if agj_eq(kind,"tool") {
            let call=agl_current(s);
            agj_put(cmd,"call_id",agent_text(call,"call_id"));agj_put(cmd,"type",agent_text(call,"type"));
            agj_put(cmd,"name",agent_text(call,"name"));agj_put(cmd,"input",agent_text(call,"input"));
        }
        return cmd;
    }
    let out=agl_ticket(s,phase);
    if agj_eq(phase,"done") {agj_put(out,"answer",agent_text(s,"answer"));}
    if agj_len(agent_text(s,"error")) {agj_put(out,"error",agent_text(s,"error"));}
    return out;
}
// A host with its own request projection can use agent_claim directly and
// avoid copying an entire conversation into an unused request body.
fn agent_next(s) {
    let cmd=agent_claim(s);
    if agj_is(cmd,"kind","model") || agj_is(cmd,"kind","compact") {
        agj_set(cmd,"request",agl_request(s,agj_is(cmd,"kind","compact")));
    }
    return cmd;
}

// Some hosts retain a token-bounded prefix, truncated text or localized
// attachment references. Accept only user messages and one final checkpoint.
fn agent_compact_result(s,cmd,history) {
    if !agj_is(s,"phase","compact") || !agl_matches(s,cmd) {return "Stale compaction result.";}
    if agj_count(history)<1 || !agl_seed(j_get(s,"options"),history,j_array(),1) {
        return "Invalid compacted history.";
    }
    let list=agj_items(history);
    if !agj_is(agj_at(list,load64(list)-1),"type","compaction") {return "Expected a final checkpoint.";}
    return agl_replace_history(s,agj_copy(history));
}

// Event handlers return zero on success or an error string. Rejected input
// leaves state untouched so the caller can explicitly fail the active effect.
fn agent_reply(s,cmd,raw) {
    if !agl_matches(s,cmd) {return "Stale model reply.";}
    if agj_is(s,"phase","compact") {return agl_compacted(s,raw);}
    if !agj_is(s,"phase","model") {return "No model reply is pending.";}
    let reply=j_object();let error=agl_decode(j_get(s,"options"),raw,j_get(s,"seen"),reply);
    if error {return error;}
    agl_account(s,reply);agj_set(s,"round",agj_num(agent_number(s,"round")+1));
    agj_put(s,"progress",agent_text(reply,"progress"));
    let calls=j_get(reply,"calls");
    if agj_count(calls) {
        agl_remember(j_get(s,"seen"),calls);agj_set(reply,"results",j_array());
        agj_set(s,"pending",reply);agj_put(s,"phase","tools");
    }else {
        agj_append_all(j_get(s,"history"),j_get(reply,"items"));
        let answer=agent_text(reply,"answer");
        if agj_word(answer) {agj_put(s,"answer",answer);agj_put(s,"phase","done");}
        else {agj_put(s,"phase","ready");}
    }
    return 0;
}
fn agent_result(s,cmd,text) {
    if !agl_matches(s,cmd) || !(agj_is(s,"phase","tool") || agj_is(s,"phase","uncertain")) {
        return "Stale tool result.";
    }
    if !text {return "Expected tool output text.";}
    let p=j_get(s,"pending");let results=j_get(p,"results");
    let result=agl_result_item(j_get(s,"options"),agl_current(s),text);
    agj_push(results,result);agj_set(s,"tokens",agj_num(agent_number(s,"tokens")+agl_cost(result)));
    agj_put(s,"error","");
    if agj_count(results)<agj_count(j_get(p,"calls")) {agj_put(s,"phase","tools");return 0;}
    let history=j_get(s,"history");agj_append_all(history,j_get(p,"items"));agj_append_all(history,results);
    agj_set(s,"pending",agj_null());agj_put(s,"phase","ready");return 0;
}
fn agent_fail(s,cmd,reason) {
    if !agl_matches(s,cmd) || agj_is(s,"phase","uncertain") {return "No matching active effect.";}
    if !reason || !agj_word(reason) {return "Expected a failure reason.";}
    agj_put(s,"error",reason);agj_put(s,"failed_operation",agent_text(s,"phase"));
    if agj_is(s,"phase","tool") {agj_put(s,"phase","uncertain");}
    else {agj_put(s,"phase","failed");}
    return 0;
}
fn agent_retry(s) {
    if !agj_is(s,"phase","failed") {return "Only a failed model or compaction request can be retried.";}
    let phase="ready";
    if agj_is(s,"failed_operation","compact") {phase="compact_ready";}
    else if !agj_is(s,"failed_operation","model") {return "Unknown failed operation.";}
    agj_put(s,"phase",phase);agj_put(s,"error","");return 0;
}
fn agent_cancel(s,reason) {
    if agj_kind(s)!=4 {return "Expected an agent state.";}
    if agj_is(s,"phase","done") || agj_is(s,"phase","cancelled") {return "Run already ended.";}
    if !reason {reason="Cancelled.";}
    agj_put(s,"error",reason);agj_put(s,"phase","cancelled");return 0;
}
fn agent_extend(s,rounds) {
    let budget=agent_number(s,"budget");
    if !agj_is(s,"phase","limit") || rounds<=0 || rounds>1000000000-budget {
        return "Expected an exhausted run and a positive round extension.";
    }
    agj_set(s,"budget",agj_num(budget+rounds));agj_put(s,"phase","ready");return 0;
}
fn agent_set_tokens(s,tokens) {
    if !agj_is(s,"phase","ready") || tokens<0 || tokens>1000000000 {return "Invalid context update.";}
    agj_set(s,"tokens",agj_num(tokens));return 0;
}
// After a provider context rejection, recover once at the same model round.
// A null ticket instead requests manual compaction between effects.
fn agent_compact(s,cmd) {
    if cmd {
        if !agj_is(s,"phase","model") || !agl_matches(s,cmd) {return "Stale context rejection.";}
    }else if !agj_is(s,"phase","ready") {return "Cannot compact during an active effect.";}
    if !agl_can_compact(s) {return "Compaction is unavailable or already used this round.";}
    agj_put(s,"phase","compact_ready");return 0;
}
