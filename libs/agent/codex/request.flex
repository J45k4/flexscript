import "socket.flex";

fn codex_from_auth(cache,mode) {
    let kind=agj_get(cache,"auth_mode");
    if agj_kind(kind)>0 && !agj_is(cache,"auth_mode","chatgpt") {return 0;}
    let tokens=agj_get(cache,"tokens");
    return codex_client(agent_text(tokens,"access_token"),agent_text(tokens,"account_id"),mode);
}
fn codex_options(c,run_id,scope,model) {
    if !c || !scope || !agj_word(scope) || agj_len(scope)>4025 ||
       !run_id || !agj_id(run_id) || !model || !agj_id(model) {return 0;}
    let b=agj_buf();agj_write(b,cx_prefix(c));agj_write(b,scope);
    return agent_options(run_id,agj_data(b),"responses",model);
}
fn cx_same_run(c,o) {
    return agj_is(o,"run_id",cx_run(c)) && agj_is(o,"scope",cx_scope(c)) &&
           agj_is(o,"model",cx_model(c)) && agj_is(o,"protocol","responses");
}
fn cx_matches(c,s) {
    return cx_same_run(c,agj_get(s,"options")) && agent_number(s,"seq")==load64(c+216) &&
           agj_is(s,"phase",load64(c+224));
}
// The portable loop uses string messages. Codex also accepts typed content
// (including images), tool outputs and opaque reasoning. Preserve those items.
fn cx_input(body) {
    let v=agj_items(j_get(body,"input"));let i=0;
    while i<load64(v) {
        let item=agj_at(v,i);
        if agj_kind(agj_get(item,"content"))==2 && agj_len(agent_text(item,"role")) {
            let kind="input_text";if agj_is(item,"role","assistant") {kind="output_text";}
            let part=j_object();agj_put(part,"type",kind);agj_put(part,"text",agent_text(item,"content"));
            let parts=j_array();agj_push(parts,part);agj_set(item,"content",parts);
        }
        i=i+1;
    }
    return 0;
}
fn cx_request(cmd) {
    let source=agj_get(cmd,"request");
    if agj_kind(agj_get(source,"input"))!=3 || agj_get(source,"type") ||
       agj_get(source,"previous_response_id") || agj_get(source,"conversation") {return 0;}
    let body=agj_copy(source);cx_input(body);
    if !agj_get(body,"instructions") {agj_put(body,"instructions","");}
    agj_set(body,"store",agj_bool(0));agj_set(body,"stream",agj_bool(1));
    agj_set(body,"parallel_tool_calls",agj_bool(0));
    if agj_count(agj_get(body,"tools"))>0 && !agj_get(body,"tool_choice") {agj_put(body,"tool_choice","auto");}
    let reasoning=agj_get(body,"reasoning");
    if !reasoning {reasoning=j_object();agj_set(body,"reasoning",reasoning);}
    if agj_kind(reasoning)!=4 {return 0;}
    if !agj_get(reasoning,"summary") {agj_put(reasoning,"summary","auto");}
    return body;
}
fn cx_save(c,s,cmd) {
    let o=agj_get(s,"options");let run=agent_text(o,"run_id");
    let scope=agent_text(o,"scope");let model=agent_text(o,"model");
    let compact=agj_is(cmd,"kind","compact");
    if (!compact && !agj_is(cmd,"kind","model")) || !agj_is(o,"protocol","responses") ||
       !agj_id(run) || !agj_id(model) || !hc_prefix(scope,cx_prefix(c)) ||
       agj_len(scope)>4096 || !agj_word(scope+71) || !agl_matches(s,cmd) ||
       !agj_is(agj_get(cmd,"request"),"model",model) || agent_number(cmd,"seq")<1 {
        return cx_fail(c,"request","Expected a matching account-bound Codex model or compaction command.");
    }
    let same=cx_same_run(c,o);let seq=agent_number(cmd,"seq");
    if same && seq<=load64(c+216) {return cx_fail(c,"stale","Codex command already submitted.");}
    let body=cx_request(cmd);
    if !body || !cx_encodable(body) {return cx_fail(c,"request","Invalid or oversized Codex request.");}
    let encoded=agj_encode(body);let n=agj_len(encoded);
    if n<3 || n>8388583 || !ws_utf8(encoded,n) {return cx_fail(c,"request","Invalid or oversized Codex request.");}
    let copy=alloc(n+1);if copy<=0 {return cx_transport_error(c);}
    net_copy(copy,encoded,n+1);store64(c+136,copy);store64(c+144,n);
    if !same {store64(c+88,0);cx_disconnect(c);}
    net_copy(cx_run(c),run,agj_len(run)+1);net_copy(cx_scope(c),scope,agj_len(scope)+1);
    net_copy(cx_model(c),model,agj_len(model)+1);store64(c+216,seq);
    store64(c+224,"model");if compact {store64(c+224,"compact");}
    store8(cx_id(c),0);store64(c+40,net_now()+load64(c+8));
    if load64(c)==1 || load64(c+88) {return cx_post(c);}
    return cx_ws_begin(c,same);
}
// Consume a fresh agent_next command only. A second start while busy leaves
// the active operation unchanged. A retry requires a new sequence.
fn codex_start(c,s,cmd) {
    if !c || codex_busy(c) {return 0;}
    store64(c+48,0);store64(c+56,0);store64(c+64,0);store64(c+72,0);
    store64(c+80,0);store64(c+200,0);store64(c+208,0);
    let mark=cx_mark();let result=cx_save(c,s,cmd);cx_reset(mark);return result==0;
}
