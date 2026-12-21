import "../../scripts/lib/host.flex";
global asset_checks=0;
fn check(ok,label) {
    h_assert(ok,label);asset_checks=asset_checks+1;return 1;
}
fn near(v,w,tolerance) {return v>=w-tolerance && v<=w+tolerance;}
fn xyz_is(v,x,y,z) {return v && load64(v)==x && load64(v+8)==y && load64(v+16)==z;}
fn checked(suite) {
    h_print(1,h_cat3(suite," passed ",h_int(asset_checks)));h_print(1," checks\n");return 0;
}
fn fixture(name) {return h_cat("tests/assets/fixtures/",name);}
fn output(name) {return h_cat("build/asset-test/",name);}
