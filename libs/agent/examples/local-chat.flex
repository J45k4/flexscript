// A synchronous host for a local Chat Completions server. The library itself
// never opens a socket. This example exposes one read-only tool and no secrets.
import "agent";
import "http";

fn local_model(url,body) {
    j_add(body,"stream",j_new(5,0));
    let bytes=j_encode(body);let options=http_client_options();
    store64(options+8,262144);
    let req=http_client_start("POST",url,"Content-Type: application/json\r\n",bytes,m_len(bytes),options);
    http_client_options_free(options);
    if !req {return 0;}
    let reply=0;
    if http_client_wait(req)>0 && http_client_status(req)==200 {
        let n=http_client_size(req);let text=m_slice(http_client_data(req),n);
        if m_len(text)==n {reply=j_parse(text);}
    }
    http_client_free(req);return reply;
}
fn local_tool(cmd) {
    if !m_eq(j_string(cmd,"name"),"byte_count") {return "Unknown tool.";}
    let args=j_parse(j_string(cmd,"input"));
    let text=j_get(args,"text");
    if j_kind(text)!=2 {return "Expected a text string.";}
    return m_int(m_len(j_value(text)));
}
fn main(argc,argv) {
    if argc!=4 {m_print(2,"Usage: local-chat PORT MODEL PROMPT\n");return 2;}
    let port=m_number(load64(argv+8));if port<1 || port>65535 {return 2;}
    let url=m_cat("http://127.0.0.1:",m_cat(m_int(port),"/v1/chat/completions"));
    let o=agent_options("local-1","local/demo","chat",load64(argv+16));
    let schema=j_parse("{\"type\":\"object\",\"properties\":{\"text\":{\"type\":\"string\"}},\"required\":[\"text\"],\"additionalProperties\":false}");
    if agent_function(o,"byte_count","Count the UTF-8 bytes in text.",schema) {return 1;}
    let s=agent_start(o,agent_input(load64(argv+24)));if !s {return 1;}
    while 1 {
        let cmd=agent_next(s);let kind=agent_text(cmd,"kind");let error=0;
        if m_eq(kind,"model") {
            let raw=local_model(url,j_get(cmd,"request"));
            if !raw {error="Local model request failed.";}else {error=agent_reply(s,cmd,raw);}
        }else if m_eq(kind,"tool") {error=agent_result(s,cmd,local_tool(cmd));}
        else if m_eq(kind,"done") {m_print(1,agent_text(cmd,"answer"));m_print(1,"\n");return 0;}
        else {error=kind;}
        if error {m_print(2,error);m_print(2,"\n");return 1;}
    }
    return 0;
}
