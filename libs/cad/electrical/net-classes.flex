// Merge a separately authored schematic class into a board's net rules.
// Routing limits may be tightened locally. Physical model inputs such as
// rise time and delay remain per-net overrides.
import "erc-common.flex";

fn pc_combine_rule(board,to,key,base) {
    let own=j_get(to,key);if !base {return 1;}
    if !own {j_add(to,key,j_parse(j_encode(base)));return 1;}
    if m_eq(key,"allowed_layers") {
        if j_kind(own)!=3 || j_kind(base)!=3 {return cg_fail("allowed_layers must be an array");}
        let keep=j_array();let layer=er_first(base);
        while layer && !cg_error {
            if j_kind(layer)!=2 || !pc_layer(board,j_value(layer)) {return cg_fail("Invalid class layer in allowed_layers");}
            layer=load64(layer+24);
        }
        layer=er_first(own);
        while layer {
            if j_kind(layer)!=2 || !pc_layer(board,j_value(layer)) {return cg_fail("Only copper layer names belong in allowed_layers");}
            if er_string_list_has(base,j_value(layer)) {j_add(keep,0,j_text(j_value(layer)));}
            layer=load64(layer+24);
        }
        cg_j_set(to,key,keep);return 1;
    }
    let lower=m_eq(m_slice(key,3),"min") || m_eq(key,"clearance") || m_eq(key,"current_ma");
    let upper=m_eq(m_slice(key,3),"max") || m_eq(key,"tolerance_ohm");
    if !lower && !upper {return 1;}
    let a=j_value(base);let b=j_value(own);
    if j_kind(base)!=1 || j_kind(own)!=1 {a=cg_number(base);b=cg_number(own);}
    if (lower && a>b) || (upper && a<b) {cg_j_set(to,key,j_parse(j_encode(base)));}
    return !cg_error;
}
fn pc_class_binding(board,rules,nets,e) {
    if !j_get(e,"net_classes") {return rules;}
    let classes=pnr_classes(e);let net=er_list(e,"nets");
    let keys=j_parse(pc_route_rule_keys());
    while net && !cg_error {
        let name=j_string(net,"name");let profile=pnr_rule(classes,net);
        if profile && pc_net(nets,name) {
            let rule=j_integer(rules,name);let row=j_object();
            if rule {row=j_parse(j_encode(rule));}else {cg_j_text(row,"net",name);}
            let k=er_first(keys);
            while k && !cg_error {
                pc_combine_rule(board,row,j_value(k),j_get(profile,j_value(k)));k=load64(k+24);
            }
            cg_j_int(rules,name,row);
        }
        net=load64(net+24);
    }
    return rules;
}
