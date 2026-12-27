import "auth";
import "oauth";
import "mcp";
import "datetime";
import "encoding";
import "http/request.flex";
import "monolith/requests.flex";
import "permissions.flex";

global checks = 0;
fn expect(ok, label) {
    m_assert(ok, label);
    checks = checks + 1;
    return 1;
}

fn encoding_cases() {
    expect(m_eq(enc_base64url("Hello?", 6), "SGVsbG8_"), "url-safe alphabet");
    expect(m_eq(enc_base64url("", 0), ""), "empty Base64");
    expect(!enc_base64url_decode("AB") && !enc_base64url_decode("AAB"), "trailing bits");
    expect(!enc_base64url_decode("a") && !enc_base64url_decode("++//") && !enc_base64url_decode("Zg=="), "invalid input");
    expect(enc_base64url_size("Zg") == 1 && m_eq(enc_base64url_decode("Zg"), "f"), "one byte");
    let bytes = m_take(256);
    let i = 0;
    while i < 256 { store8(bytes + i, i); i = i + 1; }
    let encoded = enc_base64url(bytes, 256);
    let copy = enc_base64url_decode(encoded);
    expect(copy && enc_base64url_size(encoded) == 256, "binary length");
    i = 0;
    while i < 256 { expect(load8(copy + i) == i, "binary round trip"); i = i + 1; }
    expect(m_eq(enc_url_component("a +/ä~"), "a%20%2B%2F%C3%A4~"), "component encoding");
    expect(m_eq(enc_url_decode("a+b", 3, 0), "a+b") && m_eq(enc_url_decode("a+b", 3, 1), "a b"), "plus mode");
    expect(!enc_url_decode("%00", 3, 0) && !enc_url_decode("%", 1, 0) && !enc_url_decode("%FG", 3, 0), "bad escape");
    expect(!enc_url_decode("%C0%80", 6, 1) && !enc_url_decode("%ED%A0%80", 9, 0), "invalid UTF-8");
    expect(j_scaled("1.2345675", 6) == 1234568 && j_scaled("-15e-3", 2) == -2, "decimal rounding");
    expect(j_scaled("1e40", 0) == j_invalid_decimal() && j_scaled("9007199254740991.5", 0) == j_invalid_decimal(), "decimal overflow");
    expect(m_eq(j_encode(j_fixed_number(-32001, 6)), "-0.032001"), "negative decimal");
    let bad = m_slice("{}!x", 4);
    store8(bad + 2, 0);
    expect(!j_parse_bytes(bad, 4), "embedded NUL in JSON");
    return 1;
}

fn date_cases() {
    expect(dt_instant("1969-12-31T23:59:59.999Z") == -1, "negative fractional instant");
    expect(m_eq(dt_iso(-1), "1969-12-31T23:59:59.999Z"), "negative fraction formatting");
    expect(dt_instant("1970-01-01T05:30:00+05:30") == 0, "offset");
    expect(dt_instant("0001-01-01T00:00:00Z") == -62135596800000, "lower limit");
    expect(dt_instant("9999-12-31T23:59:59.999Z") == 253402300799999, "upper limit");
    expect(dt_instant("0001-01-01T00:00:00+00:01") == dt_invalid(), "earlier than limit");
    expect(dt_instant("9999-12-31T23:59:59-00:01") == dt_invalid(), "later than limit");
    expect(dt_day_number("1900-02-29") == dt_invalid() && dt_valid_day(dt_day_number("2000-02-29")), "calendar leap rule");
    expect(!dt_zone_exists("../etc/passwd") && !dt_zone_exists("/etc/passwd") && !dt_zone_exists("zone.tab"), "zone names");
    expect(dt_zone_exists("Europe/Helsinki") && dt_set_zone("Europe/Helsinki"), "Helsinki time zone data");
    let gap = dt_instant("2026-03-29T03:30:00Z");
    expect(dt_zoned_instant(gap, 7200000) == gap - 7200000, "skipped local time moves forward");
    let fold = dt_instant("2026-10-25T03:30:00Z");
    expect(dt_zoned_instant(fold, 10800000) == fold - 10800000, "first repeated hour");
    expect(dt_zoned_instant(fold, 7200000) == fold - 7200000, "second repeated hour");
    let spring = dt_preset("yesterday", dt_instant("2026-03-30T12:00:00Z"));
    let autumn = dt_preset("yesterday", dt_instant("2026-10-26T12:00:00Z"));
    expect(spring && dt_period_to(spring) - dt_period_from(spring) == 23 * 3600000, "spring day");
    expect(autumn && dt_period_to(autumn) - dt_period_from(autumn) == 25 * 3600000, "autumn day");
    expect(dt_set_zone("UTC"), "restore test zone");
    let monday = dt_preset("this_week", dt_instant("1969-12-27T09:00:00Z"));
    expect(monday && dt_period_from(monday) == dt_instant("1969-12-22T00:00:00Z"), "Monday before epoch");
    expect(!dt_preset("unknown", 0) && !dt_preset("last_year", -62135596800000), "invalid period");
    let ms = -2001;
    while ms <= 2001 {
        let part = dt_millis(ms);
        expect(part >= 0 && part < 1000 && dt_epoch_seconds(ms) * 1000 + part == ms, "millisecond normalization");
        ms = ms + 1;
    }
    return 1;
}

