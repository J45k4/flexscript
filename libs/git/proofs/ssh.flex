// Check the production URL, wire and SSH decisions. All input bytes,
// sizes and session fields are symbolic unless constrained below.
import "../ssh-wire.flex";

// A byte contributes either the original byte inside single quotes, or
// a quote, backslash, escaped literal and reopening quote. A rejected
// byte cannot partially emit an escape. The final quote has its own slot.
requires writable_bytes(4096, 4);
reads bytes(4096, 4);
modifies bytes(4096, 4);
ensures (result >= 0) == (used >= 0 && used <= 32766 && b >= 32 && b <= 255
    && b != 127 && ((b != 39 && b != 33) || used <= 32763));
ensures result == -1 || (result > used && result + 1 <= 32768);
ensures result >= 0 || (forall i in 0..4: load8(4096 + i) == old(load8(4096 + i)));
ensures result < 0 || b == 39 || b == 33 || (result == used + 1 && load8(4096) == b
    && (forall i in 1..4: load8(4096 + i) == old(load8(4096 + i))));
ensures result < 0 || (b != 39 && b != 33) || (result == used + 4
    && load8(4096) == 39 && load8(4097) == 92 && load8(4098) == b && load8(4099) == 39);
fn gr_prove_quote_byte(used, b) { return gr_ssh_quote_byte(4096, used, b); }

spec fn gr_spec_hex(b) {
    if b >= 48 && b <= 57 { return b - 48; }
    if b >= 97 && b <= 102 { return b - 87; }
    if b >= 65 && b <= 70 { return b - 55; }
    return -1;
}

// A short escape must fail without reading even its first digit.
requires remaining < 2;
reads nothing;
modifies nothing;
ensures result == -1;
fn gr_prove_short_escape(p, remaining) { return gr_ssh_unescape(p, remaining); }

requires readable_bytes(4096, 2) && remaining >= 2;
reads bytes(4096, 2);
modifies nothing;
ensures result >= -1 && result <= 255;
ensures (result < 0) == (gr_spec_hex(load8(4096)) < 0 || gr_spec_hex(load8(4097)) < 0);
ensures result < 0 || result == (gr_spec_hex(load8(4096)) << 4) + gr_spec_hex(load8(4097));
fn gr_prove_escape(remaining) { return gr_ssh_unescape(4096, remaining); }

// Git length includes the four-byte header. 0000 is the only acceptable
// special packet in this protocol. Reject invalid digits and empty data.
requires readable_bytes(4096, 4);
reads bytes(4096, 4);
spec fn gr_spec_rejected() {
    let a = gr_spec_hex(load8(4096));
    let b = gr_spec_hex(load8(4097));
    let c = gr_spec_hex(load8(4098));
    let d = gr_spec_hex(load8(4099));
    if a < 0 || b < 0 || c < 0 || d < 0 { return 1; }
    return (a == 0 && b == 0 && c == 0 && d >= 1 && d <= 4)
        || (a == 15 && b == 15 && c == 15 && d != 0);
}

requires readable_bytes(4096, 4);
reads bytes(4096, 4);
modifies nothing;
ensures result >= -1 && result <= 65516;
ensures (result < 0) == gr_spec_rejected();
ensures (result == 0) == (forall i in 0..4: load8(4096 + i) == 48);
ensures result <= 0 || (forall i in 0..4:
    (((result + 4) >> (12 - 4 * i)) & 15) == gr_spec_hex(load8(4096 + i)));
fn gr_prove_payload() {
    let size = gr_ssh_payload(4096);
    let data = gr_ssh_data(4096);
    let end = 4096 + gr_ssh_size() - 32768;
    assert size < 0 || data + size < end;
    return size;
}

// Any positive read advances the cursor, never crosses the data buffer
// and is maximal for the requested size and remaining data.
reads nothing;
modifies nothing;
ensures (result > 0) == (at >= 0 && at < end && end <= 32768 && size > 0);
ensures result == -1 || (result <= size && at + result > at && at + result <= end);
ensures result == -1 || result == size || at + result == end;
fn gr_prove_read_count(at, end, size) { return gr_ssh_read_count(at, end, size); }

// Adjacent bytes in advertised refs cannot introduce a hidden component,
// empty component, parent traversal or reflog expression.
reads nothing;
modifies nothing;
ensures result == (b > 32 && b < 256 && b != 127 && b != 126 && b != 94 && b != 58
    && b != 63 && b != 42 && b != 91 && b != 92 && !(prev == 64 && b == 123)
    && !(b == 46 && (prev == 46 || prev == 47)) && !(b == 47 && prev == 47));
fn gr_prove_ref_byte(b, prev) { return gr_ssh_ref_byte(b, prev); }

// Reject every impossible reply extent before touching either pointer.
requires size < 6 || size > 4095 || n != size + 3;
reads nothing;
modifies nothing;
ensures result == 0;
fn gr_prove_bad_status(p, n, dst, size) { return gr_ssh_ok_ref(p, n, dst, size); }

// At the width of "refs/heads/topic", independent reply and destination
// bytes must match exactly, including the space after "ok".
requires readable_bytes(4096, 19) && readable_bytes(8192, 16);
reads bytes(4096, 19), bytes(8192, 16);
modifies nothing;
ensures result == (load8(4096) == 111 && load8(4097) == 107 && load8(4098) == 32
    && (forall i in 0..16: load8(4099 + i) == load8(8192 + i)));
fn gr_prove_status_ref() { return gr_ssh_ok_ref(4096, 19, 8192, 16); }

// Configured file and agent authentication must stop at an untrusted
// transport. Neither configuration nor agent path is readable here.
requires writable_bytes(4096, 40);
reads bytes(4096, 40);
modifies bytes(4104, 8), bytes(4120, 16);
ensures result == 0;
fn gr_prove_untrusted(c, path) {
    store64(4104, 0);
    store64(4120, 0);
    store64(4128, 1);
    return ssh_auth_config(4096, c) | ssh_auth_config_agent(4096, c, path);
}

// Only an authenticated, live session with a recorded zero can supply
// the successful service status checked at the end of the Git exchange.
requires readable_bytes(4096, 136);
reads bytes(4096, 136);
modifies nothing;
ensures (result == 0) == (!load64(4120) && load64(4128) == 3 && !load64(4224));
fn gr_prove_exit() { return ssh_exit_status(4096); }
