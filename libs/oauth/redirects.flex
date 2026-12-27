import "../json/nodes.flex";
import "../encoding/url.flex";
import "policy.flex";

fn oauth_starts(text, prefix) {
    if !text || !prefix { return 0; }
    let i = 0;
    while load8(prefix + i) {
        if load8(text + i) != load8(prefix + i) { return 0; }
        i = i + 1;
    }
    return 1;
}

// Only registered redirects are ever used. Keep their authority unambiguous,
// reject control bytes and preserve callback parameters other than OAuth's.
fn oauth_valid_callback(uri) {
    if m_len(uri) > 2048 { return 0; }
    let http = oauth_starts(uri, "http://");
    let https = oauth_starts(uri, "https://");
    if !http && !https { return 0; }
    let p = uri + 8 - http;
    let host = p;
    if oauth_starts(p, "[::1]") { p = p + 5; }
    else {
        while (enc_base64_value(load8(p)) >= 0 && load8(p) != 95) || load8(p) == 46 { p = p + 1; }
    }
    if p == host { return 0; }
    let name = m_slice(host, p - host);
    let loopback = m_eq(name, "127.0.0.1") || m_eq(name, "localhost") || m_eq(name, "[::1]");
    if !oauth_redirect_transport(https, http, loopback) { return 0; }
    if load8(p) == 58 {
        p = p + 1;
        let start = p;
        while load8(p) >= 48 && load8(p) <= 57 { p = p + 1; }
        let port = m_number(m_slice(start, p - start));
        if !oauth_valid_port(port) { return 0; }
    }
    if load8(p) && load8(p) != 47 && load8(p) != 63 { return 0; }
    let params = 0;
    while load8(p) {
        let c = load8(p);
        if c <= 32 || c >= 127 || c == 35 || c == 92 { return 0; }
        if c == 63 && !params { params = p + 1; }
        p = p + 1;
    }
    while params && load8(params) {
        let end = params;
        while load8(end) && load8(end) != 61 && load8(end) != 38 { end = end + 1; }
        let key = enc_url_decode(params, end - params, 1);
        if !m_len(key) || m_eq(key, "code") || m_eq(key, "error") || m_eq(key, "iss") || m_eq(key, "state") { return 0; }
        while load8(end) && load8(end) != 38 { end = end + 1; }
        params = end;
        if load8(params) { params = params + 1; }
    }
    return 1;
}

fn oauth_registered_uri(uris, uri) {
    if j_kind(uris) != 3 || !oauth_valid_callback(uri) { return 0; }
    let item = j_first(uris);
    while item {
        if j_kind(item) == 2 && m_eq(j_value(item), uri) { return 1; }
        item = j_next(item);
    }
    return 0;
}

// Public clients may register for codes only or codes with refresh.
// Reject missing code, duplicates and unknown grants. A caller chooses
// its own default before passing the array.
fn oauth_grant_types(grants) {
    if j_kind(grants) != 3 { return -1; }
    let item = j_first(grants);
    let code = 0;
    let refresh = 0;
    while item {
        if j_kind(item) != 2 { return -1; }
        if m_eq(j_value(item), "authorization_code") && !code { code = 1; }
        else if m_eq(j_value(item), "refresh_token") && !refresh { refresh = 1; }
        else { return -1; }
        item = j_next(item);
    }
    if !code { return -1; }
    return refresh;
}

fn oauth_callback_url(uri, code, state, issuer) {
    if !oauth_valid_callback(uri) || !m_len(issuer) || m_len(state) > 2048 { return 0; }
    let p = uri;
    while load8(p) && load8(p) != 63 { p = p + 1; }
    let out = m_buffer();
    m_text(out, uri);
    if load8(p) { m_text(out, "&"); } else { m_text(out, "?"); }
    if code {
        if !m_len(code) || m_len(code) > 2048 { return 0; }
        m_text(out, "code=");
        m_text(out, enc_url_component(code));
    } else { m_text(out, "error=access_denied"); }
    m_text(out, "&state=");
    m_text(out, enc_url_component(state));
    m_text(out, "&iss=");
    m_text(out, enc_url_component(issuer));
    return m_data(out);
}