fn interval_cases() {
    let set = dt_intervals(0, 100, 4);
    expect(set && dt_add_interval(set, -10, 30, 11) && dt_add_interval(set, 10, 17, 12), "clipping");
    expect(!dt_add_interval(set, 9, 90, 99) && !dt_add_interval(set, 100, 10, 99), "reject disorder");
    expect(dt_add_interval(set, 12, 45, 13) && dt_add_interval(set, 70, 90, 14), "append");
    expect(!dt_add_interval(set, 91, 94, 15), "capacity");
    let gaps = dt_interval_page(set, 0, 1, 0, 1);
    expect(dt_match_count(gaps) == 1 && dt_match_more(gaps), "gap pagination");
    expect(dt_match_from(dt_match(gaps, 0)) == 45 && dt_match_to(dt_match(gaps, 0)) == 70, "gap union");
    gaps = dt_interval_page(set, 0, 1, 1, 2);
    expect(!dt_match_more(gaps) && dt_match_to(dt_match(gaps, 0)) == 100 && !dt_match(gaps, 1), "final gap");
    let pairs = dt_interval_page(set, 1, 5, 0, 4);
    expect(dt_match_count(pairs) == 3 && !dt_match_more(pairs), "nested pair count");
    let pair = dt_match(pairs, 2);
    expect(dt_match_first(pair) == 12 && dt_match_second(pair) == 13 && dt_match_to(pair) == 17, "opaque pair tags");
    expect(!dt_interval_page(set, 1, 0, 0, 4) && !dt_interval_page(set, 1, 1, -1, 4), "invalid pagination");
    expect(dt_clip_ms(1, 20, 20, 30) == 0 && dt_clip_ms(5, 40, 20, 30) == 10, "half-open");
    return 1;
}

