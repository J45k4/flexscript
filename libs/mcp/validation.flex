// Closed-object schema subset for MCP inputs. See docs/web-services.md.
// The host hook is optional. It can normalize fields or reject a value,
// and must handle any pattern supplied by the application's schemas.
import "../json/nodes.flex";
import "../json/decimal.flex";
import "../datetime/calendar.flex";
import "../encoding/utf8.flex";
import "policy.flex";

fn mcp_string_valid(spec, text) {
    if !enc_utf8(text) { return 0; }
    let i = 0;
    let length = 0;
    while load8(text + i) {
        if (load8(text + i) & 192) != 128 { length = length + 1; }
        i = i + 1;
    }
    if !mcp_length(length, j_integer(spec, "minLength"), j_get(spec, "maxLength"), j_integer(spec, "maxLength")) { return 0; }
    if j_get(spec, "enum") && !j_includes(j_get(spec, "enum"), text) { return 0; }
    let format = j_string(spec, "format");
    if m_eq(format, "date-time") { return dt_valid(dt_instant(text)); }
    if m_eq(format, "date") { return dt_valid_day(dt_day_number(text)); }
    return !m_len(format);
}

fn mcp_validate_number(spec, value) {
    let n = j_scaled_number(value, 6);
    if n == j_invalid_decimal() { return 0; }
    let min = j_scaled_number(j_get(spec, "minimum"), 6);
    let exclusive = j_scaled_number(j_get(spec, "exclusiveMinimum"), 6);
    let max = j_scaled_number(j_get(spec, "maximum"), 6);
    if (j_get(spec, "minimum") && min == j_invalid_decimal()) ||
        (j_get(spec, "exclusiveMinimum") && exclusive == j_invalid_decimal()) ||
        (j_get(spec, "maximum") && max == j_invalid_decimal()) { return 0; }
    if !mcp_range(n, j_get(spec, "minimum"), min, j_get(spec, "exclusiveMinimum"), exclusive, j_get(spec, "maximum"), max) { return 0; }
    return j_fixed_number(n, 6);
}

fn mcp_validate_object(ctx, spec, value, depth) {
    let properties = j_get(spec, "properties");
    let item = j_first(value);
    while item {
        let field = j_key(item);
        if !j_get(properties, field) { store64(ctx, field); return 0; }
        item = j_next(item);
    }
    let out = j_object();
    let col = j_first(properties);
    while col {
        let field = j_key(col);
        let child = j_get(value, field);
        if !child { child = j_get(col, "default"); }
        if child {
            let checked = mcp_validate_node(ctx, field, col, child, depth + 1);
            if !checked { return 0; }
            j_add(out, field, checked);
        }
        col = j_next(col);
    }
    let required = j_first(j_get(spec, "required"));
    while required {
        if j_kind(required) != 2 { return 0; }
        if !j_get(out, j_value(required)) { store64(ctx, j_value(required)); return 0; }
        required = j_next(required);
    }
    return out;
}

fn mcp_validate_array(ctx, name, spec, value, depth) {
    let max = j_get(spec, "maxItems");
    if !mcp_length(j_count(value), j_integer(spec, "minItems"), max, j_integer(spec, "maxItems")) { return 0; }
    let out = j_array();
    let item = j_first(value);
    while item {
        let checked = mcp_validate_node(ctx, name, j_get(spec, "items"), item, depth + 1);
        if !checked { return 0; }
        j_add(out, 0, checked);
        item = j_next(item);
    }
    return out;
}

fn mcp_validate_node(ctx, name, spec, value, depth) {
    store64(ctx, name);
    let remaining = load64(ctx + 24);
    if depth > 32 || !remaining || j_kind(spec) != 4 || !value { return 0; }
    store64(ctx + 24, remaining - 1);
    let alternatives = j_get(spec, "anyOf");
    if alternatives {
        if j_kind(alternatives) != 3 { return 0; }
        let choice = j_first(alternatives);
        while choice && load64(ctx + 24) {
            let result = mcp_validate_node(ctx, name, choice, value, depth + 1);
            if result { return result; }
            choice = j_next(choice);
        }
        return 0;
    }
    let hook = load64(ctx + 8);
    if hook {
        value = ffi_call(hook, load64(ctx + 16), name, spec, value, depth, 0);
        if !value { return 0; }
    } else if j_get(spec, "pattern") { return 0; }
    let kind = j_kind(value);
    let type = j_string(spec, "type");
    if kind == 4 && m_eq(type, "object") { return mcp_validate_object(ctx, spec, value, depth); }
    if kind == 3 && m_eq(type, "array") { return mcp_validate_array(ctx, name, spec, value, depth); }
    if kind == 2 && m_eq(type, "string") {
        if !mcp_string_valid(spec, j_value(value)) { return 0; }
        return j_text(j_value(value));
    }
    if kind == 5 && m_eq(type, "boolean") { return j_boolean(j_value(value)); }
    if kind == 0 && m_eq(type, "null") { return j_nothing(); }
    if kind == 1 && m_eq(type, "integer") {
        let n = j_value(value);
        if !mcp_range(n, j_get(spec, "minimum"), j_integer(spec, "minimum"), j_get(spec, "exclusiveMinimum"),
            j_integer(spec, "exclusiveMinimum"), j_get(spec, "maximum"), j_integer(spec, "maximum")) { return 0; }
        return j_number(n);
    }
    if m_eq(type, "number") { return mcp_validate_number(spec, value); }
    return 0;
}

// Rebuild arguments in schema order. Neither the input tree nor default
// nodes in the shared catalog are reparented. error is an optional word.
fn mcp_validate(spec, input, hook, context, error) {
    let ctx = m_take(32);
    store64(ctx + 8, hook);
    store64(ctx + 16, context);
    store64(ctx + 24, 65536);
    if !input { input = j_object(); }
    let result = mcp_validate_node(ctx, "arguments", spec, input, 0);
    if error {
        store64(error, 0);
        if !result { store64(error, load64(ctx)); }
    }
    return result;
}
