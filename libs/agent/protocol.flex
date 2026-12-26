// Completed Responses and Chat Completions replies share a single internal
// call shape. Keep the original provider items for stateless continuation.
import "common.flex";

fn agl_completed(item) {
    return agj_kind(agj_get(item,"status"))<=0 || agj_is(item,"status","completed");
}
fn agl_response(raw) {
    if agj_is(raw,"type","response.completed") {raw=agj_get(raw,"response");}
    if !agj_is(raw,"status","completed") || agj_kind(agj_get(raw,"output"))!=3 {return 0;}
    return raw;
}
fn agl_call(o,item) {
    let kind="function";let id=agent_text(item,"call_id");
    if !agl_completed(item) {return 0;}
    if agl_chat(o) {
        if !agj_is(item,"type","function") {return 0;}
        id=agent_text(item,"id");item=agj_get(item,"function");
    }else if agj_is(item,"type","custom_tool_call") {kind="custom";}
    else if !agj_is(item,"type","function_call") {return 0;}
    let name=agent_text(item,"name");let input=agent_text(item,"arguments");
    if agj_eq(kind,"custom") {
        // Raw text may be empty. A host can reject it as a tool result so
        // the model gets a chance to correct the input on the next round.
        if agj_kind(agj_get(item,"input"))!=2 {return 0;}
        input=agent_text(item,"input");
    }else if !agj_word(input) {return 0;}
    if !agj_id(id) || !agj_id(name) {return 0;}
    let call=j_object();agj_put(call,"type",kind);agj_put(call,"call_id",id);
    agj_put(call,"name",name);agj_put(call,"input",input);return call;
}
fn agl_calls_ok(o,seen,calls) {
    let v=agj_items(calls);let i=0;
    if load64(v)>agl_limit(o,"max_calls",1) {return "Too many tool calls in one reply.";}
    while i<load64(v) {
        let c=agj_at(v,i);let id=agent_text(c,"call_id");
        if !agl_offered(o,agent_text(c,"type"),agent_text(c,"name")) {return "Tool was not offered.";}
        if agj_contains(seen,id) {return "Repeated tool call ID.";}
        let k=0;
        while k<i {
            if agj_is(agj_at(v,k),"call_id",id) {return "Repeated tool call ID.";}
            k=k+1;
        }
        i=i+1;
    }
    return 0;
}
fn agl_message_text(item) {
    let parts=agj_get(item,"content");
    if !agj_is(item,"role","assistant") {return 0;}
    // Transport adapters may have already verified and flattened the parts
    // into the role/content representation used in their replay history.
    if !agj_get(item,"type") && agj_kind(parts)==2 {return j_value(parts);}
    if agj_kind(parts)!=3 {return 0;}
    let b=agj_buf();let v=agj_items(parts);let i=0;
    while i<load64(v) {
        let part=agj_at(v,i);let text=0;
        if agj_is(part,"type","output_text") {text=agj_get(part,"text");}
        else if agj_is(part,"type","refusal") {text=agj_get(part,"refusal");}
        if agj_kind(text)!=2 {return 0;}
        agj_write(b,j_value(text));i=i+1;
    }
    return agj_data(b);
}
fn agl_read_responses(o,raw,reply) {
    let output=j_get(raw,"output");let v=agj_items(output);let i=0;
    let calls=j_get(reply,"calls");let progress=agj_buf();let answer=agj_buf();
    while i<load64(v) {
        let item=agj_at(v,i);
        if !agl_completed(item) {return "Incomplete Responses output item.";}
        if agj_is(item,"type","message") || (!agj_get(item,"type") && agj_is(item,"role","assistant")) {
            if agj_kind(agj_get(item,"tool_calls"))>0 {return "Expected separate Responses tool items.";}
            let text=agl_message_text(item);if !text {return "Invalid assistant content.";}
            if agj_is(item,"phase","commentary") {agj_join(progress,text);}
            else if agj_kind(agj_get(item,"phase"))<=0 || agj_is(item,"phase","final_answer") {
                agj_join(answer,text);
            }else {return "Unknown assistant phase.";}
        }else if !agj_is(item,"type","reasoning") {
            if agj_count(calls)>=agl_limit(o,"max_calls",1) {return "Too many tool calls in one reply.";}
            let call=agl_call(o,item);if !call {return "Invalid Responses tool call or output item.";}
            agj_push(calls,call);
        }
        i=i+1;
    }
    if agj_count(calls) {agj_join(progress,agj_data(answer));answer=agj_buf();}
    agj_put(reply,"progress",agj_data(progress));agj_put(reply,"answer",agj_data(answer));
    agj_set(reply,"items",agj_copy(output));return 0;
}
fn agl_read_chat(o,raw,reply) {
    let choices=agj_get(raw,"choices");
    if agj_count(choices)!=1 {return "Expected one chat completion.";}
    let choice=agj_at(agj_items(choices),0);let item=agj_get(choice,"message");
    if !agj_is(item,"role","assistant") {return "Expected an assistant message.";}
    if !agl_completed(item) || (agj_len(agent_text(item,"type")) && !agj_is(item,"type","message")) ||
       agj_kind(agj_get(item,"function_call"))>0 {return "Unsupported or incomplete chat message.";}
    let calls=agj_get(item,"tool_calls");let out=j_get(reply,"calls");
    if agj_kind(calls)>0 {
        if agj_kind(calls)!=3 {return "Invalid chat tool calls.";}
        let v=agj_items(calls);let i=0;
        if load64(v)>agl_limit(o,"max_calls",1) {return "Too many tool calls in one reply.";}
        while i<load64(v) {
            let call=agl_call(o,agj_at(v,i));if !call {return "Invalid chat tool call.";}
            agj_push(out,call);i=i+1;
        }
    }
    let finish="stop";let field="answer";
    if agj_count(out) {finish="tool_calls";field="progress";}
    if agj_get(choice,"finish_reason") && !agj_is(choice,"finish_reason",finish) {
        return "Chat completion stopped early or has inconsistent tool calls.";
    }
    if agj_kind(agj_get(item,"content"))>0 && agj_kind(agj_get(item,"content"))!=2 {
        return "Invalid chat assistant content.";
    }
    let text=agent_text(item,"content");if !agj_word(text) {text=agent_text(item,"refusal");}
    agj_put(reply,field,text);let items=j_array();agj_push(items,agj_copy(item));
    agj_set(reply,"items",items);return 0;
}
fn agl_decode(o,raw,seen,reply) {
    agj_set(reply,"calls",j_array());let error=0;
    if agl_chat(o) {error=agl_read_chat(o,raw,reply);}
    else {
        raw=agl_response(raw);if !raw {return "Expected a completed Responses reply.";}
        error=agl_read_responses(o,raw,reply);
    }
    if error {return error;}
    let calls=j_get(reply,"calls");
    if !agj_count(calls) && !agj_word(agent_text(reply,"answer")) && !agj_word(agent_text(reply,"progress")) {
        return "Empty model reply.";
    }
    let usage=agj_get(raw,"usage");
    if agj_kind(usage)>0 {
        if !agl_range(usage,"total_tokens",0,1000000000) || agj_kind(usage)!=4 {return "Invalid token usage.";}
        agj_set(reply,"usage",agj_copy(usage));
    }
    return agl_calls_ok(o,seen,calls);
}
fn agl_result_item(o,call,text) {
    let id=agent_text(call,"call_id");
    if agl_chat(o) {
        let item=agent_message("tool",text);agj_put(item,"tool_call_id",id);return item;
    }
    let type="function_call_output";if agj_is(call,"type","custom") {type="custom_tool_call_output";}
    let item=j_object();agj_put(item,"type",type);agj_put(item,"call_id",id);
    agj_put(item,"output",text);return item;
}
