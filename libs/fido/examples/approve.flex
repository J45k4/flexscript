import "../authorize.flex";

fn main(argc,argv) {
    let login=argc==7 && fcl_same(load64(argv+8),"login");
    let release=argc==8 && fcl_same(load64(argv+8),"release");
    if !login && !release {
        return fcl_fail("Usage: flexapprove login DEVICE pin|uv RP RECORD ACCOUNT\n       flexapprove release DEVICE pin|uv RP RECORD LABEL ARTIFACT");
    }
    let file=0;if release {file=load64(argv+56);}
    let dev=fido_open(load64(argv+16),60000);
    if !dev {return fcl_fail("Could not open a USB FIDO2 authenticator.");}
    let ok=fido_authorize(dev,fcl_mode(load64(argv+24)),load64(argv+32),load64(argv+40),load64(argv+48),file);
    fido_close(dev);
    if !ok {return fcl_fail("Authorization denied.");}
    return 0;
}
