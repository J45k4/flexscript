// The native trampoline has a one-word signature.
import "native.flex";
fn ffi_words_invoke(thunk,descriptor) {return native_call1(thunk,descriptor);}
