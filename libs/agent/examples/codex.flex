// One prompt, no tools. The caller chooses a ChatGPT login cache and mode.
import "agent/codex";

fn ask(c,model,prompt) {
    let o=codex_options(c,"cli-1","cli",model);if !o {return "Invalid model.";}
    agj_put(o,"instructions","Answer the user's question concisely.");
    let s=agent_start(o,agent_input(prompt));if !s {return "Invalid agent options.";}
    while 1 {
        let cmd=agent_next(s);
        if agj_is(cmd,"kind","done") {m_print(1,agent_text(cmd,"answer"));m_print(1,"\n");return 0;}
        if !agj_is(cmd,"kind","model") && !agj_is(cmd,"kind","compact") {return agent_text(cmd,"kind");}
        if !codex_start(c,s,cmd) || codex_wait(c,s)<0 {return codex_error(c);}
    }
    return 0;
}
fn main(argc,argv) {
    if argc!=5 {
        m_print(2,"Usage: codex-chat AUTH_FILE auto|websocket|http MODEL PROMPT\n");return 2;
    }
    let c=codex_from_file(load64(argv+8),load64(argv+16));
    if !c {m_print(2,"Expected a ChatGPT auth.json and a valid transport mode.\n");return 1;}
    let error=ask(c,load64(argv+24),load64(argv+32));codex_free(c);
    if error {m_print(2,error);m_print(2,"\n");return 1;}
    return 0;
}
