import "particles.flex";

fn check_timeline() {
    let a=fx_asset_new();let s=fx_sim_new(100);
    if fx_asset_count(a)!=1 || fx_sim_count(s)!=0 || fx_sim_new(0) {return 1;}
    if fx_asset_set(a,0,1,0) || fx_asset_set(a,1,0,2) || fx_asset_set(a,0,43,9) {return 2;}
    fx_asset_set(a,0,0,10);fx_asset_set(a,0,1,1000);fx_asset_set(a,0,2,1000);
    fx_asset_set(a,0,3,-2000);fx_asset_set(a,0,6,100);fx_asset_set(a,0,7,500);
    fx_asset_set(a,0,9,3);fx_asset_set(a,0,12,2000);fx_asset_set(a,0,16,0xff00ff);
    if fx_sim_step(s,a,199)!=0 || fx_sim_step(s,a,1)!=1 {return 3;}
    if fx_sim_step(s,a,500)!=5 || fx_sim_get(s,0,1)!=250 {return 4;}
    if fx_sim_get(s,0,3)!=160 || fx_sim_get(s,0,4)!=0xff00ff {return 5;}
    if fx_sim_seek(s,a,1200)!=4 || fx_sim_seek(s,a,1600)!=0 {return 6;}
    fx_asset_set(a,0,41,0);
    if fx_sim_seek(s,a,600)!=2 {return 7;}
    if fx_curve(0,500,0,250)!=250 || fx_gradient(0xff0000,0xff00,0,250)!=0x807f00 {return 8;}
    return 0;
}
fn check_children() {
    let a=fx_asset_new();let s=fx_sim_new(10);
    fx_asset_set(a,0,0,0);fx_asset_set(a,0,8,1);fx_asset_set(a,0,2,0);
    fx_asset_set(a,0,24,250);fx_asset_set(a,0,3,-2000);
    fx_asset_set(a,0,26,0);fx_asset_set(a,0,27,2);
    if fx_asset_add(a)!=1 {return 9;}
    fx_asset_set(a,1,42,1);fx_asset_set(a,1,8,4);fx_asset_set(a,1,1,100);
    if fx_sim_seek(s,a,499)!=1 || fx_sim_step(s,a,1)!=4 || fx_sim_get(s,0,8)!=1 {return 10;}
    if fx_sim_step(s,a,100)!=0 {return 11;}
    fx_asset_set(a,0,26,-1000000);
    if fx_sim_seek(s,a,1500)!=4 {return 12;}
    return 0;
}
fn check_file(path) {
    let a=fx_preset_explosion();
    if !fx_asset_save(a,path) {return 13;}
    let b=fx_asset_load(path);
    if !b || fx_asset_count(b)!=2 {return 14;}
    let i=0;
    while i<86 {
        if fx_asset_get(a,i/43,i%43)!=fx_asset_get(b,i/43,i%43) {return 15;}
        i=i+1;
    }
    let s=fx_sim_new(256);let r=fx_sim_new(256);
    if fx_sim_seek(s,a,300)!=184 {return 16;}
    fx_sim_step(r,b,123);
    if fx_sim_step(r,b,177)!=184 {return 17;}
    i=0;
    while i<184*14 {
        if fx_sim_get(s,i/14,i%14)!=fx_sim_get(r,i/14,i%14) {return 18;}
        i=i+1;
    }
    if fx_sim_seek(fx_sim_new(2),a,0)!=2 {return 19;}
    let fd=syscall(2,path,1,0,0,0,0);
    if fd<0 {return 20;}
    store64(a+24,0);
    fxpa_io(fd,1,a,704);
    syscall(3,fd,0,0,0,0,0);
    if fx_asset_load(path) {return 21;}
    syscall(76,path,9,0,0,0,0);
    if fx_asset_load(path) {return 22;}
    return 0;
}
fn main() {
    let result=check_timeline();
    if result {return result;}
    result=check_children();
    if result {return result;}
    let path="particles-test.fxpa";
    let fd=syscall(2,path,193,384,0,0,0);
    if fd<0 {return 23;}
    syscall(3,fd,0,0,0,0,0);
    result=check_file(path);
    syscall(87,path,0,0,0,0,0);
    return result;
}
