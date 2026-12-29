// Native Codex backend with the SDK's bounded JSON tree.
import "../agent.flex";
import "codex/client.flex";
import "codex/auth.flex";

fn cx_mark() {return m_mark();}
fn cx_reset(mark) {return m_reset(mark);}
fn cx_clear_cache(mark) {
    let b=m_blocks;
    while b!=mark {cx_zero(b+16,load64(b+8)-16);b=load64(b);}
    return m_reset(mark);
}
fn cx_parse(text) {return j_parse(text);}

// The tree writer has an 8 MiB assertion. Preflight projected input, including
// escaped strings and attachments, before passing it to that writer.
fn cx_string_size(s) {
    let n=2;let i=0;
    while load8(s+i) {
        let b=load8(s+i);n=n+1;
        if b<32 {n=n+5;}else if b==34 || b==92 {n=n+1;}
        i=i+1;
    }
    return n;
}
fn cx_tree_size(node) {
    let kind=j_kind(node);
    if kind==2 {return cx_string_size(j_value(node));}
    if kind==6 {return m_len(j_value(node));}
    if kind==1 {return m_len(j_signed(j_value(node)));}
    if kind==0 || kind==5 {return 5;}
    if kind!=3 && kind!=4 {return 8388608;}
    let p=load64(node+16);let n=2;
    while p && n<8388608 {
        if kind==4 {n=n+cx_string_size(load64(p+32))+1;}
        n=n+cx_tree_size(p);p=load64(p+24);if p {n=n+1;}
    }
    return n;
}
fn cx_encodable(body) {return cx_tree_size(body)<=8388583;}
