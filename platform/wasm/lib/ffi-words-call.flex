// The Wasm host recognizes the thunk handle and unpacks the twelve-word
// descriptor. WebAssembly never executes the x86-64 code in the descriptor.
fn ffi_words_invoke(thunk,descriptor) {return ffi_call(thunk,descriptor,0,0,0,0,0);}
