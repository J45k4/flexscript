import "checks.flex";

fn ac_registration() {
    let schema=j_parse("{\"type\":\"object\"}");
    let chat=agent_options("chat-2","demo","chat","fixture");
    ft_ok(agent_custom(chat,"flexscript","Raw input")!=0,"custom is Responses-only");
    ft_require(!agent_function(chat,"files","List files",schema),"register a chat function");
    ft_ok(agent_function(chat,"files","Again",schema)!=0,"no duplicate names");
    let s=agent_start(chat,agent_input("List files"));
    let body=j_get(ac_next(s,"model"),"request");
    let tool=agj_at(agj_items(j_get(body,"tools")),0);
    ft_str_eq(agent_text(j_get(tool,"function"),"name"),"files","nested chat definition");
    let o=agent_options("r","demo","responses","fixture");
    ft_require(!agent_function(o,"files","List files",schema),"register a Responses function");
    ft_require(!agent_custom(o,"flexscript","Raw input"),"register raw source tool");
    ft_ok(agent_custom(o,"files","Duplicate")!=0,"check names across tool types");
    s=agent_start(o,agent_input("List files"));body=j_get(ac_next(s,"model"),"request");
    let tools=agj_items(j_get(body,"tools"));
    ft_str_eq(agent_text(agj_at(tools,0),"name"),"files","flat Responses definition");
    ft_str_eq(agent_text(agj_at(tools,1),"type"),"custom","custom definition");
    return 0;
}

