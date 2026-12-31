// Browser event delivery never enters the Win32 modal loop. Keep Windows
// fibers and native callback addresses out of the portable GUI module.
global gw_pump=0;
fn gw_attach(p) {return 0;}
fn gw_detach(p) {return 0;}
fn gw_stop() {return 0;}
fn gw_wait(ms) {return 0;}
fn gw_poll() {return 0;}
