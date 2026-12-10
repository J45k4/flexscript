// Unit tests for libs/http/url.flex and request header/wire formatting.

import "test";
import "../client.flex";

fn make_url_req(https_only) {
    let r = alloc(512);
    ft_require(r > 0, "alloc request");
    store64(r + 8, -1);
    store64(r + 336, -1);
    let arena = alloc(1048576);
    ft_require(arena > 0, "alloc arena");
    store64(r + 200, arena);
    let limit = 4096;
    store64(r + 72, limit);
    let out = alloc(limit + 1);
    ft_require(out > 0, "alloc output");
    store64(r + 56, out);
    store64(r + 400, hc_alloc(r, 96));
    store64(r + 232, hc_alloc(r, 16384));
    store64(r + 240, hc_alloc(r, 8193));
    store64(r + 472, hc_alloc(r, 2048));
    store64(r + 440, https_only);
    return r;
}

fn test_url_http_and_https() {
    let r = make_url_req(0);
    ft_eq(hc_url(r, "http://example.com/a/b?x=1#frag"), 1, "parse http url");
    ft_str_eq(load64(r + 104), "example.com", "http host");
    ft_str_eq(load64(r + 112), "example.com", "http authority");
    ft_str_eq(load64(r + 120), "/a/b?x=1", "http target strips fragment");
    ft_eq(load64(r + 128), 0, "http not secure");
    ft_str_eq(load64(r + 136), "80", "http default port");

    ft_eq(hc_url(r, "https://api.example.com:8443?k=v"), 1, "parse https url with query");
    ft_str_eq(load64(r + 104), "api.example.com", "https host");
    ft_str_eq(load64(r + 112), "api.example.com:8443", "https authority");
    ft_str_eq(load64(r + 120), "/?k=v", "https query target");
    ft_eq(load64(r + 128), 1, "https secure");
    ft_str_eq(load64(r + 136), "8443", "https explicit port");
    http_client_free(r);

    let r2 = make_url_req(0);
    ft_eq(hc_url(r2, "http://example.com"), 1, "parse url without path");
    ft_str_eq(load64(r2 + 120), "/", "default target is slash");
    ft_eq(hc_url(r2, "http://[::1]:8080/status"), 1, "parse IPv6 literal");
    ft_str_eq(load64(r2 + 104), "::1", "IPv6 host");
    ft_str_eq(load64(r2 + 136), "8080", "IPv6 port");
    ft_str_eq(load64(r2 + 120), "/status", "IPv6 target");
    http_client_free(r2);
    return 0;
}

fn test_url_rejections_and_downgrade() {
    let r = make_url_req(0);
    ft_eq(hc_url(r, ""), 0, "reject empty url");
    ft_eq(hc_url(r, "ftp://example.com/"), 0, "reject ftp scheme");
    ft_eq(hc_url(r, "http://example.com/a b"), 0, "reject space in url");
    ft_eq(hc_url(r, "http://example.com\\a"), 0, "reject backslash in url");
    ft_eq(hc_url(r, "http://:80/"), 0, "reject empty host");
    ft_eq(hc_url(r, "http://example.com:0/"), 0, "reject port 0");
    ft_eq(hc_url(r, "http://example.com:65536/"), 0, "reject port 65536");
    ft_eq(hc_url(r, "http://[::ggg]/"), 0, "reject invalid IPv6");
    http_client_free(r);

    let rs = make_url_req(1);
    ft_eq(hc_url(rs, "http://example.com/"), 0, "https_only rejects http");
    ft_eq(hc_url(rs, "https://example.com/"), 1, "https_only accepts https");
    http_client_free(rs);

    let rd = make_url_req(0);
    ft_eq(hc_url(rd, "https://example.com/"), 1, "initial https succeeds");
    ft_eq(hc_url(rd, "http://example.com/"), 0, "downgrade to http rejected");
    http_client_free(rd);
    return 0;
}

fn test_normal_path_and_redirects() {
    let r = make_url_req(0);
    ft_str_eq(hc_normal_path(r, "/a/b/../c"), "/a/c", "dot-dot segment");
    ft_str_eq(hc_normal_path(r, "/a/./b/."), "/a/b/", "trailing dot segment");
    ft_str_eq(hc_normal_path(r, "/../../x?p=../q"), "/x?p=../q", "query untouched by dot normalization");

    ft_require_eq(hc_url(r, "https://example.com/dir/sub/page.html?old=1"), 1, "base url");
    ft_str_eq(hc_redirect_url(r, "https://other.test/z"), "https://other.test/z", "absolute redirect");
    ft_str_eq(hc_redirect_url(r, "//cdn.example.com/app.js"), "https://cdn.example.com/app.js", "protocol-relative redirect");
    ft_str_eq(hc_redirect_url(r, "/root/../final"), "https://example.com/final", "root-relative normalized");
    ft_str_eq(hc_redirect_url(r, "next.html"), "https://example.com/dir/sub/next.html", "relative sibling");
    ft_str_eq(hc_redirect_url(r, "../up.html"), "https://example.com/dir/up.html", "relative parent");
    ft_str_eq(hc_redirect_url(r, "?page=2"), "https://example.com/dir/sub/page.html?page=2", "query-only redirect");
    ft_eq(hc_redirect_url(r, "javascript:alert(1)"), 0, "reject non-http scheme redirect");
    http_client_free(r);
    return 0;
}

fn test_request_headers_and_wire() {
    let r = make_url_req(0);
    ft_require_eq(hc_url(r, "https://example.com/post"), 1, "base url");
    store64(r + 144, "POST");
    store64(r + 432, 1);
    store64(r + 168, 5);

    ft_eq(hc_request_headers(r, "X-Test: 1\r\nAccept: text/plain"), 1, "valid headers");
    ft_eq(load64(r + 424), 0, "no credentials flag");
    ft_eq(hc_wire(r), 1, "wire format built");
    let wire = load64(r + 216);
    ft_str_starts(wire, "POST /post HTTP/1.1\r\nHost: example.com\r\n", "wire request line and host");
    ft_str_has(wire, "Connection: close\r\n", "wire connection header");
    ft_str_has(wire, "Accept-Encoding: identity\r\n", "wire accept-encoding");
    ft_str_has(wire, "Content-Length: 5\r\n", "wire content-length");

    ft_eq(hc_request_headers(r, "Authorization: Bearer tok"), 1, "auth header accepted");
    ft_eq(load64(r + 424), 1, "credentials flag set");

    ft_eq(hc_request_headers(r, "Host: evil"), 0, "reject Host override");
    ft_eq(hc_request_headers(r, "Content-Length: 5"), 0, "reject Content-Length override");
    ft_eq(hc_request_headers(r, "Transfer-Encoding: chunked"), 0, "reject Transfer-Encoding override");
    ft_eq(hc_request_headers(r, "Connection: keep-alive"), 0, "reject Connection override");
    ft_eq(hc_request_headers(r, "Accept-Encoding: gzip"), 0, "reject Accept-Encoding override");
    ft_eq(hc_request_headers(r, "Bad Header: 1"), 0, "reject space in header name");
    http_client_free(r);
    return 0;
}
