// Built with each SDK JSON entry point by scripts/test-agent-codex.py.
import "agent/codex";

fn check(ok,message) {
    if !ok {
        syscall(1,2,message,agj_len(message),0,0,0);syscall(1,2,"\n",1,0,0,0);
        syscall(60,1,0,0,0,0,0);
    }
    return 0;
}
fn fixture_auth(path) {
    check(!codex_client("x\r\nBad: header","id","auto"),"token injection");
    check(!codex_client("ok","id\n","http"),"account injection");
    check(!codex_client("","id","websocket") && !codex_client("ok","id","ws"),"invalid configuration");
    let cache=cx_parse("{\"auth_mode\":\"apikey\",\"tokens\":{\"access_token\":\"a\",\"account_id\":\"b\"}}");
    check(!codex_from_auth(cache,"auto"),"API key login accepted");
    let c=codex_from_file(path,"auto");check(c,"valid auth cache rejected");
    check(!codex_replace_token(c,"replacement","other-account"),"account changed on rotation");
    check(codex_replace_token(c,"replacement","fixture-account"),"same-account renewal failed");
    check(!codex_timeout(c,0) && !codex_timeout(c,3600001),"deadline bounds");
    let o=codex_options(c,"request-1","room-1","fixture-model");let s=agent_start(o,agent_input("go"));
    let cmd=agent_next(s);let pending=agent_next(s);
    check(!codex_start(c,s,pending),"pending ticket dispatched");
    let other=codex_client("other-token","other-account","auto");
    check(!codex_start(other,s,cmd),"wrong account dispatched");codex_free(other);
    let chat=agent_start(agent_options("x","room-1","chat","fixture-model"),agent_input("go"));
    check(!codex_start(c,chat,agent_next(chat)),"chat request dispatched");
    agj_put(j_get(cmd,"request"),"model","different");
    check(!codex_start(c,s,cmd),"model mismatch accepted");
    check(!codex_busy(c) && !codex_dispatched(c),"invalid command changed transport");
    check(!cx_parse("{\"x\":0,\"x\":2}") && !cx_parse("[1,]") && !cx_parse("\"\\u0000\""),"invalid JSON");
    check(!cx_parse("[1.2e+]") && !cx_parse("\"\\udc01\""),"invalid number or surrogate");
    check(cx_parse("[1.2e-6,\"\\ud83d\\udc31\",null,false,true]"),"valid JSON");
    return codex_free(c);
}
fn check_error(c,s,cmd,expected,dispatched) {
    check(codex_problem(c) && agj_eq(codex_problem(c),expected),"wrong error category");
    check(codex_error(c) && agj_len(codex_error(c)),"missing public diagnostic");
    let diagnostic=codex_error(c);
    while load8(diagnostic) {
        check(!hc_prefix(diagnostic,"fixture-token"),"provider message exposed");diagnostic=diagnostic+1;
    }
    check(codex_dispatched(c)==dispatched,"dispatch tracking");
    check(!codex_busy(c) && !codex_data(c) && !codex_delta_text(c),"uncleared failed request");
    check(!load64(c+96) && !load64(c+104) && !load64(c+136),"resources retained after failure");
    check(agj_is(s,"phase","model") && !agent_number(s,"round"),"failed response changed state");
    check(!codex_start(c,s,cmd),"duplicate command sent");
    return 0;
}
fn drive(c,s,scenario) {
    let previews=0;let result=0;
    while result==0 || result==1 {
        if agj_eq(scenario,"restore") {
            result=codex_poll(c);
            if result==1 {
                let data=codex_data(c);
                check(data && codex_poll(c)==1 && data==codex_data(c),"unaccepted event overwritten");
                let event=cx_parse(data);result=codex_accept(c,s,event);
                check(codex_accept(c,s,event)==-1,"event accepted twice");
            }
        }else {result=codex_step(c,s);}
        if result==1 {
            check(agj_is(s,"phase","model") && !agent_number(s,"round"),"partial response entered history");
            let kind=codex_delta_kind(c);let text=codex_delta_text(c);
            if agj_eq(scenario,"cancel") {
                check(codex_cancel(c) && !codex_cancel(c),"cancel not idempotent");return -1;
            }
            if agj_eq(scenario,"stale") {
                agj_set(s,"seq",agj_num(99));return codex_step(c,s);
            }
            if !previews {check(agj_eq(kind,"summary") && agj_eq(text,"Checking"),"summary delta");}
            else if previews==1 {check(agj_eq(kind,"text") && agj_eq(text,"猫"),"text delta");}
            else {check(previews==2 && agj_eq(kind,"refusal") && agj_eq(text,"no"),"unexpected delta");}
            previews=previews+1;
        }
        if !result {store64(c+928,0);store64(c+936,500000);syscall(35,c+928,0,0,0,0,0);}
    }
    if result==2 && agj_eq(scenario,"tools") {check(previews==3,"missing live events");}
    return result;
}
fn exercise(argc,argv) {
    if argc==2 {return fixture_auth(load64(argv+8));}
    if argc==3 {check(!codex_from_file(load64(argv+8),"auto"),"bad cache accepted");return 0;}
    check(argc==7,"missing fixture arguments");
    let url=load64(argv+8);let mode=load64(argv+16);let scenario=load64(argv+24);
    let expected=load64(argv+32);let transport=load64(argv+40);let dispatched=agj_eq(load64(argv+48),"1");
    check(hc_prefix(url,"https://127.0.0.1:") || hc_prefix(url,"https://localhost:"),"non-local fixture");
    // Only fabricated, hardcoded credentials can ever reach the fixture URL.
    let c=codex_client("fixture-token","fixture-account",mode);check(c,"client");
    store64(c+16,url);
    let ms=3000;if agj_eq(scenario,"timeout") {ms=250;}
    check(codex_timeout(c,ms),"timeout");
    let mark=cx_mark();let o=codex_options(c,"request-1","room-1","fixture-model");
    agj_put(o,"instructions","Test instructions");
    check(!agent_function(o,"lookup","Read a fixture.",cx_parse("{\"type\":\"object\"}")),"function");
    let prompt="go";
    if agj_eq(scenario,"large") {
        let b=agj_buf();let i=0;
        while i<5000 {agj_write(b,"0123456789abcdef");i=i+1;}
        prompt=agj_data(b);
    }
    let s=agent_start(o,agent_input(prompt));let cmd=agent_next(s);
    let body=j_get(cmd,"request");let reasoning=j_object();agj_put(reasoning,"effort","low");agj_set(body,"reasoning",reasoning);
    check(codex_start(c,s,cmd),"start");
    check(!agj_get(body,"stream") && !agj_get(reasoning,"summary"),"request mutated");
    check(!codex_start(c,s,cmd) && !codex_replace_token(c,"wrong","fixture-account"),"busy client mutated");
    check(!codex_timeout(c,10),"timeout changed in flight");
    if agj_eq(scenario,"restore") {
        let text=agj_encode(s);let n=agj_len(text);let saved=alloc(n+1);check(saved>0,"save");
        net_copy(saved,text,n+1);cx_reset(mark);
        o=codex_options(c,"request-1","room-1","fixture-model");agj_put(o,"instructions","Test instructions");
        check(!agent_function(o,"lookup","Read a fixture.",cx_parse("{\"type\":\"object\"}")),"restore tool");
        s=agent_restore(o,cx_parse(saved));check(s,"restore during I/O");
        syscall(11,saved,n+1,0,0,0,0);
    }
    let result=drive(c,s,scenario);
    check(agj_eq(codex_transport(c),transport),"wrong transport");
    if agj_eq(scenario,"renew") {
        check(result==-1 && codex_status(c)==401 && agj_eq(codex_problem(c),"auth"),"login rejection");
        check(!agent_fail(s,cmd,codex_error(c)) && !agent_retry(s),"explicit retry");
        check(codex_replace_token(c,"new-token","fixture-account"),"token renewal");
        cmd=agent_next(s);check(codex_start(c,s,cmd),"retry start");result=codex_wait(c,s);
    }
    if !agj_eq(expected,"ok") {
        check(result==-1,"unexpected completion");
        if agj_eq(expected,"context") {
            check(agj_eq(codex_problem(c),"context") && !agent_compact(s,cmd),"context rejection");
            cmd=agent_next(s);check(agj_is(cmd,"kind","compact") && codex_start(c,s,cmd),"compact request");
            check(codex_wait(c,s)==2 && agj_is(s,"phase","ready"),"compact response");
            let items=agj_items(j_get(s,"history"));
            check(agj_is(agj_at(items,load64(items)-1),"encrypted_content","new-checkpoint"),"missing checkpoint");
        }else {check_error(c,s,cmd,expected,dispatched);}
        return codex_free(c);
    }
    if result!=2 && codex_error(c) {check(0,codex_error(c));}
    check(result==2 && !codex_busy(c) && codex_dispatched(c),"model completion");
    if agj_eq(scenario,"tools") || agj_eq(scenario,"rotate") || agj_eq(scenario,"dirty") ||
       agj_eq(scenario,"late") {
        let tool=agent_next(s);
        check(agj_is(tool,"kind","tool") && agj_is(tool,"name","lookup") && agj_is(tool,"input","{}"),"tool command");
        check(!agent_result(s,tool,"tool result"),"tool result");
        if agj_eq(scenario,"rotate") {check(codex_replace_token(c,"new-token","fixture-account"),"rotate");}
        cmd=agent_next(s);check(codex_start(c,s,cmd),"tool continuation");
        if agj_eq(scenario,"late") {
            check(codex_wait(c,s)==-1 && agj_eq(codex_problem(c),"protocol"),"late response accepted");
            check(agj_is(s,"phase","model") && agent_number(s,"round")==1,"late response changed state");
            return codex_free(c);
        }
        check(codex_wait(c,s)==2 && agj_eq(codex_transport(c),transport),"continuation response");
    }
    check(agj_is(s,"phase","done") && agj_is(s,"answer","Finished 🐱"),"answer");
    check(agent_number(s,"tokens")==42,"token usage");
    check(!codex_problem(c) && !codex_error(c),"stale error");
    let output=agj_encode(s);syscall(1,1,output,agj_len(output),0,0,0);
    return codex_free(c);
}
// The subprocess starts with standard I/O only. F_GETFD exposes any leaked
// resolver pipe, login file or socket. waitpid must report ECHILD.
fn fixture_fds() {
    let fd=0;let count=0;
    while fd<64 {if syscall(72,fd,1,0,0,0,0)>=0 {count=count+1;}fd=fd+1;}
    return count;
}
fn main(argc,argv) {
    let before=fixture_fds();let result=exercise(argc,argv);
    check(fixture_fds()==before,"leaked descriptor");
    check(syscall(61,-1,0,1,0,0,0)==-10,"unreaped resolver");
    return result;
}
