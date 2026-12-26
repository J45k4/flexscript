// Both SDK JSON backends use the same kind numbers. Host j_get requires a
// real object and j_kind requires a nonzero node, including on malformed input.
fn agj_kind(v) {if !v {return -1;}return j_kind(v);}
fn agj_get(o,key) {if agj_kind(o)!=4 {return 0;}return j_get(o,key);}
// Storage may reorder object fields. Compare values without serializing them.
fn agj_equal(a,b) {
    if a==b {return 1;}
    let k=agj_kind(a);if k!=agj_kind(b) {return 0;}
    if k==2 || k==6 {return agj_eq(j_value(a),j_value(b));}
    if k==3 || k==4 {return agj_collection_equal(a,b);}
    return j_value(a)==j_value(b);
}
fn agent_text(o,key) {
    let v=agj_get(o,key);if agj_kind(v)!=2 {return "";}return j_value(v);
}
fn agent_number(o,key) {
    let v=agj_get(o,key);if agj_kind(v)!=1 {return 0;}return j_value(v);
}
fn agj_at(v,i) {
    if i<0 || i>=load64(v) {return 0;}
    return load64(v+8+i*8);
}
fn agj_append_all(dst,src) {
    let v=agj_items(src);let i=0;
    while i<load64(v) {agj_push(dst,agj_copy(agj_at(v,i)));i=i+1;}
    return dst;
}
fn agj_is(o,key,s) {return agj_eq(agent_text(o,key),s);}
fn agj_put(o,key,s) {return agj_set(o,key,agj_str(s));}
fn agj_word(s) {
    let i=0;
    while load8(s+i) {
        let c=load8(s+i);if c!=32 && c!=9 && c!=10 && c!=13 {return 1;}
        i=i+1;
    }
    return 0;
}
fn agj_id(s) {
    let n=agj_len(s);if !n || n>256 {return 0;}
    let i=0;
    while i<n {let c=load8(s+i);if c<33 || c>126 {return 0;}i=i+1;}
    return 1;
}
fn agj_join(b,s) {
    if !agj_len(s) {return 0;}
    if load8(agj_data(b)) {agj_write(b,"\n\n");}
    agj_write(b,s);return 0;
}
fn agent_message(role,text) {
    let m=j_object();agj_put(m,"role",role);agj_put(m,"content",text);return m;
}
fn agent_input(text) {
    let input=j_array();agj_push(input,agent_message("user",text));return input;
}
fn agent_options(run_id,scope,protocol,model) {
    let o=j_object();agj_put(o,"run_id",run_id);agj_put(o,"scope",scope);
    agj_put(o,"protocol",protocol);agj_put(o,"model",model);return o;
}
fn agl_chat(o) {return agj_is(o,"protocol","chat");}
fn agl_limit(o,key,fallback) {
    if !agj_get(o,key) {return fallback;}return agent_number(o,key);
}
fn agl_range(o,key,lo,hi) {
    let v=agj_get(o,key);
    return !v || (agj_kind(v)==1 && j_value(v)>=lo && j_value(v)<=hi);
}
fn agl_tool_name(o,tool) {
    if agl_chat(o) {tool=agj_get(tool,"function");}
    return agent_text(tool,"name");
}
fn agl_offered(o,kind,name) {
    let tools=agj_get(o,"tools");if agj_kind(tools)!=3 {return 0;}
    let v=agj_items(tools);let i=0;
    while i<load64(v) {
        let t=agj_at(v,i);
        if agj_is(t,"type",kind) && agj_eq(agl_tool_name(o,t),name) {return 1;}
        i=i+1;
    }
    return 0;
}
fn agent_options_error(o) {
    if !agj_id(agent_text(o,"run_id")) || !agj_word(agent_text(o,"scope")) ||
       !agj_word(agent_text(o,"model")) {return "Expected run_id, scope and model strings.";}
    if !agl_chat(o) && !agj_is(o,"protocol","responses") {return "Unknown agent protocol.";}
    if agj_get(o,"instructions") && agj_kind(agj_get(o,"instructions"))!=2 {return "Invalid instructions.";}
    if !agl_range(o,"max_rounds",0,1000000000) || !agl_range(o,"max_calls",1,64) ||
       !agl_range(o,"compact_at",0,1000000000) || !agl_range(o,"retain_bytes",0,4194304) {
        return "Invalid agent limit.";
    }
    if agl_chat(o) && agent_number(o,"compact_at") {return "Chat completions do not support Responses compaction.";}
    let tools=agj_get(o,"tools");if !tools {return 0;}
    if agj_kind(tools)!=3 {return "Expected a tool array.";}
    let v=agj_items(tools);let i=0;
    while i<load64(v) {
        let t=agj_at(v,i);let name=agl_tool_name(o,t);
        if !agj_id(name) || !(agj_is(t,"type","function") || (!agl_chat(o) && agj_is(t,"type","custom"))) {
            return "Invalid tool definition for this protocol.";
        }
        let k=0;
        while k<i {
            if agj_eq(agl_tool_name(o,agj_at(v,k)),name) {return "Repeated tool name.";}
            k=k+1;
        }
        i=i+1;
    }
    return 0;
}

// Register a function once, with the envelope selected by the protocol.
// The executor must still authorize each operation and validate its arguments.
fn agent_function(o,name,description,parameters) {
    if agent_options_error(o) || !agj_id(name) || agj_kind(parameters)!=4 || !description {
        return "Invalid function definition.";
    }
    if agl_offered(o,"function",name) || agl_offered(o,"custom",name) {return "Repeated tool name.";}
    let tool=j_object();agj_put(tool,"type","function");let spec=tool;
    if agl_chat(o) {spec=j_object();agj_set(tool,"function",spec);}
    agj_put(spec,"name",name);agj_put(spec,"description",description);
    agj_set(spec,"parameters",agj_copy(parameters));
    let tools=j_get(o,"tools");if !tools {tools=j_array();agj_set(o,"tools",tools);}
    agj_push(tools,tool);return 0;
}
fn agent_custom(o,name,description) {
    if agent_options_error(o) || agl_chat(o) || !agj_id(name) || !description {
        return "Expected a Responses custom tool.";
    }
    if agl_offered(o,"function",name) || agl_offered(o,"custom",name) {return "Repeated tool name.";}
    let tool=j_object();agj_put(tool,"type","custom");agj_put(tool,"name",name);agj_put(tool,"description",description);
    let tools=j_get(o,"tools");if !tools {tools=j_array();agj_set(o,"tools",tools);}
    agj_push(tools,tool);return 0;
}
