// Offline tests for the same parser and command encoder used by flexgit.
import "git/ssh-wire.flex";

fn endpoint(url, host, user, port, path) {
    let e = gr_ssh_url(url);
    return e && g_streq(load64(e), host) && g_streq(load64(e + 8), user)
        && g_streq(load64(e + 16), port) && g_streq(load64(e + 24), path);
}

fn test_urls() {
    if gr_is_ssh_url(0) || gr_is_ssh_url("repo") || gr_is_ssh_url("./a:b")
        || gr_is_ssh_url("/tmp/a:b") || gr_is_ssh_url("name/path:more")
        || gr_is_ssh_url("file:///tmp/a:b") || gr_is_ssh_url("https://host:123/a")
        || gr_is_ssh_url("git://host:9418/a") { return 1; }
    if !endpoint("git@example.net:project/a.git", "example.net", "git", 0, "project/a.git")
        || !endpoint("some_alias:/abs/a@b:c", "some_alias", 0, 0, "/abs/a@b:c")
        || !endpoint("box:~/a%20b", "box", 0, 0, "~/a%20b")
        || !endpoint("ssh://host:22/a%20b%2Fc%25%23", "host", 0, "22", "/a b/c%#")
        || !endpoint("git+ssh://me@h/~other/repo", "h", "me", 0, "~other/repo")
        || !endpoint("ssh+git://a%40b@h/~/repo", "h", "a@b", 0, "~/repo") { return 2; }
    if !endpoint("ssh://git@[2001:db8::1]:65535/repo", "2001:db8::1", "git", "65535", "/repo")
        || !endpoint("[::1]:a", "::1", 0, 0, "a")
        || !endpoint("git@[::1]:/a", "::1", "git", 0, "/a") { return 3; }
    if gr_ssh_url("ssh://") || gr_ssh_url("ssh:///a") || gr_ssh_url(":foo")
        || gr_ssh_url("host:") || gr_ssh_url("ssh://host") || gr_ssh_url("ssh://@host/x")
        || gr_ssh_url("ssh://u:pass@h/x") || gr_ssh_url("u@x@h:a") || gr_ssh_url("u@:a")
        || gr_ssh_url("bad host:a") || gr_ssh_url("-x:a") || gr_ssh_url("-u@h:a")
        || gr_ssh_url("ssh://u%0A@h/a") || gr_ssh_url("ssh://h:0/a")
        || gr_ssh_url("ssh://h:/a") || gr_ssh_url("ssh://h:22x/a")
        || gr_ssh_url("ssh://h:65536/a") || gr_ssh_url("ssh://h:18446744073709551618/a")
        || gr_ssh_url("ssh://[bad]:22/a") || gr_ssh_url("u@[::1:repo")
        || gr_ssh_url("ssh://::1/a") || gr_ssh_url("ssh://[::1]extra/a") { return 4; }
    if gr_ssh_url("h:-option") || gr_ssh_url("h:dir\nfile") || gr_ssh_url("ssh://h/a%00b")
        || gr_ssh_url("ssh://h/a%0d") || gr_ssh_url("ssh://h/a%7F") || gr_ssh_url("ssh://h/%")
        || gr_ssh_url("ssh://h/%2") || gr_ssh_url("ssh://h/%0g") { return 5; }
    return 0;
}

fn test_command() {
    if !g_streq(gr_ssh_command("a'b! c", 0), "git-upload-pack 'a'\\''b'\\!' c'")
        || !g_streq(gr_ssh_command("a; $(literal) \"x\" \\`", 1),
                    "git-receive-pack 'a; $(literal) \"x\" \\`'")
        || gr_ssh_command("", 0) || gr_ssh_command("-x", 1) || gr_ssh_command("a\n", 0) { return 6; }
    let path = g_alloc(32768);
    g_memset(path, 97, 32750);
    store8(path + 32750, 0);
    if g_strlen(gr_ssh_command(path, 0)) != 32768 || gr_ssh_command(path, 1) { return 7; }
    store8(path + 32746, 39);
    store8(path + 32747, 0);
    if g_strlen(gr_ssh_command(path, 0)) != 32768 || gr_ssh_command(path, 1) { return 8; }
    return 0;
}

fn test_wire() {
    if gr_ssh_payload("0000") != 0 || gr_ssh_payload("0001") >= 0 || gr_ssh_payload("0004") >= 0
        || gr_ssh_payload("0005") != 1 || gr_ssh_payload("fff0") != 65516
        || gr_ssh_payload("FFF0") != 65516 || gr_ssh_payload("fff1") >= 0
        || gr_ssh_payload("0x12") >= 0 || gr_ssh_payload("00g0") >= 0 { return 9; }
    if !gr_ssh_refname("refs/heads/topic/nested") || !gr_ssh_refname("refs/tags/v1.0")
        || gr_ssh_refname("HEAD") || gr_ssh_refname("refs/") || gr_ssh_refname("refs//name")
        || gr_ssh_refname("refs/../config") || gr_ssh_refname("refs/.hidden")
        || gr_ssh_refname("refs/heads/x..y") || gr_ssh_refname("refs/heads/t.lock")
        || gr_ssh_refname("refs/tag.lock/t") || gr_ssh_refname("refs/tags/x/")
        || gr_ssh_refname("refs/heads/a.") || gr_ssh_refname("refs/a:b")
        || gr_ssh_refname("refs/a@{1}") || gr_ssh_refname("refs/tags/x^{}") { return 10; }
    let dst = "refs/heads/main";
    if !gr_ssh_ok_ref("ok refs/heads/main", 18, dst, 15)
        || gr_ssh_ok_ref("ng refs/heads/main", 18, dst, 15)
        || gr_ssh_ok_ref("ok refs/heads/maim", 18, dst, 15)
        || gr_ssh_ok_ref("ok refs/heads/main2", 19, dst, 15)
        || gr_ssh_ok_ref(0, 17, 0, 15) { return 11; }
    return 0;
}

fn main(argc, argv) {
    let rc = test_urls();
    if !rc { rc = test_command(); }
    if !rc { rc = test_wire(); }
    return rc;
}
