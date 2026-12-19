fn game_vsync_wanted(measuring,vsync_option) {
    if vsync_option>=0 {return vsync_option;}
    return !measuring;
}
// The display refresh rate (or 144) when pacing applies. With working vsync
// the cap is only a backstop, so it sits 5% above the reported (rounded)
// refresh rate and never beats against the real vblank.
fn game_frame_cap(measuring,vsync_option,cap_option,refresh,swap_interval) {
    if cap_option>=0 {return cap_option;}
    if vsync_option==0 || (measuring && vsync_option<0) {return 0;}
    let cap=refresh;if cap<=0 {cap=144;}
    if swap_interval {cap=cap+(cap+19)/20;}
    return cap;
}
// Inputs are monotonic microseconds. A missed deadline must not cause a burst.
fn game_frame_start(now,deadline,period) {
    if deadline<=now || deadline-now>period {return now;}
    return deadline;
}
fn game_ticks_due(elapsed,hz) {
    if elapsed<=0 || hz<1 || hz>1000000 {return 0;}
    return (elapsed/1000000)*hz+(elapsed%1000000)*hz/1000000;
}
fn game_tick_span(ticks,hz) {
    if ticks<=0 || hz<1 || hz>1000000 {return 0;}
    return (ticks/hz)*1000000+(ticks%hz)*1000000/hz;
}
fn game_backlog(pending,due,limit) {
    if pending>=limit || due>=limit-pending {return limit;}
    return pending+due;
}
// Fixed step accumulator. Keep fractional ticks across frames, including
// capped catch-up. Separate clocks can run side by side for local prediction.
fn game_clock(hz,limit) {
    if hz<1 || hz>1000000 || limit<1 || limit>1000000 {return 0;}
    let c=alloc(32);
    store64(c,hz);store64(c+8,limit);store64(c+16,-1);store64(c+24,0);
    return c;
}
fn game_clock_reset(c) {store64(c+16,-1);store64(c+24,0);return 0;}
fn game_clock_alpha(c) {return load64(c+24);}
fn game_clock_set_alpha(c,alpha) {
    if alpha<0 {alpha=0;}
    if alpha>999999 {alpha=999999;}
    store64(c+24,alpha);
    return alpha;
}
fn game_advance(c,now) {
    let last=load64(c+16);
    if now<0 {return 0;}
    store64(c+16,now);
    if last<0 || now<last {store64(c+24,0);return 0;}
    let elapsed=now-last;let hz=load64(c);
    let scaled=(elapsed%1000000)*hz+load64(c+24);
    store64(c+24,scaled%1000000);
    return game_backlog(0,(elapsed/1000000)*hz+scaled/1000000,load64(c+8));
}
fn game_advance_scaled(c,now,scale_milli) {
    if now<0 {return 0;}
    let last=load64(c+16);
    store64(c+16,now);
    if last<0 || now<last {store64(c+24,0);return 0;}
    if scale_milli<=0 {return 0;}
    if scale_milli>64000 {scale_milli=64000;}
    let elapsed=now-last;
    if elapsed>10000000 {elapsed=10000000;}
    let us=elapsed*scale_milli/1000;
    let hz=load64(c);
    let scaled=(us%1000000)*hz+load64(c+24);
    store64(c+24,scaled%1000000);
    return game_backlog(0,(us/1000000)*hz+scaled/1000000,load64(c+8));
}
