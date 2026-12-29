import "../git.flex";

fn main(argc,argv) {
    if !fgit_args(argc,argv) {return fcl_fail("Usage: flexgit-sign -Y sign -n git -f IDENTITY [FILE]");}
    let dev=fgit_device();
    if !dev {return fcl_fail("Connect exactly one accessible USB FIDO2 authenticator.");}
    let ok=fgit_run(dev,argc,argv);
    fido_close(dev);
    if !ok {return fcl_fail("Git signature failed. Use an ssh:git identity and a fresh output path.");}
    return 0;
}
