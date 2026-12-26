// Run the same fixtures through both JSON implementations. All provider and
// tool outputs are local data. No credentials, processes or network required.
import "test";

fn ac_input() {return j_parse("[{\"role\":\"user\",\"content\":\"Compute six times seven\"}]");}
fn ac_options() {
    return j_parse("{\"run_id\":\"run-1\",\"scope\":\"chat/assistant/account\",\"protocol\":\"responses\",\"model\":\"fixture\",\"instructions\":\"Use tools.\",\"tools\":[{\"type\":\"custom\",\"name\":\"flexscript\"},{\"type\":\"function\",\"name\":\"files\"}]}");
}
fn ac_chat() {
    return j_parse("{\"run_id\":\"chat-1\",\"scope\":\"chat/assistant/account\",\"protocol\":\"chat\",\"model\":\"fixture\",\"instructions\":\"Use tools.\",\"tools\":[{\"type\":\"function\",\"function\":{\"name\":\"files\"}}]}");
}
fn ac_done() {
    return j_parse("{\"type\":\"response.completed\",\"response\":{\"status\":\"completed\",\"output\":[{\"type\":\"message\",\"phase\":\"final_answer\",\"role\":\"assistant\",\"content\":[{\"type\":\"output_text\",\"text\":\"The answer is 42.\"}]}]}}");
}
fn ac_code() {
    return j_parse("{\"status\":\"completed\",\"output\":[{\"type\":\"reasoning\",\"encrypted_content\":\"opaque\"},{\"type\":\"message\",\"role\":\"assistant\",\"phase\":\"commentary\",\"content\":[{\"type\":\"output_text\",\"text\":\"Calculating.\"}]},{\"type\":\"custom_tool_call\",\"name\":\"flexscript\",\"call_id\":\"c1\",\"input\":\"fn main(){return 42;}\",\"status\":\"completed\"}],\"usage\":{\"total_tokens\":120}}");
}
fn ac_file(id) {
    let c=j_parse("{\"type\":\"function_call\",\"name\":\"files\",\"arguments\":\"{\\\"action\\\":\\\"list\\\"}\"}");
    agj_put(c,"call_id",id);return c;
}
fn ac_compact() {
    return j_parse("{\"status\":\"completed\",\"output\":[{\"type\":\"compaction\",\"encrypted_content\":\"opaque-checkpoint\"}]}");
}
fn ac_roundtrip(o,s) {
    let saved=agj_encode(s);let next=agent_restore(o,j_parse(saved));
    ft_require(next!=0,"valid checkpoint restored");
    ft_str_eq(agj_encode(next),saved,"restoring does not advance the run");return next;
}
fn ac_next(s,kind) {
    let cmd=agent_next(s);ft_require_str_eq(agent_text(cmd,"kind"),kind,"expected next command");return cmd;
}
fn ac_collie() {
    let o=ac_options();let initial=ac_input();let s=agent_start(o,initial);
    ft_require(s!=0,"start with a user message");
    agj_push(initial,agent_message("user","Not in the snapshot."));
    let cmd=ac_next(s,"model");let body=j_get(cmd,"request");
    ft_eq(agj_count(j_get(body,"input")),1,"initial history is owned");
    ft_eq(j_value(j_get(body,"store")),0,"stateless replay");
    ft_eq(j_value(j_get(body,"parallel_tool_calls")),0,"parallel tool calls disabled");
    agj_push(j_get(body,"input"),agent_message("developer","Volatile time hint."));
    let p=ac_next(s,"pending");ft_str_eq(agent_text(p,"operation"),"model","no redispatch");
    ft_ok(!j_get(p,"request"),"no body in pending ticket");
    let reply=ac_code();
    ft_require(!agent_reply(s,cmd,reply),"accept a completed response");
    ft_str_eq(agent_text(s,"progress"),"Calculating.","commentary is progress");
    ft_eq(agent_number(s,"tokens"),120,"reported usage wins");
    ft_eq(agj_count(j_get(s,"history")),1,"pending call is outside model history");
    ft_ok(agent_reply(s,cmd,reply)!=0,"cannot consume a model response twice");
    cmd=ac_next(s,"tool");
    ft_str_eq(agent_text(cmd,"input"),"fn main(){return 42;}","raw custom input");
    ft_str_eq(agent_text(cmd,"call_id"),"c1","call ID retained");
    s=ac_roundtrip(o,s);p=ac_next(s,"pending");
    ft_ok(!j_get(p,"input"),"no tool payload on restart");
    ft_str_eq(agent_text(p,"call_id"),"c1","journal lookup ticket");
    ft_require(!agent_result(s,p,"42"),"a verified result resumes the pending call");
    ft_ok(agent_result(s,cmd,"42")!=0,"late result rejected");
    ft_gt(agent_number(s,"tokens"),120,"add tool output after reported usage");
    cmd=ac_next(s,"model");
    let items=agj_items(j_get(j_get(cmd,"request"),"input"));
    ft_eq(load64(items),5,"one complete batch");
    ft_str_eq(agent_text(agj_at(items,1),"encrypted_content"),"opaque","opaque reasoning replayed");
    ft_str_eq(agent_text(agj_at(items,2),"phase"),"commentary","phase replayed");
    ft_str_eq(agent_text(agj_at(items,4),"type"),"custom_tool_call_output","correct custom result type");
    ft_str_eq(agent_text(agj_at(items,4),"output"),"42","output retained");
    ft_require(!agent_reply(s,cmd,ac_done()),"final answer accepted");
    s=ac_roundtrip(o,s);ft_str_eq(agent_text(ac_next(s,"done"),"answer"),"The answer is 42.","final answer");
    ft_eq(agent_number(s,"round"),2,"two model rounds");
    ft_ok(agent_cancel(s,"late")!=0,"terminal state is stable");return 0;
}
fn ac_batch() {
    let o=ac_options();let s=agent_start(o,ac_input());let cmd=ac_next(s,"model");
    let reply=ac_code();agj_push(j_get(reply,"output"),ac_file("c2"));
    let before=agj_encode(s);
    ft_ok(agent_reply(s,cmd,reply)!=0,"one call by default");
    ft_str_eq(agj_encode(s),before,"reject the whole batch");
    agj_set(o,"max_calls",agj_num(4));s=agent_start(o,ac_input());cmd=ac_next(s,"model");
    agj_push(j_get(reply,"output"),ac_file("c3"));agj_push(j_get(reply,"output"),ac_file("c4"));
    ft_require(!agent_reply(s,cmd,reply),"accept a mixed batch");
    let i=0;
    while i<4 {
        if i==2 {s=ac_roundtrip(o,s);}
        cmd=ac_next(s,"tool");
        ft_eq(agent_number(cmd,"seq"),i+2,"strict effect order");
        ft_eq(agj_count(j_get(s,"history")),1,"no half-finished batch in history");
        if i {ft_str_eq(agent_text(cmd,"input"),"{\"action\":\"list\"}","raw function arguments");}
        ft_require(!agent_result(s,cmd,"ok"),"record one result");i=i+1;
    }
    s=ac_roundtrip(o,s);let body=j_get(ac_next(s,"model"),"request");
    let v=agj_items(j_get(body,"input"));ft_eq(load64(v),11,"four calls, four outputs plus user, reasoning and message");
    ft_str_eq(agent_text(agj_at(v,10),"type"),"function_call_output","typed function result");
    ft_str_eq(agent_text(agj_at(v,10),"call_id"),"c4","ordered function results");
    return 0;
}
fn ac_kennel() {
    let o=ac_chat();let s=agent_start(o,ac_input());let cmd=ac_next(s,"model");
    let body=j_get(cmd,"request");let v=agj_items(j_get(body,"messages"));
    ft_str_eq(agent_text(agj_at(v,0),"role"),"system","instructions precede the conversation");
    ft_ok(!j_get(body,"input") && !j_get(body,"store"),"no Responses fields");
    let raw=j_parse("{\"choices\":[{\"finish_reason\":\"tool_calls\",\"message\":{\"role\":\"assistant\",\"content\":null,\"tool_calls\":[{\"type\":\"function\",\"id\":\"file1\",\"function\":{\"name\":\"files\",\"arguments\":\"{}\"}}]}}],\"usage\":{\"total_tokens\":32}}");
    ft_require(!agent_reply(s,cmd,raw),"chat completion with nullable content");
    cmd=ac_next(s,"tool");ft_str_eq(agent_text(cmd,"name"),"files","normalize chat call");
    ft_require(!agent_result(s,cmd,"no files"),"save chat result");s=ac_roundtrip(o,s);
    cmd=ac_next(s,"model");v=agj_items(j_get(j_get(cmd,"request"),"messages"));
    ft_eq(load64(v),4,"one system message, plain user, assistant call, tool");
    ft_str_eq(agent_text(agj_at(v,3),"role"),"tool","chat tool role");
    ft_str_eq(agent_text(agj_at(v,3),"tool_call_id"),"file1","chat tool correlation");
    let cut=j_parse("{\"choices\":[{\"finish_reason\":\"length\",\"message\":{\"role\":\"assistant\",\"content\":\"half\"}}]}");
    ft_ok(agent_reply(s,cmd,cut)!=0,"incomplete chat response rejected");
    ft_ok(agent_compact(s,cmd)!=0,"chat cannot use encrypted Responses compaction");
    let answer=j_parse("{\"choices\":[{\"message\":{\"role\":\"assistant\",\"content\":\"No files.\"}}]}");
    ft_require(!agent_reply(s,cmd,answer),"Kennel may omit finish_reason");
    ft_str_eq(agent_text(ac_next(s,"done"),"answer"),"No files.","Kennel answer");return 0;
}
fn ac_projection() {
    let o=ac_options();let s=agent_start(o,ac_input());
    ft_require(!agent_compact(s,0),"host compact");
    let cmd=agent_claim(s);
    ft_str_eq(agent_text(cmd,"kind"),"compact","claim without a wire copy");
    ft_ok(!j_get(cmd,"request"),"host builds request");
    let checkpoint=j_get(ac_compact(),"output");
    let bad=j_array();agj_push(bad,agent_message("assistant","forged"));agj_append_all(bad,checkpoint);
    ft_ok(agent_compact_result(s,cmd,bad)!=0,"no assistant in retained input");
    let next=agent_input("shorter");agj_append_all(next,checkpoint);
    ft_require(!agent_compact_result(s,cmd,next),"host-projected compaction");
    s=ac_roundtrip(o,s);cmd=agent_claim(s);
    let raw=j_parse("{\"status\":\"completed\",\"output\":[{\"role\":\"assistant\",\"content\":\"Working\",\"phase\":\"commentary\"}]}");
    ft_require(!agent_reply(s,cmd,raw),"flattened host message");
    ft_str_eq(agent_text(s,"progress"),"Working","flat progress");
    cmd=agent_claim(s);ft_str_eq(agent_text(cmd,"kind"),"model","continue on progress");
    ft_ok(!j_get(cmd,"request"),"no request copied on claim");
    ft_require(!agent_reply(s,cmd,ac_done()),"final answer");
    ac_next(s,"done");return 0;
}
