import "protocol.flex";

// Only complete provider turns appear in history. A batch in progress lives
// in state.pending. The separate call ID ledger survives history compaction.
fn agl_remember(seen,calls) {
    let v=agj_items(calls);let i=0;
    while i<load64(v) {
        agj_push(seen,agj_str(agent_text(agj_at(v,i),"call_id")));i=i+1;
    }
    return 0;
}
fn agl_seed_call(o,item,seen,queue) {
    let call=agl_call(o,item);if !call {return 0;}
    let id=agent_text(call,"call_id");if agj_contains(seen,id) {return 0;}
    agj_push(seen,agj_str(id));agj_push(queue,call);return 1;
}
fn agl_seed(o,history,seen,compacted) {
    if agj_kind(history)!=3 {return 0;}
    let v=agj_items(history);let i=0;let chat=agl_chat(o);
    let queue=j_array();let index=0;let calls=0;let need_checkpoint=compacted;
    while i<load64(v) {
        let item=agj_at(v,i);let type=agent_text(item,"type");let role=agent_text(item,"role");
        if !agl_completed(item) {return 0;}
        if need_checkpoint && !agl_user(item) && !agj_eq(type,"compaction") {return 0;}
        let result=agj_eq(type,"function_call_output") || agj_eq(type,"custom_tool_call_output");
        if chat {result=agj_eq(role,"tool");}
        if result {
            if !index {calls=agj_items(queue);}
            let c=agj_at(calls,index);if !c {return 0;}
            let key="call_id";let content="output";
            if chat {key="tool_call_id";content="content";}
            else if agj_eq(type,"custom_tool_call_output")!=agj_is(c,"type","custom") {return 0;}
            if !agj_is(c,"call_id",agent_text(item,key)) {return 0;}
            let k=agj_kind(agj_get(item,content));if k!=2 && k!=3 {return 0;}
            index=index+1;if index==load64(calls) {queue=j_array();index=0;}
        }else if !chat && (agj_eq(type,"custom_tool_call") || agj_eq(type,"function_call")) {
            if index || !agl_seed_call(o,item,seen,queue) {return 0;}
        }else if !chat && agj_eq(type,"reasoning") {
            if index {return 0;}
        }else if !chat && agj_eq(type,"compaction") {
            if agj_count(queue) || !agj_word(agent_text(item,"encrypted_content")) {return 0;}
            if compacted && !need_checkpoint {return 0;}
            need_checkpoint=0;
        }else {
            if (agj_count(queue) && (chat || index || !agj_eq(role,"assistant"))) ||
               (agj_len(type) && !agj_eq(type,"message")) {return 0;}
            if !agj_eq(role,"user") && !agj_eq(role,"assistant") && !agj_eq(role,"system") &&
               !agj_eq(role,"developer") {return 0;}
            let tools=agj_get(item,"tool_calls");
            if agj_kind(tools)>0 {
                if !chat || !agj_eq(role,"assistant") || agj_kind(tools)!=3 {return 0;}
                let list=agj_items(tools);let j=0;
                while j<load64(list) {
                    if !agl_seed_call(o,agj_at(list,j),seen,queue) {return 0;}
                    j=j+1;
                }
            }
            let k=agj_kind(agj_get(item,"content"));
            if k!=2 && k!=3 && !agj_count(queue) && !agj_word(agent_text(item,"refusal")) {return 0;}
        }
        i=i+1;
    }
    return !need_checkpoint && !agj_count(queue);
}
fn agl_request(s,compact) {
    let o=j_get(s,"options");let body=j_object();let history=j_get(s,"history");
    let instructions=agent_text(o,"instructions");agj_put(body,"model",agent_text(o,"model"));
    if agl_chat(o) {
        let messages=j_array();
        if agj_len(instructions) {agj_push(messages,agent_message("system",instructions));}
        agj_set(body,"messages",agj_append_all(messages,history));
    }else {
        let input=agj_copy(history);
        if compact {
            let trigger=j_object();agj_put(trigger,"type","compaction_trigger");agj_push(input,trigger);
        }
        if agj_len(instructions) {agj_put(body,"instructions",instructions);}
        let include=j_array();agj_push(include,agj_str("reasoning.encrypted_content"));
        agj_set(body,"input",input);agj_set(body,"store",agj_bool(0));agj_set(body,"include",include);
    }
    let tools=j_get(o,"tools");
    if agj_count(tools)>0 {
        agj_set(body,"tools",agj_copy(tools));agj_set(body,"parallel_tool_calls",agj_bool(0));
    }
    return body;
}

