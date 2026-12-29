import "request.flex";

fn codex_delta_kind(c) {if !c {return 0;}return load64(c+208);}
fn codex_delta_text(c) {if !codex_delta_kind(c) {return 0;}return cx_event(c);}
fn cx_metadata(kind) {
    return agj_eq(kind,"codex.rate_limits") || agj_eq(kind,"codex.response.metadata") ||
           agj_eq(kind,"response.metadata") || agj_eq(kind,"responsesapi.websocket_timing");
}
fn cx_provider_error(c,event,kind) {
    let error=agj_get(event,"error");let response=agj_get(event,"response");
    if agj_kind(error)!=4 {error=agj_get(response,"error");}
    if agj_kind(error)!=4 {error=event;}
    let status=agent_number(event,"status");if !status {status=agent_number(event,"status_code");}
    if status==401 || status==403 || status==429 {return cx_status_error(c,status);}
    if agj_is(error,"code","context_length_exceeded") || agj_is(error,"type","context_length_exceeded") {
        return cx_fail(c,"context","Codex context length exceeded.");
    }
    if agj_is(error,"code","rate_limit_exceeded") || agj_is(error,"type","usage_limit_reached") {
        return cx_fail(c,"rate_limit","Codex usage limit reached.");
    }
    if agj_eq(kind,"response.incomplete") || agj_eq(kind,"response.cancelled") {
        return cx_fail(c,"incomplete","Codex generation did not complete.");
    }
    return cx_fail(c,"provider","Codex rejected the request.");
}
fn cx_delta(c,event,kind) {
    if agj_kind(agj_get(event,"delta"))!=2 {return cx_invalid(c);}
    let text=agent_text(event,"delta");let n=agj_len(text);
    if n>2097152 {return cx_invalid(c);}
    net_copy(cx_event(c),text,n+1);store64(c+208,kind);return 1;
}
fn cx_complete(c,s,event) {
    let error=agent_reply(s,agent_claim(s),event);
    if error {return cx_fail(c,"protocol",error);}
    if load64(c+80)==2 {
        net_copy(cx_previous(c),cx_id(c),net_length(cx_id(c))+1);
        store64(c+112,net_now());
    }else {cx_disconnect(c);}
    store64(c+32,0);return 2;
}
// Only the completed response can change the loop or make a tool runnable.
// A WebSocket generation must start with a new response.created identity.
fn codex_accept(c,s,event) {
    if !codex_busy(c) || !load64(c+200) {return -1;}
    store64(c+200,0);
    if !cx_matches(c,s) {return cx_fail(c,"stale","Codex command no longer matches the run.");}
    if agj_kind(event)!=4 {return cx_invalid(c);}
    let kind=agent_text(event,"type");let ws=load64(c+80)==2;
    if !ws && codex_status(c)!=200 {return cx_provider_error(c,event,kind);}
    if cx_metadata(kind) {return 0;}
    let response=agj_get(event,"response");let current=cx_id(c);let id=agent_text(response,"id");
    let ref=agent_text(event,"response_id");
    if (agj_get(response,"id") && !agj_id(id)) || (agj_get(event,"response_id") && !agj_id(ref)) ||
       (load8(id) && load8(ref) && !agj_eq(id,ref)) {return cx_invalid(c);}
    if agj_eq(kind,"response.created") {
        if load8(current) || !agj_id(id) || (ws && agj_eq(id,cx_previous(c))) {return cx_invalid(c);}
        net_copy(current,id,agj_len(id)+1);
    }
    if !ws && !load8(current) && load8(ref) {net_copy(current,ref,agj_len(ref)+1);}
    if load8(current) && ((load8(id) && !agj_eq(id,current)) ||
       (load8(ref) && !agj_eq(ref,current))) {return cx_invalid(c);}
    if agj_eq(kind,"error") || agj_eq(kind,"response.failed") || agj_eq(kind,"response.incomplete") ||
       agj_eq(kind,"response.cancelled") || agj_kind(agj_get(event,"error"))>0 {
        return cx_provider_error(c,event,kind);
    }
    if !ws && load64(c+232)==2 && !agj_get(event,"type") && agl_response(event) {
        return cx_complete(c,s,event);
    }
    if !agj_id(kind) || (ws && (!codex_dispatched(c) || !load8(current))) {return cx_invalid(c);}
    if agj_eq(kind,"response.completed") {
        if (load8(current) && !agj_eq(id,current)) || agj_kind(agj_get(response,"error"))>0 {return cx_invalid(c);}
        return cx_complete(c,s,event);
    }
    if agj_eq(kind,"response.output_text.delta") {return cx_delta(c,event,"text");}
    if agj_eq(kind,"response.refusal.delta") {return cx_delta(c,event,"refusal");}
    if agj_eq(kind,"response.reasoning_summary_text.delta") {return cx_delta(c,event,"summary");}
    return 0;
}
// -1 error, 0 pending, 1 public preview, 2 completion applied. Temporary
// allocations from metadata and deltas are discarded before returning.
fn codex_step(c,s) {
    if !codex_busy(c) {return -1;}
    if !cx_matches(c,s) {return cx_fail(c,"stale","Codex command no longer matches the run.");}
    let ready=codex_poll(c);if ready!=1 {return ready;}
    let mark=cx_mark();let event=cx_parse(codex_data(c));
    let result=codex_accept(c,s,event);
    if result!=2 {cx_reset(mark);}
    return result;
}
fn codex_wait(c,s) {
    let result=codex_step(c,s);
    while result==0 || result==1 {
        if !result {
            store64(c+928,0);store64(c+936,1000000);syscall(35,c+928,0,0,0,0,0);
        }
        result=codex_step(c,s);
    }
    return result;
}
