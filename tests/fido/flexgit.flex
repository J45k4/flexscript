// Test-only adapter for a private virtual device. Exercise both native
// commit APIs with the same handle used by the stock Git signing helper.
import "git/security-key.flex";

fn main(argc,argv) {
    if argc!=8 {return 2;}
    g_env_init(argc,argv);
    let dev=fido_hid_fd(g_str_to_i64(load64(argv+8)),5000);if !dev {return 3;}
    let op=load64(argv+32);
    let repo=git_repo_open(load64(argv+40));if !repo {return 4;}
    let key=ssh_sk_load(load64(argv+48),0,0);if !key {return 5;}
    let oid=g_alloc(24);let rc= -1;
    if g_streq(op,"commit") {
        rc=git_commit_staged_sk(repo,load64(argv+56),0,0,oid,dev,key);
    }else if g_streq(op,"commit-tree") {
        let tree=g_alloc(24);
        if git_rev_parse(repo,load64(argv+56),tree)<0 {return 6;}
        let ident="Test <test@example.com> 1700000000 +0000";
        rc=git_commit_create_sk(repo,tree,0,ident,ident,"native plumbing",oid,dev,key);
    }
    fido_close(dev);ssh_sk_free(key);
    if rc!=0 {g_eprintln(g_get_err());return 7;}
    g_println(g_oid_hex_alloc(oid));
    return 0;
}