fn auth_cases() {
    expect(auth_crypto_init(), "libsodium");
    let issued = auth_issue("key_", 100, 1000);
    expect(issued && auth_expires(issued) == 1100, "bounded lifetime");
    let token = auth_secret(issued);
    expect(m_len(token) == 47 && m_len(auth_hash(issued)) == 64 && auth_secure_equal(auth_digest(token), auth_hash(issued)), "opaque token");
    let header = m_cat("Bearer ", token);
    expect(m_eq(auth_bearer(header, "key_"), token) && !auth_bearer(header, "api_"), "prefix binding");
    expect(!auth_issue("", -1, 0) && !auth_issue("", 253402300799999, 1), "invalid lifetime");
    expect(m_eq(auth_cookie("a=1; id=hello; k=2", "id"), "hello") && !m_len(auth_cookie("id=a; id=b", "id")), "ambiguous cookie");
    expect(!auth_password_valid("       ", 4) && !auth_password_valid("äö", 3), "minimum password length");
    let hash = auth_password_hash("Kävely123", 8);
    expect(hash && auth_password_matches(hash, "Kävely123", 0), "password round trip");
    expect(!auth_password_matches(hash, "another", 0) && !auth_password_matches(0, "Kävely123", hash), "negative and dummy verification");
    let rates = auth_rate_table(1, 2);
    let slot = auth_rate_slot(rates, "one", 0, 60);
    expect(slot && auth_rate_take(slot, 0, 1) && !auth_rate_take(slot, 0, 1), "rate limit");
    expect(auth_rate_take(slot, 1, 2) && !auth_rate_take(slot, 2, 1), "rate lanes");
    expect(!auth_rate_slot(rates, "two", 59, 60), "saturated table");
    expect(auth_rate_slot(rates, "one", 59, 60) == slot && !auth_rate_check(slot, 0, 1), "stable window");
    expect(auth_rate_clear(slot, 0) && auth_rate_take(slot, 0, 1), "successful login reset");
    expect(auth_rate_slot(rates, "two", 60, 60) == slot && auth_rate_take(slot, 0, 1), "reuse expired slot");
    let challenges = auth_challenges(2);
    let first = auth_challenge_issue(challenges, "https://a.test", "login", 10, 5);
    let second = auth_challenge_issue(challenges, "https://a.test", "login", 12, 5);
    expect(!auth_secure_equal(first, second), "reissue invalidates old challenge");
    expect(!auth_challenge_take(challenges, "https://a.test", "login/other", 14), "session binding");
    expect(!auth_challenge_take(challenges, "https://b.test", "login", 14), "origin binding");
    expect(auth_secure_equal(second, auth_challenge_take(challenges, "https://a.test", "login", 15)), "consume current challenge");
    expect(!auth_challenge_take(challenges, "https://a.test", "login", 15), "one use");
    auth_challenge_issue(challenges, "https://a.test", "login", 20, 2);
    expect(!auth_challenge_take(challenges, "https://a.test", "login", 22), "expire at boundary");
    expect(!auth_challenge_take(challenges, "https://a.test", "login", 21), "expired challenge stays consumed");
    return 1;
}

fn oauth_cases() {
    let verifier = "0123456789abcdefghijklmnopqrstuvwxyz-._~ABC";
    let challenge = "uboYUqpnBOR-hxVhitFnHJWVZvvO5dnnRhVNTp7LpnU";
    expect(oauth_verify_pkce(challenge, verifier), "S256 standard verifier alphabet");
    expect(!oauth_verify_pkce(challenge, m_slice(verifier, 42)) && !oauth_verify_pkce(challenge, m_cat(verifier, "+")), "bad verifier");
    expect(oauth_valid_callback("https://a.test/callback?ok=1") && oauth_valid_callback("http://[::1]:4000/"), "HTTPS and loopback");
    expect(!oauth_valid_callback("http://a.test/callback") && !oauth_valid_callback("http://localhost:65536/"), "invalid authority");
    expect(!oauth_valid_callback("https://a.test/cb?%63ode=x") && !oauth_valid_callback("https://a.test/cb?iss=x"), "reserved keys");
    expect(!oauth_valid_callback("https://user@a.test/") && !oauth_valid_callback("https://a.test/#x"), "callback boundaries");
    let uris = j_parse("[\"https://a.test/cb\"]");
    expect(oauth_registered_uri(uris, "https://a.test/cb") && !oauth_registered_uri(uris, "https://a.test/cb/"), "exact callback");
    expect(m_eq(oauth_callback_url("https://a.test/cb?v=1", "x", "a & b", "https://s.test"),
        "https://a.test/cb?v=1&code=x&state=a%20%26%20b&iss=https%3A%2F%2Fs.test"), "callback escaping");
    expect(oauth_grant_types(j_parse("[\"authorization_code\"]")) == 0 && oauth_grant_types(j_parse("[\"refresh_token\"]")) == -1, "code-only");
    expect(oauth_grant_types(j_parse("[\"refresh_token\",\"authorization_code\"]")) == 1, "rotation registration");
    expect(oauth_grant_types(j_parse("[\"authorization_code\",\"authorization_code\"]")) == -1, "reject duplicate grants");
    let pair = oauth_issue(100, "a_", 1000, "r_", 5000, 0, 0, 0);
    expect(pair && !oauth_refresh_token(pair) && !j_get(oauth_token_response(pair, "read"), "refresh_token"), "no unregistered refresh");
    pair = oauth_issue(100, "a_", 1000, "r_", 5000, 1, 0, 0);
    let first = oauth_refresh_token(pair);
    expect(first && auth_expires(first) == 5100, "initial deadline");
    let rotated = oauth_issue(1200, "a_", 1000, "r_", 5000, 1, 1, auth_expires(first));
    expect(rotated && auth_expires(oauth_refresh_token(rotated)) == 5100, "rotation preserves deadline");
    expect(!auth_secure_equal(auth_hash(first), auth_hash(oauth_refresh_token(rotated))), "new refresh secret");
    expect(!oauth_issue(5100, "a_", 1000, "r_", 5000, 1, 1, 5100), "deny expired rotation");
    expect(!oauth_issue(100, "a_", 1000, "r_", 5000, 0, 1, 5100), "deny rotation when disabled");
    return 1;
}