fn ac_reject(s,cmd,reply,case_name) {
    let before=agj_encode(s);
    ft_ok(agent_reply(s,cmd,reply)!=0,case_name);
    ft_str_eq(agj_encode(s),before,"invalid model response is atomic");return 0;
}
fn ac_bad_calls() {
    let o=ac_options();agj_set(o,"max_calls",agj_num(4));
    let s=agent_start(o,ac_input());let cmd=ac_next(s,"model");
    let r=ac_code();agj_push(j_get(r,"output"),ac_file("c1"));ac_reject(s,cmd,r,"duplicate ID in a batch");
    r=ac_code();let file=ac_file("c2");agj_put(file,"status","incomplete");
    agj_push(j_get(r,"output"),file);ac_reject(s,cmd,r,"incomplete second call blocks the whole batch");
    agj_put(file,"status","completed");agj_put(file,"name","not_offered");
    ac_reject(s,cmd,r,"unknown function");
    agj_put(file,"name","flexscript");ac_reject(s,cmd,r,"wrong tool type");
    agj_put(file,"name","files");agj_put(file,"call_id","bad id");ac_reject(s,cmd,r,"invalid ID");
    ac_reject(s,cmd,j_parse("{\"type\":\"response.output_text.delta\",\"delta\":\"work\"}"),"partial event");
    ac_reject(s,cmd,j_parse("{\"status\":\"completed\",\"output\":[{\"type\":\"reasoning\"}]}"),"no answer");
    ac_reject(s,cmd,j_parse("{\"status\":\"incomplete\",\"output\":[]}"),"incomplete response");
    ac_reject(s,cmd,j_parse("{\"status\":\"completed\",\"output\":[null]}"),"malformed output");
    r=ac_code();agj_set(r,"usage",j_parse("{\"total_tokens\":-3}"));ac_reject(s,cmd,r,"negative usage");
    ft_require(!agent_reply(s,cmd,ac_code()),"valid call accepted after rejections");
    ft_require(!agent_result(s,ac_next(s,"tool"),"ok"),"result");
    cmd=ac_next(s,"model");ac_reject(s,cmd,ac_code(),"reused ID in another round");
    r=j_parse("{\"status\":\"completed\",\"output\":[{\"type\":\"custom_tool_call\",\"name\":\"flexscript\",\"call_id\":\"empty\"}]}");
    let custom=agj_at(agj_items(j_get(r,"output")),0);
    ac_reject(s,cmd,r,"missing raw input");
    agj_set(custom,"input",agj_num(1));ac_reject(s,cmd,r,"non-text raw input");
    agj_put(custom,"input","");
    ft_require(!agent_reply(s,cmd,r),"empty text reaches the host validator");
    let job=ac_next(s,"tool");ft_str_eq(agent_text(job,"input"),"","preserve empty text");
    ft_require(!agent_result(s,job,"Empty source rejected."),"record host rejection");
    ac_next(ac_roundtrip(o,s),"model");
    return 0;
}
fn ac_phases() {
    let s=agent_start(ac_options(),ac_input());let cmd=ac_next(s,"model");
    let commentary=j_parse("{\"type\":\"message\",\"phase\":\"commentary\",\"role\":\"assistant\",\"content\":[{\"type\":\"output_text\",\"text\":\"Checking.\"}]}");
    let raw=j_object();agj_put(raw,"status","completed");let items=j_array();
    agj_push(items,commentary);agj_set(raw,"output",items);
    ft_require(!agent_reply(s,cmd,raw),"progress-only response accepted");
    ft_str_eq(agent_text(s,"progress"),"Checking.","progress published");cmd=ac_next(s,"model");
    let final=j_get(j_get(ac_done(),"response"),"output");agj_append_all(items,final);
    ft_require(!agent_reply(s,cmd,raw),"progress plus final");
    ft_str_eq(agent_text(ac_next(s,"done"),"answer"),"The answer is 42.","exclude progress from answer");
    ft_str_eq(agent_text(s,"progress"),"Checking.","keep progress separate");
    s=agent_start(ac_options(),ac_input());
    let refused=j_parse("{\"status\":\"completed\",\"output\":[{\"type\":\"message\",\"role\":\"assistant\",\"content\":[{\"type\":\"refusal\",\"refusal\":\"Unavailable.\"}]}]}");
    ft_require(!agent_reply(s,ac_next(s,"model"),refused),"refusal is a valid response");
    ft_str_eq(agent_text(ac_next(s,"done"),"answer"),"Unavailable.","preserve refusal");
    return 0;
}
fn ac_malformed() {
    let o=ac_options();
    ft_ok(!agent_start(o,j_parse("[{\"type\":\"function_call_output\",\"call_id\":\"id\",\"output\":\"ok\"}]")),"orphan output");
    let history=ac_input();agj_push(history,ac_file("id"));ft_ok(!agent_start(o,history),"unpaired call");
    agj_push(history,j_parse("{\"type\":\"custom_tool_call_output\",\"call_id\":\"id\",\"output\":\"ok\"}"));
    ft_ok(!agent_start(o,history),"mismatched result type");
    let chat=ac_chat();agj_set(chat,"compact_at",agj_num(50));
    ft_ok(!agent_start(chat,ac_input()),"no unsupported provider option");
    ft_ok(!agent_start(j_object(),ac_input()),"configuration required");
    let s=agent_start(o,ac_input());let cmd=ac_next(s,"model");
    ft_require(!agent_reply(s,cmd,ac_code()),"call accepted");
    let changed=agj_copy(s);let pending=j_get(changed,"pending");
    agj_put(agj_at(agj_items(j_get(pending,"calls")),0),"input","replacement");
    ft_ok(!agent_restore(o,changed),"revalidate staged input against provider items");
    changed=agj_copy(s);agj_set(changed,"seen",j_array());ft_ok(!agent_restore(o,changed),"missing ledger");
    changed=agj_copy(s);agj_put(changed,"phase","ready");ft_ok(!agent_restore(o,changed),"inconsistent phase");
    changed=agj_copy(s);agj_set(changed,"version",agj_num(2));ft_ok(!agent_restore(o,changed),"unknown snapshot version");
    agj_set(o,"tools",j_array());ft_ok(!agent_restore(o,s),"options changed during restart");
    ac_next(s,"tool");ft_require(!agent_cancel(s,"revoked"),"stop at an outstanding effect");
    ac_next(s,"cancelled");ft_ok(agent_retry(s)!=0,"no implicit continuation after stop");
    return 0;
}
