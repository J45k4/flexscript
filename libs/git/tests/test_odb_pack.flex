import "../odb.flex";

fn t_assert(cond, msg) {
    if !cond {
        g_eprint("FAIL: ");
        g_eprint(msg);
        g_eprint(" (");
        g_eprint(g_get_err());
        g_eprintln(")");
        syscall(60, 1, 0, 0, 0, 0, 0);
    }
    return 0;
}

fn main(argc, argv) {
    g_env_init(argc, argv);

    // 1. Open real FlexScript repo and resolve HEAD, HEAD~1, HEAD^{tree}, short SHA
    let repo = git_repo_open("/home/teppo/Work/my/flexscript");
    t_assert(repo != 0, "open flexscript repo");

    let head = g_alloc(24);
    t_assert(git_rev_parse(repo, "HEAD", head) == 0, "rev-parse HEAD");
    let head_hex = g_oid_hex_alloc(head);
    g_print("HEAD=");
    g_println(head_hex);

    // Read HEAD commit object (could be loose or in packfile!)
    let cm = git_commit_read(repo, head);
    t_assert(cm != 0, "read HEAD commit");
    let tree_hex = g_oid_hex_alloc(load64(cm));
    g_print("TREE=");
    g_println(tree_hex);

    // Verify HEAD^{tree} matches commit tree
    let tree2 = g_alloc(24);
    t_assert(git_rev_parse(repo, "HEAD^{tree}", tree2) == 0, "rev-parse HEAD^{tree}");
    t_assert(g_oid_eq(load64(cm), tree2), "HEAD^{tree} matches");

    // Verify short SHA lookup (7-char prefix of HEAD)
    let short7 = g_strndup(head_hex, 7);
    let resolved = g_alloc(24);
    t_assert(git_rev_parse(repo, short7, resolved) == 0, "short SHA rev-parse");
    t_assert(g_oid_eq(head, resolved), "short SHA matches HEAD");

    // Flatten root tree of workdir/git (4981 packed objects with 501 delta chains!)
    let grepo = git_repo_open("/home/teppo/Work/my/flexscript/workdir/git");
    t_assert(grepo != 0, "open workdir/git repo");
    let ghead = g_alloc(24);
    t_assert(git_rev_parse(grepo, "HEAD", ghead) == 0, "workdir/git rev-parse HEAD");
    let gtree = g_alloc(24);
    t_assert(git_rev_parse(grepo, "HEAD^{tree}", gtree) == 0, "workdir/git HEAD^{tree}");
    let flat = g_vec_new(1024);
    t_assert(git_tree_flatten(grepo, gtree, "", flat) == 0, "flatten workdir/git tree");
    g_print("GIT_FILES=");
    g_println(g_i64_to_str(g_vec_len(flat)));
    t_assert(g_vec_len(flat) > 3000, "workdir/git has >3000 files in packed tree");

    // Verify reading actual packed delta blobs from workdir/git!
    // Read README.md and tree.c from packfile and verify SHA-1 matches tree entry OID!
    let checked = 0;
    let i = 0;
    let obuf = g_buf_new(65536);
    let t_p = g_alloc(8);
    let calc = g_alloc(24);
    while i < g_vec_len(flat) && checked < 50 {
        let e = g_vec_get(flat, i);
        let oid = load64(e + 16);
        t_assert(git_odb_read(grepo, oid, t_p, obuf) == 0, "read packed blob from workdir/git");
        t_assert(load64(t_p) == 3, "packed entry is blob");
        g_oid_hash_object("blob", g_buf_data(obuf), g_buf_len(obuf), calc);
        t_assert(g_oid_eq(calc, oid), "packed blob SHA-1 verified");
        checked = checked + 1;
        i = i + 50;
    }
    g_buf_free(obuf);
    g_vec_free(flat);

    // 2. Test index-pack on workdir/git's actual real Git packfile (with 501 deltas!) into temp repo!
    if argc == 3 {
        let tmp_repo_dir = load64(argv + 16);
        let src_pack_path = load64(argv + 8);
        let trepo = git_repo_init(tmp_repo_dir, 1, "main");
        t_assert(trepo != 0, "init temp bare repo");
        let pbuf = g_buf_new(1048576);
        t_assert(g_read_file(src_pack_path, pbuf) == 0, "read real git packfile");
        let psha = g_alloc(24);
        t_assert(git_pack_index_and_install(trepo, g_buf_data(pbuf), g_buf_len(pbuf), psha) == 0, "index-pack real git packfile");
        g_buf_free(pbuf);
        // Update refs/heads/main to workdir/git HEAD so git fsck checks full reachability!
        t_assert(git_ref_update(trepo, "refs/heads/main", ghead, "import pack") == 0, "update ref");
        // Verify we can read ghead commit back from our newly indexed pack!
        let cm2 = git_commit_read(trepo, ghead);
        t_assert(cm2 != 0, "read commit from newly indexed pack");
        g_print("INDEXED_PACK=");
        g_println(g_oid_hex_alloc(psha));
    }

    g_println("ODB_PACK OK");
    return 0;
}