fn mcp_cases() {
    let index = mcp_scope_index("a b c");
    expect(index && !mcp_scope_index("a b a") && !mcp_scope_index("a b\tc"), "scope registry");
    expect(mcp_scope_mask(index, "b c b") == 6 && mcp_scope_mask(index, "z") == -1, "scope mask");
    expect(m_eq(mcp_scope_names(index, "b a c b", 6), "b c"), "deduplicate in order");
    let registry = mcp_registry(index);
    let tool = j_parse("{\"name\":\"sum\",\"inputSchema\":{\"type\":\"object\"},\"_meta\":{\"securitySchemes\":[{\"type\":\"oauth2\",\"scopes\":[\"a\",\"b\"]},{\"type\":\"oauth2\",\"scopes\":[\"a\",\"c\"]}]}}");
    let other = j_parse("{\"name\":\"open\",\"inputSchema\":{\"type\":\"object\"}}");
    let bad = j_parse("{\"name\":\"bad\",\"inputSchema\":{\"type\":\"object\"},\"_meta\":{\"securitySchemes\":[{\"type\":\"oauth2\",\"scopes\":[\"missing\"]}]}}");
    expect(mcp_register(registry, tool, 0, 100) && !mcp_register(registry, tool, 0, 101), "duplicate registration");
    expect(!mcp_register(registry, bad, 1, 200) && !mcp_register(registry, other, 0, 300), "fail closed registration");
    expect(mcp_register(registry, other, 1, 300), "explicit open");
    let entry = mcp_registration(registry, "sum");
    expect(entry && mcp_tool_tag(entry) == 100 && mcp_required_bits(entry) == 3 && mcp_scheme_bits(entry, 1) == 5, "combined requirements");
    expect(!mcp_authorized(entry, 1) && mcp_authorized(entry, 3) && mcp_authorized(entry, 5) && !mcp_authorized(entry, 6), "scope alternatives");
    expect(mcp_granted_scheme(entry, 7) == 0 && mcp_granted_scheme(entry, 5) == 1, "first qualifying scheme");
    expect(mcp_granted_scheme(entry, 6) == -1 && mcp_granted_scheme(0, 7) == -1, "no qualifying scheme");
    expect(!mcp_authorized_for(entry, 3, 1) && !mcp_authorized_for(entry, 7, 2), "specific permission scheme");
    expect(!mcp_authorized(0, 7) && !mcp_authorized(entry, -1), "unknown tool and scope");
    expect(mcp_authorized(mcp_registration(registry, "open"), 0), "open access");
    expect(j_count(j_get(mcp_list_tools(registry), "tools")) == 2, "discovery");
    let many = j_parse("{\"name\":\"many\",\"inputSchema\":{\"type\":\"object\"},\"_meta\":{\"securitySchemes\":[]}}");
    let schemes = j_get(j_get(many, "_meta"), "securitySchemes");
    let i = 0;
    while i < 63 {
        j_add(schemes, 0, j_parse("{\"type\":\"oauth2\",\"scopes\":[\"a\"]}"));
        i = i + 1;
    }
    j_add(schemes, 0, j_parse("{\"type\":\"oauth2\",\"scopes\":[\"c\"]}"));
    expect(mcp_register(registry, many, 0, 400), "64 alternatives");
    let last = mcp_registration(registry, "many");
    expect(mcp_granted_scheme(last, 4) == 63 && mcp_granted_scheme(last, 1) == 0, "last and first alternative");
    expect(mcp_granted_scheme(last, 2) == -1, "64 denials");
    let large = j_parse(j_encode(many));
    j_put(large, "name", j_text("too many"));
    j_add(j_get(j_get(large, "_meta"), "securitySchemes"), 0, j_parse("{\"type\":\"oauth2\",\"scopes\":[\"b\"]}"));
    expect(!mcp_register(registry, large, 0, 500), "65 alternatives");
    let schema = j_parse("{\"type\":\"object\",\"properties\":{\"sum\":{\"type\":\"number\",\"minimum\":-1,\"maximum\":10},\"count\":{\"type\":\"integer\",\"exclusiveMinimum\":0,\"default\":7},\"notes\":{\"type\":\"array\",\"minItems\":1,\"maxItems\":2,\"items\":{\"anyOf\":[{\"type\":\"null\"},{\"type\":\"string\",\"enum\":[\"ä\",\"ok\"],\"maxLength\":2}]}}},\"required\":[\"sum\",\"notes\"]}");
    let error = m_take(8);
    let input = j_parse("{\"notes\":[null,\"ä\"],\"sum\":-1e-3}");
    let parsed = mcp_validate(schema, input, 0, 0, error);
    expect(parsed && !load64(error) && m_eq(j_encode(parsed), "{\"sum\":-0.001000,\"count\":7,\"notes\":[null,\"ä\"]}"), "nested canonical inputs");
    expect(!j_get(input, "count") && j_integer(j_get(j_get(schema, "properties"), "count"), "default") == 7, "immutable defaults");
    expect(!mcp_validate(schema, j_parse("{\"sum\":0}"), 0, 0, error) && m_eq(load64(error), "notes"), "required field");
    expect(!mcp_validate(schema, j_parse("{\"notes\":[null],\"sum\":0,\"count\":0}"), 0, 0, error) && m_eq(load64(error), "count"), "exclusive bound");
    expect(!mcp_validate(schema, j_parse("{\"notes\":[],\"sum\":0}"), 0, 0, error), "min items");
    expect(!mcp_validate(schema, j_parse("{\"notes\":[\"no\"],\"sum\":0}"), 0, 0, error), "enum");
    expect(!mcp_validate(schema, j_parse("{\"extra\":1}"), 0, 0, error) && m_eq(load64(error), "extra"), "unknown argument");
    expect(!mcp_validate(schema, j_parse("{\"notes\":[null],\"sum\":-1.000001}"), 0, 0, error), "decimal minimum");
    expect(!mcp_validate(j_parse("{\"type\":\"string\",\"pattern\":\".*\"}"), j_text("x"), 0, 0, 0), "explicit pattern hook required");
    return 1;
}

