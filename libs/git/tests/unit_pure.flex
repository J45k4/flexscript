// Pure unit tests for libs/git modules: ignore, config, diff, merge, and pktline.

import "test";
import "test/proc.flex";
import "../remote.flex";

fn test_glob_and_gitignore() {
    ft_eq(g_glob_match("*.flex", "main.flex", 0), 1, "star glob match");
    ft_eq(g_glob_match("*.flex", "dir/main.flex", 0), 0, "single star does not cross slash");
    ft_eq(g_glob_match("a?c", "abc", 0), 1, "question mark match");
    ft_eq(g_glob_match("[a-z]1", "k1", 0), 1, "char class match");
    ft_eq(g_glob_match("[!a-z]1", "91", 0), 1, "negated char class match");
    ft_eq(g_glob_match("**/foo.o", "a/b/foo.o", 0), 1, "double-star prefix nested");
    ft_eq(g_glob_match("**/foo.o", "foo.o", 0), 1, "double-star prefix root");

    let tmp = ft_temp_dir("ft-git-ignore-");
    ft_require(tmp != 0, "temp dir created");
    let sub = ft_path_join(tmp, "sub");
    ft_require_eq(ft_mkdir_p(sub), 0, "mkdir sub");

    let root_gi = ft_path_join(tmp, ".gitignore");
    ft_require_eq(
        ft_write_file(root_gi, "# comment\n*.log\n!important.log\nbuild/\n/root.txt\n", -1, 420),
        0, "write root .gitignore"
    );
    let sub_gi = ft_path_join(sub, ".gitignore");
    ft_require_eq(ft_write_file(sub_gi, "*.tmp\n", -1, 420), 0, "write sub .gitignore");

    let rules = g_vec_new(16);
    git_ignore_add_file(rules, root_gi, "");
    git_ignore_add_file(rules, sub_gi, "sub");

    ft_eq(git_ignore_is_ignored(rules, ".git", 1), 1, ".git dir always ignored");
    ft_eq(git_ignore_is_ignored(rules, ".git/config", 0), 1, ".git/config always ignored");
    ft_eq(git_ignore_is_ignored(rules, "debug.log", 0), 1, "*.log matches root");
    ft_eq(git_ignore_is_ignored(rules, "a/debug.log", 0), 1, "*.log matches nested");
    ft_eq(git_ignore_is_ignored(rules, "important.log", 0), 0, "!important.log negated");
    ft_eq(git_ignore_is_ignored(rules, "build", 1), 1, "build/ matches dir");
    ft_eq(git_ignore_is_ignored(rules, "build", 0), 0, "build/ does not match file");
    ft_eq(git_ignore_is_ignored(rules, "root.txt", 0), 1, "/root.txt matches root");
    ft_eq(git_ignore_is_ignored(rules, "sub/root.txt", 0), 0, "/root.txt anchored to root");
    ft_eq(git_ignore_is_ignored(rules, "sub/a.tmp", 0), 1, "sub/.gitignore matches in sub");
    ft_eq(git_ignore_is_ignored(rules, "a.tmp", 0), 0, "sub/.gitignore scoped to sub");

    g_vec_free(rules);
    ft_rm_rf(tmp);
    return 0;
}

