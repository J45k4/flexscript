import "checks.flex";

fn ac_resume() {
    let o=ac_options();let s=agent_start(o,ac_input());let req=ac_next(s,"model");
    s=ac_roundtrip(o,s);
    ft_require(!agent_fail(s,ac_next(s,"pending"),"lost connection"),"report a lost model request");
    s=ac_roundtrip(o,s);ac_next(s,"failed");
    let bad=agj_copy(s);agj_put(bad,"failed_operation","tool");
    ft_ok(!agent_restore(o,bad),"a tool failure cannot become a retryable request");
    ft_require(!agent_retry(s),"explicit retry");
    let retry=ac_next(s,"model");
    ft_ok(agent_reply(s,req,ac_done())!=0,"original request cannot finish the retry");
    ft_require(!agent_reply(s,retry,ac_code()),"correct response");
    let tool=ac_next(s,"tool");let stale=agj_copy(tool);
    agj_put(stale,"call_id","different");ft_ok(agent_result(s,stale,"wrong")!=0,"call binding");
    ft_require(!agent_fail(s,tool,"worker disappeared"),"mark an unknown outcome");
    s=ac_roundtrip(o,s);let ticket=ac_next(s,"uncertain");
    ft_ok(!j_get(ticket,"input") && !j_get(ticket,"request"),"no payload to execute");
    ft_ok(agent_retry(s)!=0,"no implicit tool retry");
    ft_require(!agent_result(s,ticket,"journal receipt"),"allow a recovered result");
    req=ac_next(s,"model");ft_str_has(agj_encode(req),"journal receipt","model receives receipt");
    ft_require(!agent_cancel(s,"stopped"),"cancel");
    ft_ok(agent_reply(s,req,ac_done())!=0,"ignore late completion");
    ac_next(s,"cancelled");return 0;
}
fn ac_budget() {
    let o=ac_options();agj_set(o,"max_rounds",agj_num(1));
    let s=agent_start(o,ac_input());let cmd=ac_next(s,"model");
    ft_require(!agent_reply(s,cmd,ac_code()),"last budgeted response may request a tool");
    ft_require(!agent_result(s,ac_next(s,"tool"),"42"),"finish accepted work before checking budget");
    ac_next(s,"limit");s=ac_roundtrip(o,s);
    ft_ok(agent_retry(s)!=0,"retry cannot silently change the budget");
    ft_ok(agent_extend(s,0)!=0,"positive extension required");
    ft_require(!agent_extend(s,1),"explicit bounded continuation");
    cmd=ac_next(s,"model");
    ft_str_has(agj_encode(cmd),"custom_tool_call_output","keep last result at continuation");
    ft_require(!agent_reply(s,cmd,ac_done()),"final answer after extension");
    ac_next(s,"done");ft_eq(agent_number(s,"round"),2,"round counter retained");return 0;
}
fn ac_compaction() {
    let o=ac_options();agj_set(o,"compact_at",agj_num(100));
    let s=agent_start(o,ac_input());let cmd=ac_next(s,"model");
    ft_require(!agent_reply(s,cmd,ac_code()),"reported tokens cross threshold");
    ft_require(!agent_result(s,ac_next(s,"tool"),"42"),"commit the pair first");
    let before=agj_encode(j_get(s,"history"));let compact=ac_next(s,"compact");
    ft_str_has(agj_encode(compact),"compaction_trigger","provider trigger");
    ft_ok(agent_reply(s,compact,ac_code())!=0,"no tools from compaction");
    ft_str_eq(agj_encode(j_get(s,"history")),before,"failed compaction kept the old context");
    ft_require(!agent_reply(s,compact,ac_compact()),"accept one checkpoint");
    s=ac_roundtrip(o,s);ft_eq(agent_number(s,"round"),1,"compaction does not spend a normal round");
    ft_eq(agj_count(j_get(s,"history")),2,"bounded user input plus checkpoint");
    let broken=agj_copy(s);agj_set(broken,"seen",j_array());
    ft_ok(!agent_restore(o,broken),"lost call IDs after compaction invalidate the snapshot");
    broken=agj_copy(s);agj_push(j_get(broken,"seen"),agj_str("extra"));
    ft_ok(!agent_restore(o,broken),"the ledger cannot grow without a call");
    broken=agj_copy(s);agj_set(broken,"history",ac_input());
    ft_ok(!agent_restore(o,broken),"compacted history requires its checkpoint");
    ft_require(!agent_set_tokens(s,1000),"host overrides image and opaque token estimates");
    cmd=ac_next(s,"model");
    ft_str_has(agj_encode(cmd),"opaque-checkpoint","encrypted state replayed");
    ft_ok(agent_compact(s,cmd)!=0,"at most one compaction per round");
    ft_ok(agent_reply(s,cmd,ac_code())!=0,"compaction must not forget a consumed call ID");
    ft_require(!agent_reply(s,cmd,ac_done()),"corrected model reply");
    s=agent_start(o,ac_input());cmd=ac_next(s,"model");
    ft_require(!agent_compact(s,cmd),"react to provider context rejection");
    ft_ok(agent_reply(s,cmd,ac_done())!=0,"stale reply ignored after context rejection");
    compact=ac_next(s,"compact");ft_require(!agent_fail(s,compact,"offline"),"failed compact");
    s=ac_roundtrip(o,s);ft_require(!agent_retry(s),"explicit compact retry");
    ft_require(!agent_reply(s,ac_next(s,"compact"),ac_compact()),"retry compact");
    ft_eq(agent_number(s,"round"),0,"no accepted model responses yet");ac_next(s,"model");return 0;
}
fn ac_scopes() {
    let a=agent_options("one","room/bot-a/account","responses","demo");
    agj_put(a,"instructions","These instructions apply to the first turn only.");
    let b=agent_options("two","room/bot-b/account","responses","demo");
    let s=agent_start(a,ac_input());let req=ac_next(s,"model");
    let reordered=j_parse("{\"model\":\"demo\",\"protocol\":\"responses\",\"scope\":\"room/bot-a/account\",\"run_id\":\"one\"}");
    agj_put(reordered,"instructions",agent_text(a,"instructions"));
    ft_ok(agent_restore(reordered,s)!=0,"field order may change in storage");
    let another=agj_copy(req);agj_put(another,"scope","room/bot-b/account");
    ft_ok(agent_reply(s,another,ac_done())!=0,"same run ID in another scope is stale");
    let other=agent_start(b,ac_input());let wrong=ac_next(other,"model");
    ft_ok(agent_reply(s,wrong,ac_done())!=0,"a matching sequence on another run is stale");
    ft_ok(!agent_restore(b,s),"cannot resume with a different identity");
    ft_require(!agent_reply(s,req,ac_done()),"accepted by original run");
    ft_ok(!agent_followup(s,a,ac_input()),"never reuse a run ID");
    ft_ok(!agent_followup(s,b,ac_input()),"do not merge two assistants");
    agj_put(b,"scope","room/bot-a/account");agj_put(b,"model","another-model");
    ft_ok(!agent_followup(s,b,ac_input()),"no opaque history across models");
    agj_put(b,"model","demo");let next=agent_followup(s,b,ac_input());
    ft_require(next!=0,"same scope, new run");ft_eq(agj_count(j_get(next,"history")),3,"previous exchange retained");
    let fresh=agent_start(b,j_get(next,"history"));
    ft_eq(agent_number(next,"tokens"),agent_number(fresh,"tokens"),"removed instructions no longer count");
    ft_eq(agj_count(j_get(s,"history")),2,"previous run stays immutable");return 0;
}

