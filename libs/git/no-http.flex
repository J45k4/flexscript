// Compile-time profile for Linux clients built without the HTTP(S)
// transport. Keep URL classification intact: a web URL must fail, even
// when loaded from a named remote or a partial clone's promisor config.
// The compiler drops the now unreachable DNS and TLS foreign calls.
import "../../compiler/transform-sdk.flex";

fn omit_http(name,arity) {
    let f=ext_find_function(name);
    if f<0 || ext_function_arity(f)!=arity {ext_error("unexpected Git HTTP interface");}
    ext_begin();
    ext_emit("fn ");ext_emit(name);ext_emit("(");
    let i=0;
    while i<arity {
        if i {ext_emit(",");}
        ext_emit("arg");ext_emit_number(i);i=i+1;
    }
    ext_emit("){return g_set_err(\"HTTP(S) remotes require the full flexgit build\");}");
    store8(ext_output+ext_output_size,0);
    return ext_replace_function(f,ext_output);
}

fn transform_program(context,version) {
    ext_init(context,version);
    omit_http("gr_http_exec",8);
    omit_http("gr_http_stream_upload_pack",10);
    omit_http("gr_http_post_file",6);
    omit_http("gr_http_post_chunked_fd",6);
    return ext_finish();
}
