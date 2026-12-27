import "../ui/support.flex";

// Linux CLOCK_MONOTONIC, in milliseconds.
fn m_now() {
    let p = m_take(16);
    m_assert(syscall(228, 1, p, 0, 0, 0, 0) == 0, "clock failed");
    return load64(p) * 1000 + load64(p + 8) / 1000000;
}

// Retry poll after interruption without resetting the deadline.
fn m_wait(fd, events, deadline) {
    let p = m_take(8);
    while 1 {
        let left = deadline - m_now();
        if left <= 0 { return 0; }
        store64(p, (fd & 0xffffffff) | (events << 32));
        let r = syscall(7, p, 1, left, 0, 0, 0);
        if r != -4 { return r > 0; }
    }
    return 0;
}

// Send the entire span on a nonblocking socket with MSG_NOSIGNAL.
fn m_send_for(fd, p, n, timeout) {
    if n < 0 || (!p && n) || timeout < 0 || timeout > 2147483647 { return 0; }
    let end = m_now() + timeout;
    while n {
        let k = syscall(44, fd, p, n, 16384, 0, 0);
        if k > 0 { p = p + k; n = n - k; }
        else if k == -11 {
            if !m_wait(fd, 4, end) { return 0; }
        } else if k != -4 { return 0; }
        if m_now() > end { return 0; }
    }
    return 1;
}
fn m_send(fd, p, n) { return m_send_for(fd, p, n, 1000); }
