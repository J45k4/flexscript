// USB HID scancodes. Arrow left/right can be reserved for turning.
fn game_move_key(code) {
    if code==26 || code==82 {
        return 1;
    }
    if code==22 || code==81 {
        return 2;
    }
    if code==4 {
        return 4;
    }
    if code==7 {
        return 8;
    }
    return 0;
}
// Per-player action masks. A press and release between two ticks still
// delivers a single edge to the next tick. Ignore OS repeat events.
fn game_input() {let p=alloc(16);game_input_clear(p);return p;}
fn game_input_clear(p) {store64(p,0);store64(p+8,0);return 0;}
fn game_input_sample(p,held) {
    store64(p+8,load64(p+8)|(held&(load64(p)^ -1)));
    store64(p,held);return held;
}
fn game_input_held(p) {return load64(p);}
fn game_input_pressed(p) {let edge=load64(p+8);store64(p+8,0);return edge;}