// Approximate unreported text only. Never count the byte length of opaque
// reasoning as tokens. Hosts can supply exact counts for images or checkpoints.
fn agl_cost(item) {
    if agj_is(item,"type","reasoning") || agj_is(item,"type","compaction") {return 0;}
    return (agj_len(agj_encode(item))+3)/4;
}
fn agl_costs(items) {
    let v=agj_items(items);let total=0;let i=0;
    while i<load64(v) {total=total+agl_cost(agj_at(v,i));i=i+1;}
    return total;
}
fn agl_base_cost(o) {
    let n=agj_len(agent_text(o,"instructions"));
    if agj_get(o,"tools") {n=n+agj_len(agj_encode(j_get(o,"tools")));}
    return (n+3)/4;
}
fn agl_account(s,reply) {
    let usage=j_get(reply,"usage");let tokens=0;
    if agj_get(usage,"total_tokens") {tokens=agent_number(usage,"total_tokens");}
    else {tokens=agent_number(s,"tokens")+agl_costs(j_get(reply,"items"));}
    if !usage {usage=agj_null();}
    agj_set(s,"usage",agj_copy(usage));agj_set(s,"tokens",agj_num(tokens));return 0;
}
fn agl_user(item) {
    return agj_is(item,"role","user") && (!agj_get(item,"type") || agj_is(item,"type","message")) &&
           !agj_get(item,"observation");
}
fn agl_compacted(s,raw) {
    let response=agl_response(raw);if !response {return "Expected completed compaction.";}
    let v=agj_items(j_get(response,"output"));let i=0;let checkpoint=0;
    while i<load64(v) {
        let item=agj_at(v,i);
        if !agl_completed(item) {return "Incomplete compaction item.";}
        if agj_is(item,"type","compaction") {
            if checkpoint || !agj_word(agent_text(item,"encrypted_content")) {return "Invalid compaction checkpoint.";}
            checkpoint=item;
        }else if !agj_is(item,"type","reasoning") && !agj_is(item,"type","message") {
            return "Unexpected item in compaction.";
        }
        i=i+1;
    }
    if !checkpoint {return "Missing compaction checkpoint.";}
    let o=j_get(s,"options");let left=agl_limit(o,"retain_bytes",64000);
    let old=agj_items(j_get(s,"history"));let start=load64(old);i=start;
    while i>0 {
        i=i-1;let item=agj_at(old,i);
        if agl_user(item) {
            let n=agj_len(agj_encode(item));
            if n>left {i=0;}else {left=left-n;start=i;}
        }
    }
    let next=j_array();i=start;
    while i<load64(old) {
        let item=agj_at(old,i);
        if agl_user(item) {agj_push(next,agj_copy(item));}
        i=i+1;
    }
    agj_push(next,agj_copy(checkpoint));
    return agl_replace_history(s,next);
}
fn agl_replace_history(s,next) {
    let o=j_get(s,"options");
    agj_set(s,"history",next);agj_set(s,"compacted_round",agj_num(agent_number(s,"round")));
    agj_set(s,"compacted_calls",agj_num(agj_count(j_get(s,"seen"))));
    agj_set(s,"tokens",agj_num(agl_base_cost(o)+agl_costs(next)));
    agj_set(s,"usage",agj_null());agj_put(s,"phase","ready");return 0;
}
