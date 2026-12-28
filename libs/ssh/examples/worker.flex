// Private peer of launcher.flex. See ../sandbox.md for the required grants.
import "../sandbox-worker.flex";

fn main(argc,argv) {
    if argc!=1 {return 1;}
    return sb_worker();
}
