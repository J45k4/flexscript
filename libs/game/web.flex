// Wasm device hooks used by the shared renderer math. No windowing or FFI.
import "../render/numeric.flex";
import "../render/matrix.flex";
import "../render/view.flex";
import "view.flex";
fn gui__put32(p,value) {
    store8(p,value);store8(p+1,value>>8);store8(p+2,value>>16);store8(p+3,value>>24);return p;
}
fn gui__fail(message) {return 0;}