// Repeated compaction with a full batch on each turn. Run this fixture in
// its own VM so all the JSON restarts fit the default instruction budget.
fn ac_checkpoints() {
    let o=ac_options();agj_set(o,"max_calls",agj_num(4));
    agj_set(o,"max_rounds",agj_num(4));
    let s=agent_start(o,ac_input());let round=0;
    while round<4 {
        if round {
            ft_require(!agent_compact(s,0),"compact between batches");
            ft_require(!agent_reply(s,ac_next(s,"compact"),ac_compact()),"accept checkpoint");
            s=ac_roundtrip(o,s);
        }
        let r=j_parse("{\"status\":\"completed\",\"output\":[]}");
        let k=0;
        while k<4 {
            let id=agj_encode(agj_num(round*4+k));
            agj_push(j_get(r,"output"),ac_file(id));k=k+1;
        }
        ft_require(!agent_reply(s,ac_next(s,"model"),r),"accept batch");
        k=0;
        while k<4 {
            let cmd=ac_next(s,"tool");
            if k==2 && round==3 {s=ac_roundtrip(o,s);cmd=ac_next(s,"pending");}
            ft_require(!agent_result(s,cmd,agent_text(cmd,"call_id")),"record receipt");
            k=k+1;
        }
        round=round+1;
    }
    ac_next(s,"limit");s=ac_roundtrip(o,s);
    ft_eq(agj_count(j_get(s,"seen")),16,"all IDs retained across checkpoints");
    ft_require(!agent_extend(s,1),"one last model turn");
    let cmd=ac_next(s,"model");let items=agj_items(j_get(j_get(cmd,"request"),"input"));
    ft_str_eq(agent_text(agj_at(items,load64(items)-1),"output"),"15","last result survives extension");
    let old=j_parse("{\"status\":\"completed\",\"output\":[]}");
    agj_push(j_get(old,"output"),ac_file("0"));
    ft_ok(agent_reply(s,cmd,old)!=0,"first ID still cannot be reused");
    ft_require(!agent_reply(s,cmd,ac_done()),"final answer accepted");
    ac_next(s,"done");return 0;
}