fn test_git_config_parse_and_roundtrip() {
    let cfg = "[core]\n\tbare = false\n\tfilemode\n[remote \"origin\"]\n\turl = \"https://example.com/a.git\" # comment\n";
    let entries = git_config_parse(cfg, g_strlen(cfg));
    ft_require_eq(g_vec_len(entries), 3, "parsed 3 config entries");

    let r0 = g_vec_get(entries, 0);
    ft_str_eq(load64(r0), "core", "entry 0 section");
    ft_str_eq(load64(r0 + 16), "bare", "entry 0 key");
    ft_str_eq(load64(r0 + 24), "false", "entry 0 value");

    let r1 = g_vec_get(entries, 1);
    ft_str_eq(load64(r1 + 16), "filemode", "entry 1 bare key");
    ft_str_eq(load64(r1 + 24), "true", "entry 1 implicit true");

    let r2 = g_vec_get(entries, 2);
    ft_str_eq(load64(r2), "remote", "entry 2 section");
    ft_str_eq(load64(r2 + 8), "origin", "entry 2 subsection");
    ft_str_eq(load64(r2 + 16), "url", "entry 2 key");
    ft_str_eq(load64(r2 + 24), "https://example.com/a.git", "entry 2 unquoted value");
    g_vec_free(entries);

    let out3 = g_alloc(24);
    ft_eq(git_config_split_key("remote.origin.url", out3), 1, "split 3-part key");
    ft_str_eq(load64(out3), "remote", "split section");
    ft_str_eq(load64(out3 + 8), "origin", "split subsection");
    ft_str_eq(load64(out3 + 16), "url", "split key");

    ft_eq(git_config_split_key("user.name", out3), 1, "split 2-part key");
    ft_str_eq(load64(out3), "user", "split 2-part section");
    ft_eq(load64(out3 + 8), 0, "split 2-part null subsection");
    ft_str_eq(load64(out3 + 16), "name", "split 2-part key");

    let tmp = ft_temp_dir("ft-git-cfg-");
    ft_require(tmp != 0, "temp dir created");
    let cpath = ft_path_join(tmp, "config");
    ft_eq(git_config_set_file(cpath, "user", 0, "name", "Ada"), 0, "set user.name");
    ft_eq(git_config_set_file(cpath, "remote", "origin", "url", "https://example.com/x.git"), 0, "set remote.origin.url");
    ft_eq(git_config_set_file(cpath, "remote", "upstream", "url", "https://example.com/u.git"), 0, "set remote.upstream.url");
    ft_str_eq(git_config_get_file(cpath, "USER", 0, "NAME"), "Ada", "case-insensitive get");
    ft_str_eq(git_config_get_file(cpath, "remote", "origin", "url"), "https://example.com/x.git", "get subsection value");

    let subs = git_config_list_subsections(cpath, "remote");
    ft_eq(g_vec_len(subs), 2, "two remote subsections");
    g_vec_free(subs);

    ft_eq(git_config_unset_section(cpath, "remote", "upstream"), 0, "unset upstream");
    ft_eq(git_config_get_file(cpath, "remote", "upstream", "url"), 0, "upstream removed");
    ft_str_eq(git_config_get_file(cpath, "remote", "origin", "url"), "https://example.com/x.git", "origin preserved");
    ft_rm_rf(tmp);
    return 0;
}

fn test_myers_diff_and_binary() {
    ft_eq(gd_is_binary("abc\0def", 7), 1, "NUL byte detected as binary");
    ft_eq(gd_is_binary("hello\nworld\n", 12), 0, "plain text not binary");

    let a = "a\nb\nc\n";
    let b = "a\nB\nc\n";
    let la = git_split_lines(a, g_strlen(a));
    let lb = git_split_lines(b, g_strlen(b));

    let ops_same = git_myers_diff(la, la);
    ft_eq(g_vec_len(ops_same), 3, "identical inputs have 3 edit ops");
    ft_eq(load64(g_vec_get(ops_same, 0)), 0, "op 0 is EQ");
    ft_eq(load64(g_vec_get(ops_same, 1)), 0, "op 1 is EQ");
    ft_eq(load64(g_vec_get(ops_same, 2)), 0, "op 2 is EQ");
    g_vec_free(ops_same);

    let ops = git_myers_diff(la, lb);
    ft_eq(g_vec_len(ops), 4, "1 replacement produces 4 ops (EQ, DEL, INS, EQ)");
    ft_eq(load64(g_vec_get(ops, 0)), 0, "op 0 EQ");
    ft_eq(load64(g_vec_get(ops, 1)), 1, "op 1 DEL");
    ft_eq(load64(g_vec_get(ops, 2)), 2, "op 2 INS");
    ft_eq(load64(g_vec_get(ops, 3)), 0, "op 3 EQ");
    g_vec_free(ops);

    let out = g_buf_new(256);
    git_diff_format_file("file.txt", 33188, 0, a, g_strlen(a), 33188, 0, b, g_strlen(b), 0, out, 0);
    let patch = g_buf_to_str(out);
    ft_str_has(patch, "diff --git a/file.txt b/file.txt\n", "diff header");
    ft_str_has(patch, "@@ -1,3 +1,3 @@\n", "unified hunk header");
    ft_str_has(patch, " a\n-b\n+B\n c\n", "unified diff body");
    g_buf_free(out);
    g_vec_free(la);
    g_vec_free(lb);
    return 0;
}

