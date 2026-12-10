// Unit tests for libs/http/parser.flex (status line, headers, chunked, limits, rejections).

import "test";
import "../client.flex";

fn make_parse_req(limit, allow_trunc, is_head) {
    let r = alloc(512);
    ft_require(r > 0, "alloc request");
    store64(r + 8, -1);
    store64(r + 336, -1);
    let arena = alloc(1048576);
    ft_require(arena > 0, "alloc arena");
    store64(r + 200, arena);
    store64(r + 72, limit);
    let out = alloc(limit + 1);
    ft_require(out > 0, "alloc output");
    store64(r + 56, out);
    store64(r + 400, hc_alloc(r, 96));
    store64(r + 232, hc_alloc(r, 16384));
    store64(r + 240, hc_alloc(r, 8193));
    store64(r + 472, hc_alloc(r, 2048));
    store64(r + 80, allow_trunc);
    store64(r + 416, is_head);
    store64(r, 5);
    hc_reset_response(r);
    return r;
}

fn feed_str(r, s) {
    return hc_receive_bytes(r, s, net_length(s));
}

fn feed_byte_by_byte(r, s) {
    let n = net_length(s);
    let i = 0;
    while i < n && load64(r) == 5 {
        hc_receive_bytes(r, s + i, 1);
        i = i + 1;
    }
    return 0;
}

fn test_content_length_and_headers() {
    let r = make_parse_req(4096, 0, 0);
    feed_byte_by_byte(r, "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nX-Custom:   spaced  \r\nContent-Length: 5\r\n\r\nhello");
    ft_eq(load64(r), 6, "state is complete");
    ft_eq(http_client_status(r), 200, "status 200");
    ft_eq(http_client_size(r), 5, "body size 5");
    ft_str_eq(http_client_data(r), "hello", "body content");
    ft_str_eq(http_client_header(r, "content-type"), "text/plain", "header lookup lowercase");
    ft_str_eq(http_client_header(r, "X-CUSTOM"), "spaced", "header lookup trimmed & case-insensitive");
    ft_eq(http_client_header(r, "missing"), 0, "missing header returns 0");
    http_client_free(r);
    return 0;
}

fn test_chunked_encoding_and_trailers() {
    let r = make_parse_req(4096, 0, 0);
    feed_byte_by_byte(r, "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5;ext=1\r\nHello\r\n6\r\n world\r\n0\r\nX-Trailer: ok\r\n\r\n");
    ft_eq(load64(r), 6, "chunked complete");
    ft_eq(http_client_status(r), 200, "chunked status 200");
    ft_eq(http_client_size(r), 11, "chunked body size");
    ft_str_eq(http_client_data(r), "Hello world", "chunked body data");
    ft_eq(http_client_header(r, "x-trailer"), 0, "trailer validated and not exposed as response header");
    http_client_free(r);
    return 0;
}

fn test_interim_100_and_204_and_head() {
    let r = make_parse_req(4096, 0, 0);
    feed_str(r, "HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok");
    ft_eq(load64(r), 6, "100 then 200 complete");
    ft_eq(http_client_status(r), 200, "final status 200");
    ft_str_eq(http_client_data(r), "ok", "final body");
    http_client_free(r);

    let r204 = make_parse_req(4096, 0, 0);
    feed_str(r204, "HTTP/1.1 204 No Content\r\n\r\n");
    ft_eq(load64(r204), 6, "204 complete immediately");
    ft_eq(http_client_status(r204), 204, "status 204");
    ft_eq(http_client_size(r204), 0, "204 size 0");
    http_client_free(r204);

    let rhead = make_parse_req(4096, 0, 1);
    feed_str(rhead, "HTTP/1.1 200 OK\r\nContent-Length: 999\r\n\r\n");
    ft_eq(load64(rhead), 6, "HEAD completes without reading body");
    ft_eq(http_client_status(rhead), 200, "HEAD status 200");
    ft_eq(http_client_size(rhead), 0, "HEAD body size 0");
    http_client_free(rhead);
    return 0;
}

fn test_body_limit_and_truncation() {
    let r1 = make_parse_req(4, 0, 0);
    feed_str(r1, "HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nhello");
    ft_eq(load64(r1), 7, "exceeding limit fails when truncation disabled");
    ft_str_has(http_client_error(r1), "exceeds", "limit error message");
    http_client_free(r1);

    let r2 = make_parse_req(4, 1, 0);
    feed_str(r2, "HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nhello");
    ft_eq(load64(r2), 6, "truncation completes");
    ft_eq(http_client_truncated(r2), 1, "truncated flag set");
    ft_eq(http_client_size(r2), 4, "truncated size 4");
    ft_str_eq(http_client_data(r2), "hell", "truncated prefix");
    http_client_free(r2);
    return 0;
}

fn test_malformed_and_forbidden_responses() {
    let cases = alloc(7 * 8);
    store64(cases + 0, "HTTP/1.1 200 OK\r\nContent-Length: 5\r\nTransfer-Encoding: chunked\r\n\r\n");
    store64(cases + 8, "HTTP/1.1 200 OK\r\nContent-Length: 1\r\nContent-Length: 1\r\n\r\na");
    store64(cases + 16, "HTTP/1.0 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n");
    store64(cases + 24, "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n0\r\nContent-Length: 0\r\n\r\n");
    store64(cases + 32, "HTTP/1.1 200 OK\n\n");
    store64(cases + 40, "HTTP/1.1 200 OK\r\nContent-Encoding: gzip\r\nContent-Length: 0\r\n\r\n");
    store64(cases + 48, "HTTP/1.1 999 Bad\r\n\r\n");

    let i = 0;
    while i < 7 {
        let r = make_parse_req(4096, 0, 0);
        feed_str(r, load64(cases + i * 8));
        ft_eq(load64(r), 7, "malformed response enters failed state");
        http_client_free(r);
        i = i + 1;
    }
    return 0;
}