fn form_cases() {
    let form = "name=A+B&empty=";
    expect(web_form(form, m_len(form)) && web_field_count == 2, "decode form");
    expect(m_eq(web_get("name"), "A B") && web_has("empty") && !web_has("missing"), "form values");
    let duplicate = "x=1&%78=2";
    expect(!web_form(duplicate, m_len(duplicate)), "duplicate decoded key");
    expect(!web_field_count && !web_has("x") && !web_has("name"), "failed form clears fields");
    let fields = m_buffer();
    let i = 0;
    while i < 64 {
        m_text(fields, m_cat(m_int(i), "=1&"));
        i = i + 1;
    }
    expect(web_form(m_data(fields), m_len(m_data(fields))) && m_eq(web_get("63"), "1"), "last form slot");
    m_text(fields, "64=2");
    expect(!web_form(m_data(fields), m_len(m_data(fields))) && !web_field_count, "oversize form");
    expect(!web_form(0, 3) && web_form(0, 0), "invalid and empty form spans");
    return 1;
}

fn main() {
    permission_cases();
    form_cases();
    encoding_cases();
    date_cases();
    interval_cases();
    auth_cases();
    oauth_cases();
    mcp_cases();
    m_print(1, m_cat("Web services native checks: ", m_cat(m_int(checks), "\n")));
    return 0;
}