fn test_merge_3way_content() {
    let out = g_buf_new(256);
    let cp = g_alloc(8);

    // Fast path: only theirs changed
    let base = "one\ntwo\nthree\nfour\nfive\n";
    let theirs1 = "one\ntwo\nthree\nfour\nFIVE\n";
    git_merge_3way_content(base, g_strlen(base), base, g_strlen(base), theirs1, g_strlen(theirs1), "HEAD", "branch", out, cp);
    ft_eq(load64(cp), 0, "fast-path no conflict");
    ft_str_eq(g_buf_to_str(out), theirs1, "fast-path takes theirs");

    // Clean 3-way disjoint edits
    let ours = "ONE\ntwo\nthree\nfour\nfive\n";
    git_merge_3way_content(base, g_strlen(base), ours, g_strlen(ours), theirs1, g_strlen(theirs1), "HEAD", "branch", out, cp);
    ft_eq(load64(cp), 0, "disjoint edits merge cleanly");
    ft_str_eq(g_buf_to_str(out), "ONE\ntwo\nthree\nfour\nFIVE\n", "both disjoint edits present");

    // Conflicting edits on the same line
    let ours_c = "one\ntwo\nOURS\nfour\nfive\n";
    let theirs_c = "one\ntwo\nTHEIRS\nfour\nfive\n";
    git_merge_3way_content(base, g_strlen(base), ours_c, g_strlen(ours_c), theirs_c, g_strlen(theirs_c), "HEAD", "branch", out, cp);
    ft_eq(load64(cp), 1, "overlapping edit reports 1 conflict");
    let merged = g_buf_to_str(out);
    ft_str_has(merged, "<<<<<<< HEAD\nOURS\n=======\nTHEIRS\n>>>>>>> branch\n", "conflict markers formatted");

    g_buf_free(out);
    return 0;
}

fn test_pktline_and_protocol_v2() {
    let buf = g_buf_new(256);
    git_pkt_write_str(buf, "hello\n");
    git_pkt_delim(buf);
    git_pkt_write_str(buf, "world\n");
    git_pkt_flush(buf);

    let data = g_buf_data(buf);
    let len = g_buf_len(buf);
    let pos_p = g_alloc(8);
    let out_p = g_alloc(8);
    let out_len_p = g_alloc(8);
    store64(pos_p, 0);

    ft_eq(git_pkt_read(data, len, pos_p, out_p, out_len_p), 1, "pkt 1 is data");
    ft_eq(load64(out_len_p), 6, "pkt 1 len");
    ft_bytes_eq(load64(out_p), "hello\n", 6, "pkt 1 bytes");
    ft_eq(git_pkt_read(data, len, pos_p, out_p, out_len_p), -2, "pkt 2 is delim");
    ft_eq(git_pkt_read(data, len, pos_p, out_p, out_len_p), 1, "pkt 3 is data");
    ft_eq(load64(out_len_p), 6, "pkt 3 len");
    ft_bytes_eq(load64(out_p), "world\n", 6, "pkt 3 bytes");
    ft_eq(git_pkt_read(data, len, pos_p, out_p, out_len_p), 0, "pkt 4 is flush");
    ft_eq(git_pkt_read(data, len, pos_p, out_p, out_len_p), -1, "EOF after flush");
    g_buf_free(buf);

    let caps = "multi_ack side-band-64k symref=HEAD:refs/heads/main";
    ft_eq(git_caps_has(caps, "side-band-64k"), 1, "caps has exact token");
    ft_eq(git_caps_has(caps, "symref"), 1, "caps has key=val token");
    ft_eq(git_caps_has(caps, "shallow"), 0, "caps missing token");
    ft_str_eq(git_caps_extract_symref_head(caps), "refs/heads/main", "extract symref HEAD");

    let v2 = g_buf_new(256);
    git_pkt_write_str(v2, "version 2\n");
    git_pkt_write_str(v2, "agent=git/2.45\n");
    git_pkt_write_str(v2, "ls-refs=unborn\n");
    git_pkt_write_str(v2, "fetch=shallow filter\n");
    git_pkt_flush(v2);

    let is_v2_p = g_alloc(8);
    let v2_caps_p = g_alloc(8);
    ft_eq(git_pkt_parse_v2_caps(g_buf_data(v2), g_buf_len(v2), is_v2_p, v2_caps_p), 1, "parse v2 caps");
    ft_eq(load64(is_v2_p), 1, "is_v2 set");
    let v2_caps = load64(v2_caps_p);
    ft_eq(git_v2_caps_has(v2_caps, "ls-refs", 0), 1, "v2 has ls-refs");
    ft_eq(git_v2_caps_has(v2_caps, "fetch", "shallow"), 1, "v2 fetch has shallow");
    ft_eq(git_v2_caps_has(v2_caps, "fetch", "filter"), 1, "v2 fetch has filter");
    ft_eq(git_v2_caps_has(v2_caps, "fetch", "nope"), 0, "v2 fetch missing nope");
    g_buf_free(v2);
    return 0;
}
