// A complete tool round trip with a deterministic model, no network or keys.
import "agent";

fn example_model(request) {
    let first=load64(j_get(request,"input")+16);
    if !load64(first+24) {
        return j_parse("{\"status\":\"completed\",\"output\":[{\"type\":\"function_call\",\"name\":\"multiply\",\"call_id\":\"product-1\",\"arguments\":\"{\\\"a\\\":6,\\\"b\\\":7}\"}]}");
    }
    let result=load64(load64(first+24)+24);
    let response=j_parse("{\"status\":\"completed\",\"output\":[{\"type\":\"message\",\"role\":\"assistant\",\"phase\":\"final_answer\",\"content\":[{\"type\":\"output_text\"}]}]}");
    let message=load64(j_get(response,"output")+16);let part=load64(j_get(message,"content")+16);
    j_add(part,"text",j_text(m_cat("The product is ",j_string(result,"output"))));
    return response;
}
fn example_tool(cmd) {
    let args=j_parse(j_string(cmd,"input"));
    let a=j_get(args,"a");let b=j_get(args,"b");
    if !m_eq(j_string(cmd,"name"),"multiply") || j_kind(a)!=1 || j_kind(b)!=1 ||
       j_value(a)<0 || j_value(a)>1000 || j_value(b)<0 || j_value(b)>1000 {
        return "Invalid multiply arguments.";
    }
    return m_int(j_value(a)*j_value(b));
}
fn main() {
    let options=agent_options("run-1","demo/assistant","responses","offline");
    let schema=j_parse("{\"type\":\"object\",\"properties\":{\"a\":{\"type\":\"integer\"},\"b\":{\"type\":\"integer\"}},\"required\":[\"a\",\"b\"]}");
    if agent_function(options,"multiply","Multiply two integers from 0 to 1000.",schema) {return 1;}
    let s=agent_start(options,agent_input("What is 6 times 7?"));if !s {return 1;}
    while 1 {
        let cmd=agent_next(s);let kind=j_string(cmd,"kind");let error=0;
        if m_eq(kind,"model") {error=agent_reply(s,cmd,example_model(j_get(cmd,"request")));}
        else if m_eq(kind,"tool") {
            // A durable host would commit this snapshot before doing any work.
            let snapshot=j_encode(s);let output=example_tool(cmd);
            s=agent_restore(options,j_parse(snapshot));if !s {return 1;}
            let ticket=agent_next(s);
            if !m_eq(j_string(ticket,"kind"),"pending") {return 1;}
            error=agent_result(s,ticket,output);
        }else if m_eq(kind,"done") {m_print(1,j_string(cmd,"answer"));m_print(1,"\n");return 0;}
        else {m_print(2,kind);m_print(2,"\n");return 1;}
        if error {m_print(2,error);m_print(2,"\n");return 1;}
    }
    return 0;
}
